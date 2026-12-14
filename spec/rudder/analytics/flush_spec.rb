# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'queued flush deadline (SDK-DELIVERY-SERVER-004)' do
  it 'hands off each new failure once, in order, even while the first callback blocks' do
    stub_const('Rudder::Analytics::Client::FLUSH_TIMEOUT', 0.02)
    reports = Queue.new
    properties = Queue.new
    gate = Queue.new
    started = Queue.new
    unblock = Queue.new
    settings = { :write_key => 'key', :data_plane_url => 'https://example.test', :retries => 3,
                 :on_error_with_messages => proc do |_, _, messages|
                   data = messages.first[:properties]
                   properties << data['plan']&.dup
                   data['plan']&.clear
                 end,
                 :on_error => proc do |_, error|
                   reports << error.response
                   unblock.pop if error.response.attempts == 1
                 end }
    delivery = Rudder::Analytics::Delivery.new(Rudder::Analytics::Configuration.new(settings))
    transport = double(:shutdown => nil)
    allow(Rudder::Analytics::Transport).to receive(:new).and_return(transport)
    allow(transport).to receive(:send) do |_, _, &record|
      [408, 503].each do |code|
        delivery.begin_attempt
        delivery.classify(code, 'error', 'Busy', {}, nil)
        record.call(delivery)
        started << true
        gate.pop
      end
      delivery.begin_attempt
      delivery.classify(429, 'last', 'Too many requests', {}, nil)
    end
    client = Rudder::Analytics.new(settings)
    client.track(:user_id => 'u', :event => 'test', :properties => { 'plan' => String.new('trial') })
    Timeout.timeout(3) do
      started.pop
      expect(client.flush).to be_nil
      first = reports.pop
      expect([first.status, first.kind, first.final?]).to eq([408, :retrying, false])
      expect(first.elapsed_ms).to be >= 15
      client.flush
      gate << true
      started.pop
      client.flush
      expect(reports).to be_empty
      gate << true
      unblock << true
      expect(reports.pop.status).to eq(503)
      last = reports.pop
      expect([last.status, last.kind, last.final?]).to eq([429, :retry_exhausted, true])
      client.flush
      expect(3.times.map { properties.pop }).to eq(%w[trial trial trial])
      expect(reports).to be_empty
    end
  ensure
    unblock << true
    2.times { gate << true }
  end
end
