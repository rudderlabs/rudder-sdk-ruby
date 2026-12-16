# frozen_string_literal: true

require 'rudder/analytics/backoff_policy'
require 'rudder/analytics/defaults'
require 'net/http'
require 'net/https'
require 'time'

module Rudder
  class Analytics
    class RetryPolicy
      include Rudder::Analytics::Defaults::Request

      RETRYABLE_ERRORS = [
        Timeout::Error,
        EOFError,
        IOError,
        SocketError,
        Errno::ECONNABORTED,
        Errno::ECONNREFUSED,
        Errno::ECONNRESET,
        Errno::EHOSTUNREACH,
        Errno::ENETUNREACH,
        Errno::EPIPE,
        Errno::ETIMEDOUT,
        Net::OpenTimeout,
        Net::ReadTimeout,
        Net::ProtocolError,
        OpenSSL::SSL::SSLError
      ].freeze

      attr_reader :backoff_policy, :max_retries

      def self.from_config(config, backoff_policy = config.backoff_policy)
        backoff_policy ||= Rudder::Analytics::BackoffPolicy.new(backoff_options(config))
        new(
          :retries => config.retries.nil? ? RETRIES : config.retries,
          :backoff_policy => backoff_policy
        )
      end

      def self.backoff_options(config)
        {
          :min_timeout_ms => config.retry_base_delay || BackoffPolicy::MIN_TIMEOUT_MS,
          :max_timeout_ms => config.max_retry_delay || BackoffPolicy::MAX_TIMEOUT_MS,
          :multiplier => BackoffPolicy::MULTIPLIER,
          :randomization_factor => config.retry_jitter_ratio || BackoffPolicy::RANDOMIZATION_FACTOR
        }
      end

      def initialize(options = {})
        @max_retries = normalize_max_retries(options)
        @backoff_policy = options[:backoff_policy] || Rudder::Analytics::BackoffPolicy.new
      end

      def max_attempts
        @max_retries + 1
      end

      def retryable_status_code?(status_code)
        status_code.zero? || (status_code.between?(400, 599) && ![400, 401, 403, 404, 413, 415, 422].include?(status_code))
      end

      def retryable_exception?(exception)
        RETRYABLE_ERRORS.any? { |error_class| exception.is_a?(error_class) }
      end

      def retry_delay_in_seconds(headers = {})
        floor = retry_after_ms(headers) || 0
        delay = if @backoff_policy.method(:next_interval).arity.zero?
                  @backoff_policy.next_interval
                else
                  @backoff_policy.next_interval(floor)
                end
        [delay, floor].max / 1000.0
      end

      def retry_after_ms(headers)
        pair = headers.find { |name, _| name.to_s.casecmp?('Retry-After') }
        value = pair&.last.to_s.strip
        return unless value.match?(/\A[0-9]+\z/)

        # Saturate unrepresentable delays rather than retrying before the server allows.
        digits = value.sub(/\A0+/, '')
        digits.length > 15 ? 10**18 : digits.to_i * 1000
      end

      private

      def normalize_max_retries(options)
        if options.has_key?(:max_retries)
          [options[:max_retries].to_i, 0].max
        elsif options.has_key?(:retries)
          [options[:retries].to_i - 1, 0].max
        else
          MAX_RETRIES
        end
      end
    end
  end
end
