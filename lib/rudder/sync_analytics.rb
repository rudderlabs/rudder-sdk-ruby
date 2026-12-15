# frozen_string_literal: true

require 'rudder/analytics'

module Rudder
  # Blocking delivery. Each call owns one transport and returns a Response.
  class SyncAnalytics
    EVENTS = %i[track identify page screen group alias].freeze

    # Collects actions for a single manual batch. Defaults affect subsequent actions.
    class Batch
      attr_writer :context, :integrations
      attr_reader :messages

      def initialize(builder)
        @builder = builder
        @messages = Analytics::MessageBatch.new(Analytics::Defaults::MessageBatch::MAX_SIZE)
        @submitted = false
      end

      EVENTS.each do |type|
        define_method(type) do |attrs|
          @submitted = true
          message = @builder.build(type, attrs, @context, @integrations)
          @messages << message if message
          nil
        rescue Analytics::MessageBatch::MessageTooLargeError, Analytics::MessageBatch::JSONGenerationError => e
          raise ArgumentError, e.message
        end
      end

      def validate!
        raise ArgumentError, 'A batch must contain at least one action' unless @submitted

        # A caller can edit nested properties after adding an event. Measure
        # the final JSON for each event and count the envelope and separators.
        envelope_size = JSON.generate(:batch => []).bytesize
        bytes = envelope_size
        messages.messages.each_with_index do |message, index|
          size = JSON.generate(:batch => [message]).bytesize - envelope_size
          raise ArgumentError, 'a message exceeded the maximum allowed size' if size > Analytics::Defaults::Message::MAX_BYTES

          bytes += size
          bytes += 1 unless index.zero?
        end
        raise ArgumentError, 'Max batch size is 500 KB' if bytes > Analytics::Defaults::MessageBatch::MAX_BYTES
      rescue JSON::JSONError => e
        raise ArgumentError, "Batch encoding failed: #{e.class}"
      end
    end

    # @param options [Hash] delivery options, including write_key and data_plane_url
    def initialize(options = {})
      @config = Analytics::Configuration.new(options, :direct)
      @builder = Analytics::EventBuilder.new(@config)
    end

    EVENTS.each do |type|
      define_method(type) do |attrs|
        batch { |actions| actions.public_send(type, attrs) }
      end
    end

    # @yield [Batch] add one or more events before sending
    # @return [Analytics::Response] one result for the whole call
    def batch
      actions = Batch.new(@builder)
      yield actions
      actions.validate!
      return Analytics::Response.new(0, nil, :kind => :dropped) if actions.messages.empty?

      transport = Analytics::Transport.new(@config)
      transport.send(@config.write_key, actions.messages)
    ensure
      transport&.shutdown
    end

    # Direct sends have no background work.
    # @return [nil]
    def flush; end
  end
end
