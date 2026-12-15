# frozen_string_literal: true

require 'json'
require 'rudder/analytics/utils'

module Rudder
  class Analytics
    class Configuration
      include Rudder::Analytics::Utils

      attr_reader :write_key, :data_plane_url, :on_error, :on_error_with_messages, :stub, :gzip, :ssl, :batch_size, :test, :max_queue_size, :backoff_policy, :retries, :retry_base_delay,
                  :max_retry_delay, :retry_jitter_ratio, :respect_retry_after, :before_enqueue, :before_enqueue_on_error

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
        @retries = settings[:retries]
        @retry_base_delay = normalize_non_negative_integer(settings[:retry_base_delay])
        @max_retry_delay = normalize_non_negative_integer(
          settings[:max_retry_delay] || settings[:maximum_backoff_duration]
        )
        @retry_jitter_ratio = normalize_jitter_ratio(settings[:retry_jitter_ratio])
        @respect_retry_after = normalize_respect_retry_after(settings)
      end

      def normalize_non_negative_integer(value)
        return nil if value.nil?

        [value.to_i, 0].max
      end

      def normalize_jitter_ratio(value)
        return nil if value.nil?

        value.to_f.clamp(0.0, 1.0)
      end

      def normalize_respect_retry_after(settings)
        return nil unless settings.has_key?(:respect_retry_after)

        settings[:respect_retry_after] ? true : false
      end
    end
  end
end
