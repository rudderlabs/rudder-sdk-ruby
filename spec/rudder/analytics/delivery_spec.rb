# frozen_string_literal: true

require 'spec_helper'
require 'socket'

RSpec.describe Rudder::Analytics::Delivery do
  let(:settings) { { :write_key => 'key', :data_plane_url => 'https://example.test', :retry_jitter_ratio => 0 } }
  let(:mode) { :queued }
  let(:delivery) { described_class.new(Rudder::Analytics::Configuration.new(settings, mode)) }

  it 'starts a new retry sequence for each batch and counts real attempts' do
    expect(delivery.begin_attempt).to be_empty
    result = delivery.classify(408, 'timeout', 'Request Timeout', {}, nil)
    expect(result.kind).to eq(:retrying)
    expect(result.next_delay_ms).to eq(100)
    expect(delivery.begin_attempt).to include('Rsa-Retry-Attempt' => '1', 'Rsa-Retry-Reason' => 'server-408',
                                              'Rsa-Since-First-Attempt' => /\A\d+\z/, 'Rsa-Since-Last-Attempt' => /\A\d+\z/)
    expect(delivery.classify(200, '', 'OK', {}, nil).attempts).to eq(2)
  end

  it 'preserves singleton methods and isolates the policy state for each delivery' do
    policy = Object.new
    def policy.next_interval
      @delay = (@delay || 0) + 10
    end

    settings[:backoff_policy] = policy.freeze
    %i[queued direct].each do |mode|
      batch = described_class.new(Rudder::Analytics::Configuration.new(settings, mode))
      batch.begin_attempt
      expect(batch.classify(503, '', '', {}, nil).next_delay_ms).to eq(10)
    end
  end

  it 'does not fit a retry at the elapsed deadline' do
    delivery.begin_attempt
    allow(delivery).to receive(:remaining).and_return(2)
    result = delivery.classify(503, '', 'Busy', { 'Retry-After' => '2' }, nil)
    expect(result.kind).to eq(:retry_exhausted)
    expect(result.retry_after_ms).to eq(2000)
  end

  it 'does not reset the attempt limit after a status change' do
    settings[:retries] = 2
    delivery.begin_attempt
    expect(delivery.classify(429, '', '', { 'retry-after' => '1.2' }, nil).next_delay_ms).to eq(100)
    delivery.begin_attempt
    error = delivery.classify(-1, 'timeout', nil, {}, Timeout::Error.new)
    expect(error.kind).to eq(:retry_exhausted)
    expect(error.retry_reason).to eq('client-timeout')
    expect(error.status_text).to be_nil
  end

  it 'reports the server message for a terminal failure' do
    delivery.begin_attempt
    result = delivery.classify(400, '{"message":"bad payload"}', 'Bad Request', {}, nil)
    expect(result.reason).to eq('bad payload')
    expect(result.kind).to eq(:terminal)
  end

  it 'maps HTTP 401 to invalid-write-key as a terminal failure' do
    delivery.begin_attempt
    result = delivery.classify(401, '{"message":"Invalid write key"}', 'Unauthorized', {}, nil)
    expect(result).to have_attributes(kind: :terminal, status: 401, retry_reason: 'invalid-write-key', reason: 'Invalid write key')
    expect(result).to be_final
  end

  [Errno::EPIPE, Errno::ECONNABORTED].each do |error_class|
    it "retries #{error_class} with client-network reason" do
      delivery.begin_attempt
      result = delivery.classify(-1, 'broken connection', nil, {}, error_class.new)
      expect(result).to have_attributes(kind: :retrying, retry_reason: 'client-network')
    end
  end

  it 'reports HTTP 413 once and preserves the response details after the body arrives' do
    %i[queued direct].each do |profile|
      batch = described_class.new(Rudder::Analytics::Configuration.new(settings, profile))
      batch.begin_attempt
      headers = batch.classify(413, '', 'Content Too Large', {}, nil)
      expect(headers.kind).to eq(:payload_too_large)
      result = batch.finish_read(headers, '{"message":"event exceeds limit"}')
      expect(result).to have_attributes(kind: :payload_too_large, retry_reason: 'payload-too-large',
                                        status: 413, status_text: 'Content Too Large', reason: 'event exceeds limit',
                                        attempts: 1, next_delay_ms: nil)
      expect(result).to be_final
    end
  end

  context 'with a direct client' do
    let(:mode) { :direct }

    [429, 503].each do |code|
      it "returns immediately for a #{code} above the blocking limit" do
        delivery.begin_attempt
        result = delivery.classify(code, '', '', { 'retry-after' => '60' }, nil)
        expect(result.kind).to eq(code == 429 ? :rate_limited : :retryable_later)
        expect(result.next_delay_ms).to eq(60_000)
        expect(result).to be_final
      end
    end
  end
end

