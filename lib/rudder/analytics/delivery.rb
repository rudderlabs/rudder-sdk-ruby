# frozen_string_literal: true

require 'rudder/analytics/response'
require 'rudder/analytics/retry_policy'

module Rudder
  class Analytics
    # One instance per batch. Only a new HTTP attempt advances the retry headers.
    class Delivery
      attr_reader :attempts, :started_at, :status, :retry_after_ms, :reason, :delay

      def initialize(config)
        @policy = RetryPolicy.from_config(config, config.backoff_policy&.clone(:freeze => false))
        @attempts = 0
        @status = -1
        @started_at = now
        @deadline = @started_at + (config.max_elapsed_retry_time / 1000.0)
        @blocking_limit = config.max_blocking_retry_delay
      end

      def remaining
        @deadline - now
      end

      def begin_attempt
        time = now
        headers = if attempts.zero?
                    {}
                  else
                    {
                      'Rsa-Retry-Attempt' => attempts.to_s,
                      'Rsa-Since-Last-Attempt' => milliseconds(time - @last_at).to_s,
                      'Rsa-Since-First-Attempt' => milliseconds(time - started_at).to_s,
                      'Rsa-Retry-Reason' => reason
                    }
                  end
        @attempts += 1
        @last_at = time
        headers
      end

      def classify(status, body, text, headers, exception)
        @status = status
        @body = body
        @text = text
        @reason = retry_reason(exception)
        @retry_after_ms = @policy.retry_after_ms(headers)
        @delay = nil
        return result(:success) if status.between?(200, 299)
        return result(:payload_too_large) if status == 413
        return result(:terminal) unless retryable?(exception)
        return result(:retry_exhausted) if attempts >= @policy.max_attempts

        @delay = @policy.retry_delay_in_seconds(headers)
        return result(status == 429 ? :rate_limited : :retryable_later) if @blocking_limit && delay * 1000 > @blocking_limit
        return result(:retry_exhausted) if delay >= remaining

        result(:retrying)
      end

      # Header classification can already have been handed to a waiting flush.
      # Attach diagnostics without incrementing the policy's backoff counter.
      def finish_read(response, body)
        @body = body
        return result(:retry_exhausted) if !response.final? && delay >= remaining

        result(response.kind)
      end

      def result(kind)
        Response.new(status, @body, :status_text => @text, :kind => kind, :attempts => attempts,
                                    :retry_reason => reason, :retry_after_ms => retry_after_ms,
                                    :next_delay_ms => delay && (delay * 1000).ceil, :elapsed_ms => milliseconds(now - started_at))
      end

      private

      def retryable?(exception)
        exception ? @policy.retryable_exception?(exception) : @policy.retryable_status_code?(status)
      end

      def retry_reason(exception)
        return 'invalid-write-key' if status == 401
        return 'payload-too-large' if status == 413
        return 'client-timeout' if exception.is_a?(Timeout::Error)
        return 'client-network' if exception || status.zero?

        "server-#{status}" unless status.between?(200, 299)
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def milliseconds(seconds)
        (seconds * 1000).floor
      end
    end
  end
end
