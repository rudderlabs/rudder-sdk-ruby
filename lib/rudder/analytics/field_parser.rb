# frozen_string_literal: true

require 'time'

module Rudder
  class Analytics
    # Handles parsing fields according to the RudderStack Spec
    #
    # @see https://www.rudderstack.com/docs/event-spec/standard-events/
    class FieldParser # rubocop:disable Metrics/ClassLength
      class << self
        include Rudder::Analytics::Utils

        # In addition to the common fields, track accepts:
        #
        # - "event"
        # - "properties"
        def parse_for_track(fields, validate: true)
          common = parse_common_fields(fields, :validate => validate)

          event = fields[:event]
          check_presence!(event, 'event') if validate

          common.merge({
            :type => 'track',
            :event => event.to_s
          })
        end

        # In addition to the common fields, identify accepts:
        #
        # - "traits"
        def parse_for_identify(fields, validate: true)
          common = parse_common_fields(fields, :validate => validate)

          # A caller's top-level traits replace either context spelling
          # before batch overrides and hook validation.
          if fields[:traits]
            common[:context].delete('traits')
            common[:context][:traits] = fields[:traits]
          end

          common.merge({
            :type => 'identify'
          })
        end

        # In addition to the common fields, alias accepts:
        #
        # - "previous_id"
        def parse_for_alias(fields, validate: true)
          common = parse_common_fields(fields, :validate => validate)

          previous_id = fields[:previous_id]
          check_presence!(previous_id, 'previous_id') if validate
          check_string(previous_id, 'previous_id') if validate

          common.merge({
            :type => 'alias',
            :previousId => previous_id
          })
        end

        # In addition to the common fields, group accepts:
        #
        # - "group_id"
        # - "traits"
        def parse_for_group(fields, validate: true)
          common = parse_common_fields(fields, :validate => validate)

          group_id = fields[:group_id]
          check_presence!(group_id, 'group_id') if validate
          check_string(group_id, 'group_id') if validate

          group_data = {
            :type => 'group',
            :groupId => group_id
          }

          # Add traits if present
          group_data[:traits] = fields[:traits] if fields[:traits]

          common.merge(group_data)
        end

        # In addition to the common fields, page accepts:
        #
        # - "name"
        # - "properties"
        def parse_for_page(fields, validate: true)
          common = parse_common_fields(fields, :validate => validate)

          name = fields[:name] || ''
          properties = common[:properties] || {}
          properties = properties.merge({ :name => name }) if properties.is_a?(Hash)

          common.merge({
            :type => 'page',
            :name => name,
            :event => name,
            :properties => properties
          })
        end

        # In addition to the common fields, screen accepts:
        #
        # - "name"
        # - "properties"
        def parse_for_screen(fields, validate: true)
          common = parse_common_fields(fields, :validate => validate)

          name = fields[:name]
          properties = common[:properties] || {}
          properties = properties.merge({ :name => name }) if properties.is_a?(Hash)

          category = fields[:category]

          check_presence!(name, 'name') if validate

          parsed = common.merge({
            :type => 'screen',
            :name => name,
            :event => name,
            :properties => properties
          })

          parsed[:category] = category if category

          parsed
        end

        # Validate caller fields that enrichment can discard. The original
        # follows normal queue or direct serialization after these checks.
        def validate_original!(fields, original)
          validate_fields!(fields)
          check_timestamp!(fields[:timestamp]) if fields[:timestamp]
          validate_type!(original) unless original[:type] == 'identify'
        end

        # A hook may supply missing required fields or change the event type.
        def validate_event!(event)
          event = wire_fields(event, :channel)
          check_user_id!(:user_id => event[:userId], :anonymous_id => event[:anonymousId])
          %i[userId anonymousId].each { |key| check_string(event[key], key) unless event[key].nil? }
          %i[context properties traits].each { |key| check_is_hash!(event[key], key) unless event[key].nil? }
          event[:context] = wire_fields(event[:context], :library) if event[:context]
          validate_type!(event)
          validate_timestamps!(event)
          yield event
          JSON.generate(event)
          event
        end

        private

        # Rails can resolve both spellings to one entry. Compare stored keys
        # in a plain Hash and keep conflicting SDK fields for restoration.
        def wire_fields(input, reserved)
          raise ArgumentError, 'Expected a Hash' unless input.is_a?(Hash)

          input.each_with_object({}) do |(key, value), fields|
            key = key.to_sym if key.is_a?(String)
            if fields.has_key?(key)
              raise ArgumentError, "Duplicate event field: #{key}" unless key == reserved

              value = nil if fields[key] != value
            end
            fields[key] = value
          end
        end

        def validate_timestamps!(event)
          %i[timestamp sentAt].each do |key|
            next unless event.has_key?(key)

            value = event[key]
            if value.is_a?(Time)
              event[key] = datetime_in_iso8601(value)
            else
              check_string(value, key)
              Time.iso8601(value)
            end
          end
        end

        def validate_type!(event)
          case event[:type]
          when 'track' then check_presence!(event[:event], 'event')
          when 'screen' then check_presence!(event[:name], 'name')
          when 'alias', 'group'
            key = event[:type] == 'alias' ? :previousId : :groupId
            check_presence!(event[key], key)
            check_string(event[key], key)
          when 'identify'
            validate_identify!(event)
          when 'page' then nil
          else raise ArgumentError, 'Unknown event type'
          end
        end

        def validate_identify!(event)
          traits = event.dig(:context, :traits)
          check_is_hash!(traits, 'traits') unless traits.nil?
        end

        def validate_fields!(fields)
          check_user_id!(fields)
          %i[user_id anonymous_id].each { |key| check_string(fields[key], key.to_s) unless fields[key].nil? }
          %i[properties traits].each { |key| check_is_hash!(fields[key], key.to_s) if fields[key] }
        end

        def parse_common_fields(fields, validate:)
          validate_fields!(fields) if validate
          current_time = Time.now.utc
          timestamp = fields[:timestamp] || current_time
          check_timestamp!(timestamp) if validate

          context = fields[:context] || {}
          delete_library_from_context! context
          add_context! context

          parsed = {
            :context => context,
            :integrations => fields[:integrations] || { :All => true },
            :timestamp => datetime_in_iso8601(timestamp),
            :sentAt => datetime_in_iso8601(current_time),
            :messageId => fields[:message_id] || uid,
            :channel => 'server'
          }

          add_optional_fields(parsed, fields)
        end

        def add_optional_fields(parsed, fields)
          parsed[:userId] = fields[:user_id] if fields[:user_id]
          parsed[:anonymousId] = fields[:anonymous_id] if fields[:anonymous_id]
          parsed[:properties] = fields[:properties] if fields[:properties]
          %i[properties traits].each do |key|
            isoify_dates!(fields[key]) if fields[key].is_a?(Hash)
          end
          parsed
        end

        def check_user_id!(fields)
          return unless blank?(fields[:user_id])
          return unless blank?(fields[:anonymous_id])

          raise ArgumentError, 'Must supply either user_id or anonymous_id'
        end

        def check_timestamp!(timestamp)
          raise ArgumentError, 'Timestamp must be a Time' unless timestamp.is_a? Time
        end

        def delete_library_from_context!(context)
          context.delete(:library)
          context.delete('library')
        end

        def add_context!(context)
          context[:library] = { :name => 'rudderanalytics-ruby', :version => Rudder::Analytics::VERSION.to_s }
        end

        # private: Ensures that a string is non-empty
        #
        # obj    - String|Number that must be non-blank
        # name   - Name of the validated value
        def check_presence!(obj, name)
          raise ArgumentError, "#{name} must be given" if blank?(obj)
        end

        def blank?(obj)
          obj.nil? || (obj.is_a?(String) && obj.empty?)
        end

        def check_is_hash!(obj, name)
          raise ArgumentError, "#{name} must be a Hash" unless obj.is_a? Hash
        end
      end
    end
  end
end
