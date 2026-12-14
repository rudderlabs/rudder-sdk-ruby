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
end
