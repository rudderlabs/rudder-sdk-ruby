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
        @notifier_lock = Mutex.new
        @notifications = []
        @max_notifications = [config.max_queue_size.to_i, 1].max
        @pending_notifications = 0
        @notifier_thread = nil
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
        @lock.synchronize { !!@busy } || pending_notifications?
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
          enqueue_notification(response, @batch.messages)
        end
      end

      private

      def pending_notifications?
        @notifier_lock.synchronize { @pending_notifications > 0 }
      end

      # Run failure callbacks off the delivery thread in FIFO order so a
      # blocked callback never stalls subsequent batches.
      def enqueue_notification(response, messages)
        payload = [response, copy_event(messages)]
        dropped = false
        @notifier_lock.synchronize do
          if @notifications.length >= @max_notifications
            @notifications.shift
            @pending_notifications -= 1
            dropped = true
          end
          @pending_notifications += 1
          @notifications << payload
          start_notifier unless @notifier_thread && @notifier_thread.alive?
        end
        logger.error("Failure callback queue is full (#{@max_notifications}); dropped the oldest report") if dropped
      end

      def start_notifier
        @notifier_thread = Thread.new do
          loop do
            item = @notifier_lock.synchronize do
              if @notifications.empty?
                @notifier_thread = nil
                nil
              else
                @notifications.shift
              end
            end
            break unless item

            begin
              notify(*item)
            ensure
              @notifier_lock.synchronize { @pending_notifications -= 1 }
            end
          end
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
          enqueue_notification(response, @batch.messages) unless response.success?
        end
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
        enqueue_notification(Response.new(-1, e.message), [message])
      rescue MessageBatch::JSONGenerationError => e
        enqueue_notification(Response.new(-1, e.to_s), [])
      end
    end
  end
end
