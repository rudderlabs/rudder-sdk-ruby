# frozen_string_literal: true

require 'forwardable'
require 'rudder/analytics/version'
require 'rudder/analytics/defaults'
require 'rudder/analytics/utils'
require 'rudder/analytics/field_parser'
require 'rudder/analytics/client'
require 'rudder/analytics/worker'
require 'rudder/analytics/transport'
require 'rudder/analytics/response'
require 'rudder/analytics/logging'

module Rudder
  class Analytics
    extend Forwardable

    # Only the supported queued API is visible on the public client.
    def_delegators :@client, :track, :identify, :alias, :group, :page, :screen,
                   :flush, :queued_messages, :test_queue

    # @param options includes options that are passed down to
    #   {Rudder::Analytics::Client#initialize}
    # @option options [Boolean] :stub (false) If true, requests don't hit the
    #   server and are stubbed to be successful.
    def initialize(options = {})
      @client = Rudder::Analytics::Client.new options
    end

    include Logging
  end
end
