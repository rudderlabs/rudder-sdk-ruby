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
        @hook = config.before_enqueue
        @policy = config.before_enqueue_on_error
      end

      def build(type, attrs, context = nil, integrations = nil)
        fields = symbolize_keys(attrs)
        fields[:context] = (fields[:context] || {}).merge(context || {})
        fields[:integrations] = integrations if integrations
        original = FieldParser.public_send("parse_for_#{type}", fields, :validate => @hook.nil?)
        return original unless @hook

        apply_hook(original)
      end

      private

      def apply_hook(original)
        result = @hook.call(copy_event(original))
        if result.nil?
          logger.debug("before_enqueue dropped #{original[:type]} event #{original[:messageId]}")
          return
        end

        FieldParser.validate_event!(result)
        restore_metadata(result, original)
      rescue StandardError => e
        action = @policy == :drop ? 'dropping the event' : 'sending the original event'
        logger.error("before_enqueue failed for #{original[:type]} event #{original[:messageId]}, #{action}. #{e}")
        return if @policy == :drop

        FieldParser.validate_event!(original)
        original
      end

      def restore_metadata(result, original)
        result[:context] ||= {}
        library = original[:context][:library]
        logger.warn('before_enqueue: restored channel and context.library') if result[:channel] != original[:channel] || result[:context][:library] != library
        result[:channel] = original[:channel]
        result[:context][:library] = library
        result[:messageId] = original[:messageId] if result[:messageId].to_s.empty?
        result
      end
    end
  end
end
