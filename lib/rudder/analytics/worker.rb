# frozen_string_literal: true

require 'rudder/analytics/defaults'
require 'rudder/analytics/message_batch'
require 'rudder/analytics/transport'
require 'rudder/analytics/utils'

module Rudder
  class Analytics
    class Worker
      include Rudder::Analytics::Utils
      include Rudder::Analytics::Defaults
      include Rudder::Analytics::Logging

      def initialize(queue, config)
        @queue = queue
        @write_key = config.write_key
        @on_error = config.on_error
        @on_error_with_messages = config.on_error_with_messages
        @batch = MessageBatch.new(config.batch_size)
        @lock = Mutex.new
        @transport = Transport.new(config)
      end

      def run
        until Thread.current[:should_exit] || @queue.empty?
          @lock.synchronize { @busy = true }
          consume_message_from_queue! until @batch.full? || @queue.empty?
          deliver unless @batch.empty?
          @batch.clear
          @lock.synchronize { @busy = false }
        end
      ensure
        @lock.synchronize { @busy = false }
        @transport.shutdown
      end

      def is_requesting?
        @lock.synchronize { !!@busy }
      end

      # Only one batch can be in flight. Its attempt budget bounds the number
      # of pending notifications. Never run callbacks under the worker lock.
      def report_pending
        @lock.synchronize do
          return unless @pending

          failure, started_at = @pending
          @pending = nil
          @reported_attempt = failure.attempts
          response = failure.at_handoff(started_at)
          @reporter = report_after(@reporter, response, @batch.messages.dup)
        end
      end

      private

      def report_after(previous, response, messages)
        Thread.new do
          previous&.join
          notify(response, copy_event(messages))
        end
      end

      def deliver
        response = @transport.send(@write_key, @batch) do |delivery, result|
          @lock.synchronize do
            # A completed body can enrich a pending report, but cannot
            # requeue an attempt already reported from its headers.
            @pending = [result, delivery.started_at] unless result.attempts == @reported_attempt
            @pending = nil if result.final?
          end
        end
        @lock.synchronize do
          @pending = nil
          @reported_attempt = nil
        end
        @reporter&.join
        @reporter = nil
        notify(response, @batch.messages.dup) unless response.success?
      end

      def notify(response, messages)
        error = DeliveryError.new(response)
        invoke(@on_error, response.status, error)
        invoke(@on_error_with_messages, response.status, error, messages)
      end

      def invoke(callback, *)
        callback.call(*)
      rescue StandardError => e
        logger.error("Delivery callback failed: #{e.class}")
      end

      def consume_message_from_queue!
        message = @queue.pop
        @batch << message
      rescue MessageBatch::MessageTooLargeError => e
        logger.error(e.message)
        notify(Response.new(-1, e.message), [message])
      rescue MessageBatch::JSONGenerationError => e
        notify(Response.new(-1, e.to_s), [])
      end
    end
  end
end
