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
        result = delivery.classify(code, 'error', 'Busy', {}, nil)
        record.call(delivery, result)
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

  [200, 429].each do |code|
    it "uses #{code} headers while the retry body is stalled" do
      stub_const('Rudder::Analytics::Client::FLUSH_TIMEOUT', 0.02)
      reports = Queue.new
      reading = Queue.new
      release = Queue.new
      done = Queue.new
      http = double(:started? => true, :max_retries= => nil, :use_ssl= => nil, :read_timeout= => nil, :open_timeout= => nil)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:finish) { done << true }
      responses = [503, code, 200].map { |status| Net::HTTPResponse.new('1.1', status.to_s, 'status') }
      allow(responses.first).to receive(:read_body)
      allow(responses.last).to receive(:read_body)
      allow(responses[1]).to receive(:read_body) do
        reading << true
        release.pop
      end
      allow(http).to receive(:request) { |_, _, &read| read.call(responses.shift) }
      client = Rudder::Analytics.new(:write_key => 'key', :data_plane_url => 'https://example.test',
                                     :retry_base_delay => 10, :on_error => proc { |_, error| reports << error.response })
      client.track(:user_id => 'u', :event => 'test')
      Timeout.timeout(3) do
        reading.pop
        client.flush
        release << true
        done.pop
        if code == 429
          result = reports.pop
          expect([result.status, result.attempts, result.kind]).to eq([429, 2, :retrying])
        end
        expect(reports).to be_empty
      end
    ensure
      release << true
    end
  end

  it 'keeps delivering and reporting batch B in order while batch A callback is blocked' do
    stub_const('Rudder::Analytics::Client::FLUSH_TIMEOUT', 0.02)
    callback_started_a = Queue.new
    unblock_a = Queue.new
    batch_b_attempt1 = Queue.new
    allow_batch_b_attempt2 = Queue.new
    batch_b_exhausted = Queue.new
    ordered_reports = Queue.new
    ordered_messages = Queue.new

    settings = {
      :write_key => 'key',
      :data_plane_url => 'https://example.test',
      :batch_size => 1,
      :retries => 2,
      :on_error => proc do |_, error|
        ordered_reports << [error.response.status, error.response.kind, error.response.final?, error.response.attempts]
        if error.response.status == 400
          callback_started_a << true
          unblock_a.pop
        end
      end,
      :on_error_with_messages => proc do |_, error, messages|
        ordered_messages << [messages.first[:event], error.response.kind, error.response.final?]
      end
    }
    config = Rudder::Analytics::Configuration.new(settings)
    transport = double(:shutdown => nil)
    allow(Rudder::Analytics::Transport).to receive(:new).and_return(transport)
    allow(transport).to receive(:send) do |_, batch, &record|
      delivery = Rudder::Analytics::Delivery.new(config)
      delivery.begin_attempt
      if batch.messages.first[:event] == 'batch-A'
        delivery.classify(400, 'bad A', 'Bad Request', {}, nil)
      else
        first = delivery.classify(503, 'retry B', 'Busy', { 'Retry-After' => '60' }, nil)
        record.call(delivery, first)
        batch_b_attempt1 << true
        allow_batch_b_attempt2.pop
        delivery.begin_attempt
        final = delivery.classify(503, 'exhausted B', 'Busy', {}, nil)
        batch_b_exhausted << true
        final
      end
    end

    client = Rudder::Analytics.new(settings)
    Timeout.timeout(3) do
      client.track(:user_id => 'u', :event => 'batch-A')
      callback_started_a.pop

      client.track(:user_id => 'u', :event => 'batch-B')
      batch_b_attempt1.pop
      expect(client.flush).to be_nil

      # Batch A's callback is still blocked, so Batch B's reports are queued but have not started.
      expect(ordered_reports.pop).to eq([400, :terminal, true, 1])
      expect(ordered_reports).to be_empty

      allow_batch_b_attempt2 << true
      batch_b_exhausted.pop
      expect(ordered_reports).to be_empty

      unblock_a << true
      expect(ordered_reports.pop).to eq([503, :retrying, false, 1])
      expect(ordered_reports.pop).to eq([503, :retry_exhausted, true, 2])
      client.flush
      expect(ordered_reports).to be_empty
      expected_messages = [
        ['batch-A', :terminal, true],
        ['batch-B', :retrying, false],
        ['batch-B', :retry_exhausted, true]
      ]
      expect(3.times.map { ordered_messages.pop }).to eq(expected_messages)
    end
  ensure
    unblock_a << true
    allow_batch_b_attempt2 << true
  end

  it 'caps pending failure reports at max_queue_size and drops the oldest with an error log' do
    started = Queue.new
    unblock = Queue.new
    delivered = Queue.new
    config = Rudder::Analytics::Configuration.new(
      :write_key => 'key',
      :data_plane_url => 'https://example.test',
      :max_queue_size => 2,
      :on_error => proc do |status, _|
        delivered << status
        if status == 400
          started << true
          unblock.pop
        end
      end
    )
    worker = Rudder::Analytics::Worker.new(Queue.new, config)
    expect(worker.logger).to receive(:error).once.with(/Failure callback queue is full \(2\); dropped the oldest report/)

    Timeout.timeout(3) do
      worker.send(:enqueue_notification, Rudder::Analytics::Response.new(400, 'first'), [{ :event => '1' }])
      started.pop
      worker.send(:enqueue_notification, Rudder::Analytics::Response.new(401, 'second'), [{ :event => '2' }])
      worker.send(:enqueue_notification, Rudder::Analytics::Response.new(403, 'third'), [{ :event => '3' }])
      worker.send(:enqueue_notification, Rudder::Analytics::Response.new(404, 'fourth'), [{ :event => '4' }])
      unblock << true
      expect(3.times.map { delivered.pop }).to eq([400, 403, 404])
      sleep 0.01 while worker.is_requesting?
      expect(worker.is_requesting?).to eq(false)
      expect(delivered).to be_empty
    end
  ensure
    unblock << true
  end
end
