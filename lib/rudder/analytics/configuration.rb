# frozen_string_literal: true

require 'json'
require 'rudder/analytics/utils'

module Rudder
  class Analytics
    class Configuration
      include Rudder::Analytics::Utils

      attr_reader :write_key, :data_plane_url, :on_error, :on_error_with_messages, :stub, :gzip, :ssl, :batch_size, :test, :max_queue_size, :backoff_policy, :retries, :retry_base_delay,
                  :max_retry_delay, :retry_jitter_ratio, :max_elapsed_retry_time, :max_blocking_retry_delay, :before_enqueue, :before_enqueue_on_error

      def initialize(settings = {}, mode = :queued)
        symbolized_settings = symbolize_keys(settings)

        configure_hook(symbolized_settings)
        @mode = mode
        @test = symbolized_settings[:test]
        @max_queue_size = symbolized_settings[:max_queue_size] || Defaults::Queue::MAX_SIZE
        @ssl = symbolized_settings[:ssl]
        @on_error = symbolized_settings[:on_error] || proc { |status, error| }
        @on_error_with_messages = symbolized_settings[:on_error_with_messages] || proc { |status, error, messages| }
        @stub = symbolized_settings[:stub]
        @batch_size = symbolized_settings[:batch_size] || Defaults::MessageBatch::MAX_SIZE
        @gzip = symbolized_settings[:gzip]
        @backoff_policy = symbolized_settings[:backoff_policy]
        configure_retry(symbolized_settings)
        configure_credentials(symbolized_settings)
      end

      def direct?
        @mode == :direct
      end

      # Keep hook validation and HTTP encoding on the same JSON path.
      # The queued gzip path supports Rails as_json, as in v3.
      def encode_payload(payload)
        return JSON.generate(payload) if direct? || gzip == false

        payload.to_json
      rescue SystemStackError
        # Older ActiveSupport encoders recurse on cycles.
        raise JSON::NestingError, 'Recursive JSON payload'
      end

      private

      def configure_credentials(settings)
        @write_key = settings[:write_key]
        @data_plane_url = settings[:data_plane_url]
        raise ArgumentError, 'Missing required option :write_key' unless @write_key.is_a?(String) && !@write_key.strip.empty?
        raise ArgumentError, 'Missing required option :data_plane_url' unless @data_plane_url.is_a?(String) && !@data_plane_url.strip.empty?
      end

      def configure_hook(settings)
        @before_enqueue = settings[:before_enqueue]
        @before_enqueue_on_error = settings.fetch(:before_enqueue_on_error, :send)
        raise ArgumentError, 'before_enqueue must be callable' unless @before_enqueue.nil? || @before_enqueue.respond_to?(:call)
        raise ArgumentError, 'before_enqueue_on_error must be :send or :drop' unless %i[send drop].include?(@before_enqueue_on_error)
      end

      def configure_retry(settings)
        settings = settings.compact
        validate_options(settings)
        configure_limits(settings)
      end

      def validate_options(settings)
        removed = settings.keys & %i[retry_enabled respect_retry_after]
        removed += settings.keys & %i[max_queue_size batch_size test on_error on_error_with_messages max_retries logger http_options] if direct?
        raise ArgumentError, "Unsupported options: #{removed.join(', ')}" unless removed.empty?
        raise ArgumentError, 'max_blocking_retry_delay is direct only' if !direct? && settings.has_key?(:max_blocking_retry_delay)
      end

      def configure_limits(settings)
        @retries = Integer(settings.fetch(:retries, Defaults::Request::RETRIES)).clamp(1, 11)
        @retry_base_delay = Integer(settings.fetch(:retry_base_delay, 100)).clamp(10, 30000)
        cap = settings.fetch(:max_retry_delay) { settings.fetch(:maximum_backoff_duration, 30000) }
        @max_retry_delay = Integer(cap).clamp(@retry_base_delay, 300_000)
        @retry_jitter_ratio = Float(settings.fetch(:retry_jitter_ratio, 0.2)).clamp(0, 1)
        @max_elapsed_retry_time = Integer(settings.fetch(:max_elapsed_retry_time, direct? ? 30000 : 300_000)).clamp(100, 300_000)
        @max_blocking_retry_delay = Integer(settings.fetch(:max_blocking_retry_delay, 5000)).clamp(100, 300_000) if direct?
      end
    end
  end
end