RSpec.describe Rudder::Analytics::HttpAttempt do
  let(:http) { double(:started? => true, :finish => nil) }
  let(:response) { Net::HTTPResponse.new('1.1', '429', 'Too Many Requests') }

  before do
    response['Retry-After'] = '8'
    allow(http).to receive(:request).and_yield(response)
  end

  it 'stops reading at the diagnostic limit, preserving headers and status' do
    allow(response).to receive(:read_body) do |&receive|
      receive.call("{#{'x' * 65_534}é")
      raise RSpec::Expectations::ExpectationNotMetError, 'unexpected second read'
    end
    status, body, text, headers, error = described_class.new(http).run(nil, '', 1)
    expect([status, text, headers['retry-after'], error]).to eq([429, 'Too Many Requests', '8', nil])
    expect(body).to be_valid_encoding
    expect(body).to eq("{#{'x' * 65_534}�")
    expect(http).to have_received(:finish)
  end

  [200, 400, 503].each do |code|
    it "keeps #{code} after a timed out body" do
      allow(response).to receive(:code).and_return(code.to_s)
      allow(response).to receive(:read_body).and_raise(Net::ReadTimeout)
      result = described_class.new(http).run(nil, '', 1)
      expect(result.first).to eq(code)
      expect(result[3]['retry-after']).to eq('8')
      expect(result.last).to be_nil
    end
  end

  it 'bounds a stalled response body on a local server and keeps status and headers' do
    server = TCPServer.new('127.0.0.1', 0)
    port = server.addr[1]
    release = Queue.new
    server_thread = Thread.new do
      socket = server.accept
      begin
        loop do
          line = socket.gets
          break if line.nil? || line == "\r\n"
        end
        socket.write("HTTP/1.1 503 Service Unavailable\r\nRetry-After: 8\r\nContent-Length: 1000\r\n\r\n{\"partial\":")
        socket.flush
        release.pop
      rescue IOError, SystemCallError
        nil
      ensure
        socket.close unless socket.closed?
      end
    end

    real_http = Net::HTTP.new('127.0.0.1', port)
    real_http.open_timeout = 2
    real_http.read_timeout = 10
    real_http.max_retries = 0
    request = Net::HTTP::Post.new('/v1/batch', { 'Content-Type' => 'application/json' })

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    status, body, text, headers, error = described_class.new(real_http).run(request, '{}', 0.2)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    expect(elapsed).to be < 1.5
    expect([status, text, headers['retry-after'], error]).to eq([503, 'Service Unavailable', '8', nil])
    expect(body).to eq('{"partial":')
  ensure
    release << true if release
    server.close if server && !server.closed?
    server_thread&.join(2)
  end
end

RSpec.describe 'queued retry configuration' do
  let(:settings) { { :write_key => 'key', :data_plane_url => 'https://example.test' } }

  it 'uses the default for an explicitly nil retry limit' do
    options = settings.merge(:max_blocking_retry_delay => nil, :retries => nil, :max_retry_delay => nil, :retry_jitter_ratio => nil)
    config = Rudder::Analytics::Configuration.new(options)
    expect([config.retries, config.max_retry_delay, config.retry_jitter_ratio]).to eq([10, 30_000, 0.2])
  end

  it 'does not block or send early during an excessive server cooldown' do
    transport = Rudder::Analytics::Transport.new(Rudder::Analytics::Configuration.new(settings))
    batch = double(:messages => [{ :messageId => 'one' }])
    expect(transport).not_to receive(:sleep)
    expect(transport).to receive(:perform_request).once.and_return([429, '', 'Busy', { 'retry-after' => '3600' }, nil])
    expect(transport.send('key', batch).kind).to eq(:retry_exhausted)
    2.times do
      result = transport.send('key', double(:messages => [{ :messageId => 'two' }]))
      expect([result.kind, result.attempts, result.status]).to eq([:rate_limited, 0, 429])
      expect(result.next_delay_ms).to be > 3_500_000
    end
  end

  [400, -1].each do |status|
    it "logs a terminal status #{status} without sensitive diagnostics" do
      transport = Rudder::Analytics::Transport.new(Rudder::Analytics::Configuration.new(settings))
      exception = ArgumentError.new('private detail') if status == -1
      allow(transport).to receive(:perform_request).and_return([status, 'private detail', nil, {}, exception])
      expect(transport.logger).to receive(:error).once.with(/terminal, status #{status}, reason [a-z0-9-]+, attempts 1\z/)
      result = transport.send('key', double(:messages => [{ :messageId => 'one' }]))
      expect(result.error).to eq('private detail')
    end
  end

  it 'starts independent deliveries at the first configured delay' do
    policy = Rudder::Analytics::BackoffPolicy.new(:min_timeout_ms => 80, :randomization_factor => 0)
    options = settings.merge(:backoff_policy => policy, :max_blocking_retry_delay => 100)
    config = Rudder::Analytics::Configuration.new(options, :direct)
    deliveries = Array.new(2) { Rudder::Analytics::Delivery.new(config) }
    deliveries.each do |delivery|
      delivery.begin_attempt
      result = delivery.classify(503, '', 'Busy', {}, nil)
      expect([result.kind, result.next_delay_ms]).to eq([:retrying, 80])
    end
  end

  it 'reports a batch encoding failure and processes the next queued event' do
    reports = []
    options = settings.merge(:batch_size => 1, :on_error => proc { |status, error| reports << [status, error.to_s] })
    queue = Queue.new
    queue << { :properties => { :v => 98.times.reduce(1) { |value, _| [value] } } }
    queue << { :event => 'next' }
    worker = Rudder::Analytics::Worker.new(queue, Rudder::Analytics::Configuration.new(options))
    transport = worker.instance_variable_get(:@transport)
    expect(transport).to receive(:perform_request).once.and_return([200, '', 'OK', {}, nil])
    worker.run
    sleep 0.01 while worker.is_requesting?
    expect(reports).to eq([[-1, 'Batch encoding failed: JSON::NestingError']])
    expect(queue).to be_empty
  end

  it 'converts direct envelope encoding errors to ArgumentError before HTTP' do
    config = Rudder::Analytics::Configuration.new(settings, :direct)
    transport = Rudder::Analytics::Transport.new(config)
    batch = double(:messages => [{ :properties => { :v => 98.times.reduce(1) { |value, _| [value] } } }])
    expect(transport).not_to receive(:perform_request)
    expect { transport.send('key', batch) }.to raise_error(ArgumentError, /Batch encoding/)
  end
end
