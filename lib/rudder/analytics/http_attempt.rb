# frozen_string_literal: true

require 'net/http'
require 'timeout'

module Rudder
  class Analytics
    class HttpAttempt
      LIMIT = 65_536
      class PrefixComplete < StandardError; end

      def initialize(http)
        @http = http
      end

      # Net::HTTP normally buffers the entire body. Stop at the diagnostic
      # prefix and discard the connection if there are unread response bytes.
      def run(request, payload, seconds)
        @body = String.new(:encoding => Encoding::BINARY)
        Timeout.timeout(seconds) do
          @http.start unless @http.started?
          response = @http.request(request, payload) do |incoming|
            capture(incoming)
            yield @status, @text, @headers if block_given?
            incoming.read_body { |chunk| append(chunk) }
          end
          # Some Net::HTTP-compatible adapters return a buffered response.
          unless @status
            capture(response)
            append(response.body.to_s)
          end
        end
        outcome
      rescue StandardError => e
        reset
        return outcome if @status

        [-1, e.to_s, nil, {}, e]
      end

      private

      def append(chunk)
        @body << chunk.byteslice(0, LIMIT - @body.bytesize).b
        raise PrefixComplete if @body.bytesize >= LIMIT
      end

      def capture(response)
        @status = response.code.to_i
        @text = response.message
        @headers = response.each_header.to_h
      end

      def outcome
        [@status, @body.force_encoding(Encoding::UTF_8).scrub, @text, @headers, nil]
      end

      def reset
        @http.finish if @http.started?
      rescue IOError, SystemCallError
        nil
      end
    end
  end
end
