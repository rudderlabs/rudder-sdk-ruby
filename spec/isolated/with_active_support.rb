# frozen_string_literal: true

require 'spec_helper'
require 'isolated/json_example'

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

  include_examples 'message_batch_json'
end
