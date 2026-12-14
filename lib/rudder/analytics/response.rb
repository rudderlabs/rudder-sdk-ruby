# frozen_string_literal: true

require 'json'

module Rudder
  class Analytics
    # Retain the two existing string callback signatures.
    class DeliveryError < String
      attr_reader :response

      def initialize(response)
        @response = response
        super(response.error.to_s)
      end
    end

    class Response
      attr_reader :status, :error, :status_text, :kind, :attempts, :retry_reason, :retry_after_ms, :elapsed_ms, :next_delay_ms

      def initialize(status = 200, error = nil, **details)
        @status = status
        @error = error
        @status_text = details[:status_text]
        @kind = details.fetch(:kind) { success? ? :success : :terminal }
        @attempts = details.fetch(:attempts, 0)
        @retry_reason = details[:retry_reason]
        @retry_after_ms = details[:retry_after_ms]
        @next_delay_ms = details[:next_delay_ms]
        @elapsed_ms = details.fetch(:elapsed_ms, 0)
      end

      def success?
        status.between?(200, 299)
      end

      def final?
        kind != :retrying
      end

      def at_handoff(started_at)
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
        self.class.new(status, error, :status_text => status_text, :kind => kind, :attempts => attempts,
                                      :retry_reason => retry_reason, :retry_after_ms => retry_after_ms,
                                      :next_delay_ms => next_delay_ms, :elapsed_ms => (elapsed * 1000).floor)
      end

      def reason
        parsed = JSON.parse(error.to_s)
        return error unless parsed.is_a?(Hash)

        [parsed['error'], parsed['message']].find { |v| v.is_a?(String) && !v.strip.empty? } || error
      rescue JSON::ParserError
        error
      end
    end
  end
end
