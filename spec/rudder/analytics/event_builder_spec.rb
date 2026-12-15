# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Rudder::Analytics::EventBuilder do
  let(:settings) { { write_key: 'key', data_plane_url: 'https://example.test', test: true } }
  let(:attrs) { { user_id: 'user', event: 'Original', properties: { tags: ['red'] } } }

  def client(options = {})
    Rudder::Analytics.new(settings.merge(options))
  end

  it 'validates configuration before any events' do
    [{ write_key: ' ' }, { data_plane_url: '' }, { before_enqueue: false },
     { before_enqueue_on_error: :skip }].each do |option|
      expect { client(option) }.to raise_error(ArgumentError)
    end
  end

  it 'allows a hook to supply required fields after enrichment and restores reserved metadata' do
    analytics = client(before_enqueue: lambda { |event|
      expect(event[:sentAt]).to be_a(String)
      expect(event[:context][:library][:version]).to eq(Rudder::Analytics::VERSION)
      event.merge(userId: 'provided', event: 'Fixed', messageId: '', channel: 'browser', context: {})
    })
    analytics.track(message_id: 'stable')
    result = analytics.test_queue.track.first
    expect(result).to include(userId: 'provided', channel: 'server', messageId: 'stable')
    expect(result[:context][:library][:name]).to eq('rudderanalytics-ruby')
  end

  it 'accepts an intentional drop without inserting a message or reporting an error' do
    analytics = client(before_enqueue: ->(_) {}, on_error: ->(*) { raise 'unexpected error' })
    expect(analytics.track(attrs)).to eq(true)
    expect(analytics.test_queue.count).to eq(0)
  end

  it 'preserves the original values and identity after a failed mutation' do
    analytics = client(before_enqueue: lambda { |event|
      event[:properties][:tags].first.replace('blue')
      event[:messageId].clear
      raise 'bad hook'
    })
    analytics.track(attrs.merge(message_id: 'stable'))
    expect(analytics.test_queue.track.first).to include(messageId: 'stable', properties: { tags: ['red'] })
  end

  it 'drops malformed results under the drop policy and validates fallback under send' do
    analytics = client(before_enqueue: ->(_) { {} }, before_enqueue_on_error: :drop)
    analytics.track(attrs)
    expect(analytics.test_queue.count).to eq(0)
    expect { client(before_enqueue: ->(_) { false }).track({}) }.to raise_error(ArgumentError)
  end

  it 'validates identify traits in context after the hook' do
    analytics = client(before_enqueue: ->(event) { event })
    expect { analytics.identify(user_id: 'u', traits: 'invalid') }.to raise_error(ArgumentError, /traits/)
  end

  %i[page screen].each do |type|
    it "allows a hook to repair #{type} properties before validation" do
      input = { user_id: 'u', name: 'home', properties: 'invalid' }
      original = client(before_enqueue: ->(event) { event })
      expect { original.public_send(type, input) }.to raise_error(ArgumentError, /properties/)
      repair = client(before_enqueue: ->(event) { event.merge(properties: { name: event[:name] }) })
      expect(repair.public_send(type, input)).to be(true)
    end
  end

  it 'restores reserved fields without duplicating their JSON keys' do
    analytics = client(before_enqueue: lambda { |event|
      event.merge('channel' => 'browser', context: { 'library' => { 'name' => 'other' }, 'locale' => 'en' })
    })
    analytics.track(attrs)
    event = analytics.test_queue.track.first
    expect(event).not_to have_key('channel')
    expect(event[:context]).not_to have_key('library')
    expect(JSON.parse(JSON.generate(event))['context']).to include('locale' => 'en', 'library' => a_hash_including('name' => 'rudderanalytics-ruby'))
  end

  it 'keeps redactions when a string-keyed hash also answers symbol lookups' do
    hook = lambda do |event|
      result = JSON.parse(JSON.generate(event))
      def result.has_key?(key)
        super(key.to_s)
      end

      result['properties'].delete('tags')
      result
    end
    expect(Rudder::Analytics::Logging.logger).not_to receive(:warn)
    %i[send drop].each do |policy|
      analytics = client(before_enqueue: hook, before_enqueue_on_error: policy)
      analytics.track(attrs)
      expect(analytics.test_queue.track.first.fetch(:properties)).to eq({})
    end
  end

  it 'warns once when both reserved fields have conflicting string overrides' do
    analytics = client(before_enqueue: lambda { |event|
      event['channel'] = 'browser'
      event[:context]['library'] = {}
      event
    })
    expect(Rudder::Analytics::Logging.logger).to receive(:warn).with(/restored/).once
    analytics.track(attrs)
    expect(analytics.test_queue.track.first.dig(:context, :library, :name)).to eq('rudderanalytics-ruby')
  end

  it 'rejects invalid and duplicate nested identify traits under either policy' do
    [{ 'traits' => 'bad' }, { traits: false }, { traits: {}, 'traits' => {} }].each do |context|
      hook = ->(event) { event.merge(context: context) }
      drop = client(before_enqueue: hook, before_enqueue_on_error: :drop)
      drop.identify(user_id: 'u')
      expect(drop.test_queue.count).to eq(0)
      fallback = client(before_enqueue: hook)
      fallback.identify(user_id: 'u', traits: { plan: 'original' })
      expect(fallback.test_queue.identify.first.dig(:context, :traits)).to eq(plan: 'original')
    end
  end

  it 'lets a hook repair a cycle without mutating the caller or breaking shared references' do
    props = { children: [] }
    props[:children] << props
    analytics = client(before_enqueue: lambda { |event|
      copy = event[:properties]
      expect(copy[:children].first).to equal(copy)
      copy[:children].clear
      event
    })
    analytics.track(attrs.merge(properties: props))
    expect(analytics.test_queue.track.first[:properties]).to eq(children: [])
    expect(props[:children].first).to equal(props)
  end

  it 'applies the hook error policy to a false identifier' do
    invalid = ->(event) { event.merge(userId: false) }
    drop = client(before_enqueue: invalid, before_enqueue_on_error: :drop)
    drop.track(attrs)
    expect(drop.test_queue.count).to eq(0)
    fallback = client(before_enqueue: invalid)
    fallback.track(attrs)
    expect(fallback.test_queue.track.first[:userId]).to eq('user')
    expect { fallback.track(attrs.merge(user_id: false)) }.to raise_error(ArgumentError)
  end

  it 'lets identify hooks redact top-level traits over string-keyed context defaults' do
    hook = lambda do |event|
      event[:context][:traits].delete(:secret)
      event
    end
    %i[send drop].each do |policy|
      analytics = client(before_enqueue: hook, before_enqueue_on_error: policy)
      analytics.identify(user_id: 'u', context: { 'traits' => { plan: 'old' } }, traits: { secret: 'private', plan: 'new' })
      context = analytics.test_queue.identify.first.fetch(:context)
      expect(context).not_to have_key('traits')
      expect(context[:traits]).to eq(plan: 'new')
    end
  end

  it 'applies batch context after identify enrichment and before the hook' do
    seen = []
    config = Rudder::Analytics::Configuration.new(settings.merge(before_enqueue: ->(event) { event.tap { seen << event } }))
    builder = described_class.new(config)
    result = builder.build(:identify, { user_id: 'u', traits: { plan: 'event' } }, { traits: { plan: 'batch' }, library: 'other' })
    expect(seen.first.dig(:context, :traits, :plan)).to eq('batch')
    expect(result.dig(:context, :library, :name)).to eq('rudderanalytics-ruby')
  end

  it 'rejects duplicate top-level wire names before JSON encoding' do
    [{ 'context' => {} }, { 'userId' => false }, { 'messageId' => '' }].each do |patch|
      analytics = client(before_enqueue: ->(event) { event.merge(patch) }, before_enqueue_on_error: :drop)
      analytics.track(attrs)
      expect(analytics.test_queue.count).to eq(0)
    end
  end

  it 'checks original caller fields on fallback and preserves the queued serialization error route' do
    errors = Queue.new
    analytics = client(test: false, stub: true, before_enqueue: ->(_) { raise 'hook' },
                       on_error: ->(status, _) { errors << status })
    expect { analytics.track(attrs.merge(traits: 'bad')) }.to raise_error(ArgumentError, /traits/)
    expect { analytics.track(attrs.merge(timestamp: 'bad')) }.to raise_error(ArgumentError, /Timestamp/)
    expect(analytics.track(attrs.merge(properties: { value: "\xff".dup.force_encoding('UTF-8') }))).to be(true)
    analytics.flush
    expect(errors.pop(true)).to eq(-1)
  end

  it 'lets hooks repair timestamps and validates the selected wire values' do
    time = Time.utc(2026, 1, 2, 3, 4, 5)
    repaired = client(before_enqueue: ->(event) { event.merge(timestamp: time) })
    repaired.track(attrs.merge(timestamp: 'bad'))
    expect(repaired.test_queue.track.first[:timestamp]).to eq('2026-01-02T03:04:05.000Z')
    [{ timestamp: {} }, { timestamp: 'bad' }, { sentAt: false }].each do |patch|
      invalid = client(before_enqueue: ->(event) { event.merge(patch) }, before_enqueue_on_error: :drop)
      invalid.track(attrs)
      expect(invalid.test_queue.count).to eq(0)
    end
  end
end
