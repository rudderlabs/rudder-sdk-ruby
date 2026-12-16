# frozen_string_literal: true

require 'spec_helper'
require 'isolated/json_example'
require 'rudder-sdk-ruby'

describe 'with active_support' do
  before do
    require 'active_support'
    require 'active_support/json'
  end

  it 'retains redactions when Rails encodes non-finite numbers as null' do
    hook = lambda do |event|
      event[:properties].delete(:secret)
      event
    end
    %i[send drop].each do |policy|
      client = Rudder::Analytics.new(write_key: 'key', data_plane_url: 'https://example.test', test: true,
                                     before_enqueue: hook, before_enqueue_on_error: policy)
      client.track(user_id: 'u', event: 'click', properties: { value: Float::NAN, secret: 'private' })
      expect(JSON.parse(client.test_queue.track.first.to_json)['properties']).to eq('value' => nil)
    end
  end

  it 'applies the hook policy when Rails cannot encode a cycle introduced by the hook' do
    hook = lambda do |event|
      event[:properties][:self] = event[:properties]
      event
    end
    %i[send drop].each do |policy|
      client = Rudder::Analytics.new(write_key: 'key', data_plane_url: 'https://example.test', test: true,
                                     before_enqueue: hook, before_enqueue_on_error: policy)
      client.track(user_id: 'u', event: 'click', properties: { plan: 'original' })
      selected = client.test_queue.track.first
      expect(selected&.fetch(:properties)).to eq(policy == :send ? { plan: 'original' } : nil)
    end
  end

  it 'handles direct cycles after hook selection even with Rails JSON loaded' do
    options = { write_key: 'key', data_plane_url: 'https://example.test', stub: true }
    properties = {}
    properties[:self] = properties
    attrs = { user_id: 'u', event: 'test', properties: properties }
    identity = options.merge(before_enqueue: ->(event) { event })
    expect { Rudder::SyncAnalytics.new(identity).track(attrs) }.to raise_error(ArgumentError)
    drop = Rudder::SyncAnalytics.new(identity.merge(before_enqueue_on_error: :drop))
    expect(drop.track(attrs).kind).to eq(:dropped)
    repair = Rudder::SyncAnalytics.new(options.merge(before_enqueue: ->(event) { event.merge(properties: {}) }))
    expect(repair.track(attrs)).to be_success
  end

  include_examples 'message_batch_json'

  it 'uses Rails JSON for queued gzip and replays the same bytes' do
    config = Rudder::Analytics::Configuration.new({ write_key: 'key', data_plane_url: 'https://example.test' })
    transport = Rudder::Analytics::Transport.new(config)
    account = Object.new
    expect(account).to receive(:as_json).once.and_return({ 'plan' => 'pro' })
    batch = double(messages: [{ properties: { list: [account, Time.utc(2026, 1, 1, 1, 2, 3, 456_000)] } }])
    bodies = []
    allow(transport).to receive(:sleep)
    allow(transport).to receive(:perform_request) do |_key, body, *_args|
      bodies << body
      [bodies.length == 1 ? 503 : 200, '{}', nil, {}, nil]
    end
    expect(transport.send('key', batch)).to be_success
    expect(bodies.length).to eq(2)
    expect(bodies.last).to equal(bodies.first)
    payload = JSON.parse(Zlib::GzipReader.new(StringIO.new(bodies.first)).read)
    expect(payload.dig('batch', 0, 'properties', 'list')).to eq([{ 'plan' => 'pro' }, '2026-01-01T01:02:03.456Z'])
  end
end
