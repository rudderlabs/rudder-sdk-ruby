# frozen_string_literal: true

require 'securerandom'

module Rudder
  class Analytics
    module Utils
      extend self

      # public: Return a new hash with keys converted from strings to symbols
      #
      def symbolize_keys(hash)
        hash.each_with_object({}) { |(key, value), result| result[key.to_sym] = value }
      end

      # public: Convert hash keys from strings to symbols in place
      #
      def symbolize_keys!(hash)
        hash.replace symbolize_keys hash
      end

      # public: Return a new hash with keys as strings
      #
      def stringify_keys(hash)
        hash.each_with_object({}) do |(k, v), memo|
          memo[k.to_s] = v
        end
      end

      # public: Returns a new hash with all the date values in the into iso8601
      #         strings
      #
      def isoify_dates(hash)
        hash.each_with_object({}) do |(k, v), memo|
          memo[k] = datetime_in_iso8601(v)
        end
      end

      # public: Converts all the date values in the into iso8601 strings in place
      #
      def isoify_dates!(hash)
        hash.replace isoify_dates hash
      end

      # public: Returns a uid string
      #
      def uid
        arr = SecureRandom.random_bytes(16).unpack('NnnnnN')
        arr[2] = (arr[2] & 0x0fff) | 0x4000
        arr[3] = (arr[3] & 0x3fff) | 0x8000
        '%08x-%04x-%04x-%04x-%04x%08x' % arr # rubocop:disable Style/FormatStringToken
      end

      def datetime_in_iso8601(datetime)
        case datetime
        when Time
          time_in_iso8601 datetime
        when DateTime
          time_in_iso8601 datetime.to_time
        when Date
          date_in_iso8601 datetime
        else
          datetime
        end
      end

      def time_in_iso8601(time)
        "#{time.strftime('%Y-%m-%dT%H:%M:%S.%3N')}#{formatted_offset(time, true, 'Z')}"
      end

      def date_in_iso8601(date)
        date.strftime('%F')
      end

      def formatted_offset(time, colon = true, alternate_utc_string = nil)
        time.utc? && alternate_utc_string || seconds_to_utc_offset(time.utc_offset, colon)
      end

      def seconds_to_utc_offset(seconds, colon = true)
        (colon ? UTC_OFFSET_WITH_COLON : UTC_OFFSET_WITHOUT_COLON) % [(seconds < 0 ? '-' : '+'), (seconds.abs / 3600), ((seconds.abs % 3600) / 60)]
      end

      def copy_event(value, copies = {}.compare_by_identity)
        return copies[value] if copies.has_key?(value)
        return value.dup if value.is_a?(String) || value.is_a?(Time)
        return value unless value.is_a?(Hash) || value.is_a?(Array)

        # Register the container before copying its children so a hook can
        # repair cycles. JSON encoding handles any remaining cycles.
        copy = copies[value] = value.dup
        if copy.is_a?(Hash)
          copy.transform_values! { |item| copy_event(item, copies) }
        else
          copy.map! { |item| copy_event(item, copies) }
        end
      end

      def check_string(obj, name)
        raise ArgumentError, "#{name} must be a String" unless obj.is_a? String
      end

      UTC_OFFSET_WITH_COLON = '%s%02d:%02d'
      UTC_OFFSET_WITHOUT_COLON = UTC_OFFSET_WITH_COLON.sub(':', '')
    end
  end
end
