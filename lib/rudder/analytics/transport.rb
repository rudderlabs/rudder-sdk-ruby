# frozen_string_literal: true

require 'rudder/analytics/defaults'
require 'rudder/analytics/logging'
require 'rudder/analytics/delivery'
require 'rudder/analytics/http_attempt'
require 'json'
require 'uri'
require 'zlib'
require 'stringio'

module Rudder
  class Analytics
    class Transport
      include Defaults::Request
      include Logging

      attr_reader :stub

      def initialize(config)
        @config = config
        @stub = config.stub || false
        @path = PATH
        @gzip = config.gzip.nil? ? true : config.gzip
        @retry_policy = RetryPolicy.from_config(config)
        @retries = @retry_policy.max_attempts
        @backoff_policy = @retry_policy.backoff_policy
        uri = URI(config.data_plane_url)
        @http = Net::HTTP.new(uri.host, uri.port)
        @http.use_ssl = config.ssl.nil? ? true : config.ssl
        @http.read_timeout = 8
        @http.open_timeout = 4
        @http.max_retries = 0
      end

      def send(write_key, batch, &)
        if stub
          logger.debug("stubbed request to #{@path}")
          return Response.new(200, '{}')
        end

        blocked = wait_for_cooldown
        return finish_delivery(blocked) if blocked

        begin
          payload, headers = encoded_payload(:batch => batch.messages)
        rescue StandardError => e
          raise ArgumentError, "Batch encoding failed: #{e.class}" if @config.direct?

          return finish_delivery(Response.new(-1, "Batch encoding failed: #{e.class}"))
        end
        finish_delivery(deliver(write_key, payload, headers, &))
      end

      def shutdown
        @http.finish if @http.started?
      end

      private

      # Keep failures visible with the default no-op callbacks. Raw response
      # bodies, credentials and exception messages can contain customer data.
      def finish_delivery(result)
        unless result.success?
          logger.error("Delivery failed: #{result.kind}, status #{result.status}, " \
                       "reason #{result.retry_reason}, attempts #{result.attempts}")
        end
        result
      end

      def deliver(write_key, payload, headers, &observe)
        delivery = Delivery.new(@config)
        loop do
          budget = [delivery.remaining, 10].min
          return delivery.result(:retry_exhausted) unless budget.positive?

          attempt_headers = headers.merge(delivery.begin_attempt)
          result, exception = request_attempt(delivery, write_key, payload, attempt_headers, budget, &observe)
          record_cooldown(result)
          return result if result.final?

          pause(delivery, exception)
        end
      end

      def request_attempt(delivery, key, payload, headers, budget)
        classified = nil
        outcome = perform_request(key, payload, headers, budget) do |status, text, fields|
          classified = delivery.classify(status, nil, text, fields, nil)
          yield delivery, classified if block_given?
        end
        result = classified ? delivery.finish_read(classified, outcome[1]) : delivery.classify(*outcome)
        yield delivery, result if block_given?
        [result, outcome.last]
      end

      def perform_request(key, payload, headers, budget, &)
        request = Net::HTTP::Post.new(@path, headers)
        request.basic_auth(key, nil)
        HttpAttempt.new(@http).run(request, payload, budget, &)
      end

      def pause(delivery, exception)
        log_retry(delivery, exception)
        sleep(delivery.delay) if delivery.delay.positive?
      end

      def log_retry(delivery, exception)
        reason = exception ? "transport error #{exception.class.name}" : "status #{delivery.status}"
        remaining = @retries - delivery.attempts - 1
        logger.debug("Retrying request after #{reason} in #{delivery.delay}s " \
                     "(attempt #{delivery.attempts} of #{@retries}, #{remaining} retries left)")
      end

      # A queued transport belongs to one source URL and write key. Keep
      # the cooldown even if a 429 consumed the last attempt of this batch.
      def record_cooldown(result)
        return if @config.direct? || result.status != 429

        floor = result.next_delay_ms || result.retry_after_ms || @config.retry_base_delay
        @resume_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + (floor / 1000.0)
      end

      def wait_for_cooldown
        return unless @resume_at

        delay = @resume_at - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        # A server floor cannot be shortened. If no bounded wait can cover it,
        # report the unsent batch without consuming an attempt or clearing the floor.
        if delay * 1000 >= @config.max_elapsed_retry_time
          return Response.new(429, 'Source cooldown exceeds the wait budget', :kind => :rate_limited,
                                                                              :retry_reason => 'server-429', :next_delay_ms => (delay * 1000).ceil)
        end
        while delay.positive?
          sleep([delay, 60].min)
          delay = @resume_at - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end
        @resume_at = nil
      end

      def encoded_payload(payload)
        headers = HEADERS.dup
        # Queued gzip uses Rails as_json when loaded, as in v3. Direct
        # delivery uses the same encoder as its batch size checks.
        bytes = @gzip && !@config.direct? ? payload.to_json : JSON.generate(payload)
        if @gzip
          gzip = Zlib::GzipWriter.new(StringIO.new)
          gzip << bytes
          bytes = gzip.close.string
        else
          headers.delete('Content-Encoding')
        end
        [bytes, headers]
      end
    end
  end
end
