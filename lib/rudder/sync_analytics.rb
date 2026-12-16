# frozen_string_literal: true

require 'rudder/analytics'

module Rudder
  # Blocking delivery. Each call owns one transport and returns a Response.
  class SyncAnalytics
    EVENTS = %i[track identify page screen group alias].freeze
    Payload = Struct.new(:messages)
    private_constant :Payload

    # Collects actions for a single manual batch. Defaults affect subsequent actions.
    class Batch
      attr_writer :context, :integrations

      def initialize(builder, messages = [])
        @builder = builder
        @messages = messages
        @envelope_size = JSON.generate(:batch => []).bytesize
        @submitted = false
      end

      EVENTS.each do |type|
        define_method(type) do |attrs|
          raise ArgumentError, 'Expected a Hash' unless attrs.is_a?(Hash)

          @submitted = true
          message = @builder.build(type, attrs, @context, @integrations)
          if message
            message_size(message)
            @messages << message
          end
          nil
        end
      end

      def validate!
        raise ArgumentError, 'A batch must contain at least one action' unless @submitted

        # Callers can edit nested fields after adding an event.
        bytes = @envelope_size + @messages.sum { |message| message_size(message) }
        bytes += @messages.length - 1 unless @messages.empty?
        raise ArgumentError, 'Max batch size is 500 KB' if bytes > Analytics::Defaults::MessageBatch::MAX_BYTES
      end

      private

      # Use the direct transport's bounded JSON encoder at insertion and
      # at close. Rails' Hash#to_json can recurse on a cyclic event.
      def message_size(message)
        begin
          size = JSON.generate(:batch => [message]).bytesize - @envelope_size
        rescue StandardError => e
          raise ArgumentError, "Batch encoding failed: #{e.class}"
        end
        raise ArgumentError, 'a message exceeded the maximum allowed size' if size > Analytics::Defaults::Message::MAX_BYTES

        size
      end
    end

    # @param options [Hash] delivery options, including write_key and data_plane_url
    def initialize(options = {})
      @config = Analytics::Configuration.new(options, :direct)
      @builder = Analytics::EventBuilder.new(@config)
    end

    # @!method track(attrs)
    #   @param attrs [Hash] event fields
    #   @return [Analytics::Response] result of this blocking call
    # @!method identify(attrs)
    #   @param attrs [Hash] event fields
    #   @return [Analytics::Response] result of this blocking call
    # @!method page(attrs)
    #   @param attrs [Hash] event fields
    #   @return [Analytics::Response] result of this blocking call
    # @!method screen(attrs)
    #   @param attrs [Hash] event fields
    #   @return [Analytics::Response] result of this blocking call
    # @!method group(attrs)
    #   @param attrs [Hash] event fields
    #   @return [Analytics::Response] result of this blocking call
    # @!method alias(attrs)
    #   @param attrs [Hash] event fields
    #   @return [Analytics::Response] result of this blocking call
    EVENTS.each do |type|
      define_method(type) do |attrs|
        batch { |actions| actions.public_send(type, attrs) }
      end
    end

    # @yield [Batch] add one or more events before sending
    # @return [Analytics::Response] one result for the whole call
    def batch
      messages = []
      actions = Batch.new(@builder, messages)
      yield actions
      actions.validate!
      return Analytics::Response.new(0, nil, :kind => :dropped) if messages.empty?

      transport = Analytics::Transport.new(@config)
      transport.send(@config.write_key, Payload.new(messages))
    ensure
      transport&.shutdown
    end

    # Direct sends have no background work.
    # @return [nil]
    def flush; end
  end
end
