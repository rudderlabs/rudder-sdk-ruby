# frozen_string_literal: true

require 'rudder/analytics/utils'
require 'rudder/analytics/field_parser'
require 'rudder/analytics/logging'

module Rudder
  class Analytics
    class EventBuilder
      include Utils
      include Logging

      def initialize(config)
        @config = config
        @hook = config.before_enqueue
        @policy = config.before_enqueue_on_error
      end

      def build(type, attrs, context = nil, integrations = nil)
        raise ArgumentError, 'Expected a Hash' unless attrs.is_a?(Hash)

        fields = symbolize_keys(attrs)
        fields[:context] = fields[:context].nil? ? {} : fields[:context].dup
        fields[:integrations] = integrations if integrations
        original = FieldParser.public_send("parse_for_#{type}", fields, :validate => @hook.nil?)
        merge_context(original[:context], context) if context && original[:context].is_a?(Hash)
        return original unless @hook

        apply_hook(type, original, fields)
      end

      private

      # Batch values override even fields supplied by identify enrichment.
      def merge_context(target, defaults)
        defaults.each do |key, value|
          next if key.to_s == 'library'

          target.delete(key.to_s) if key.is_a?(Symbol)
          target.delete(key.to_sym) if key.is_a?(String)
          target[key] = value
        end
      end

      def apply_hook(type, original, fields)
        result = @hook.call(copy_event(original))
        if result.nil?
          logger.debug("before_enqueue dropped #{original[:type]} event #{original[:messageId]}")
          return
        end

        event = FieldParser.validate_event!(result)
        restore_metadata(event, original)
        # Direct size checks include the batch envelope. Check encoding here
        # and leave byte limits to the normal client-specific size checks.
        @config.encode_payload(@config.direct? ? { :batch => [event] } : event)
        event
      rescue StandardError => e
        action = @policy == :drop ? 'dropping the event' : 'sending the original event'
        logger.error("before_enqueue failed for #{original[:type]} event #{original[:messageId]}, #{action}. #{e}")
        return if @policy == :drop

        FieldParser.validate_call!(type, fields)
        original
      end

      def restore_metadata(result, original)
        result[:context] ||= {}
        library = FieldParser.library_info
        supplied = result[:context][:library]
        supplied = stringify_keys(supplied) if supplied.is_a?(Hash)
        logger.warn('before_enqueue: restored channel and context.library') if result[:channel] != original[:channel] || supplied != stringify_keys(library)
        result[:channel] = original[:channel]
        result[:context][:library] = library
        result[:messageId] = original[:messageId] if result[:messageId].to_s.empty?
        result
      end
    end
  end
end
