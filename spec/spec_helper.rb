# frozen_string_literal: true

legacy_ruby_specs = ENV['LEGACY_RUBY_SPECS'] == '1'

unless legacy_ruby_specs
  # https://github.com/codecov/codecov-ruby#usage
  require 'simplecov'
  require 'simplecov_json_formatter'
  # HTML for people, coverage/coverage.json for the SonarCloud scan (test.yml).
  SimpleCov.formatters = SimpleCov::Formatter::MultiFormatter.new(
    [SimpleCov::Formatter::HTMLFormatter, SimpleCov::Formatter::JSONFormatter]
  )
  SimpleCov.start do
    # Count every SDK file, including files the specs never load (for example lib/rudder-sdk-ruby.rb).
    track_files 'lib/**/*.rb'
  end

  # The legacy Codecov Ruby uploader is opt-in so normal test runs do not fail
  # while attempting to upload coverage from every RSpec process.
  unless ENV['CODECOV_TOKEN'].to_s.empty?
    require 'codecov'
    SimpleCov.formatter = SimpleCov::Formatter::Codecov
  end
end

require 'rudder/analytics'
unless legacy_ruby_specs
  require 'active_support'
  require 'active_support/time'

  # Setting timezone for ActiveSupport::TimeWithZone to UTC
  Time.zone = 'UTC'
end

# stop the tests and analyse trace at the error test
RSpec.configure do |c|
  c.fail_fast = true
end

module Rudder
  class Analytics
    WRITE_KEY = 'testsecret'
    URI = 'http://localhost:8080/v1'

    TRACK = {
      :event => 'Ruby Library test event',
      :properties => {
        :type => 'Chocolate',
        :is_a_lie => true,
        :layers => 20,
        :created => Time.new
      }
    }

    IDENTIFY = {
      :traits => {
        :likes_animals => true,
        :instrument => 'Guitar',
        :age => 25
      }
    }

    ALIAS = {
      :previous_id => '1234',
      :user_id => 'abcd'
    }

    GROUP = {}

    PAGE = {}

    SCREEN = {
      :name => 'main'
    }

    USER_ID = '1234'
    GROUP_ID = '1234'

    # Hashes sent to the client, snake_case
    module Queued
      TRACK = TRACK.merge :user_id => USER_ID
      IDENTIFY = IDENTIFY.merge :user_id => USER_ID
      GROUP = GROUP.merge :group_id => GROUP_ID, :user_id => USER_ID
      PAGE = PAGE.merge :user_id => USER_ID
      SCREEN = SCREEN.merge :user_id => USER_ID
    end

    # Hashes which are sent from the worker, camel_cased
    module Requested
      TRACK = TRACK.merge({
        :userId => USER_ID,
        :type => 'track'
      })

      IDENTIFY = IDENTIFY.merge({
        :userId => USER_ID,
        :type => 'identify'
      })

      GROUP = GROUP.merge({
        :groupId => GROUP_ID,
        :userId => USER_ID,
        :type => 'group'
      })

      PAGE = PAGE.merge :userId => USER_ID
      SCREEN = SCREEN.merge :userId => USER_ID
    end
  end
end

# A worker that doesn't consume jobs
class NoopWorker
  def run
    # Does nothing
  end
end

# A worker that consumes all jobs
class DummyWorker
  def initialize(queue)
    @queue = queue
  end

  def run
    @queue.pop until @queue.empty?
  end

  def is_requesting?
    false
  end
end

# A backoff policy that returns a fixed list of values
class FakeBackoffPolicy
  def initialize(interval_values)
    @interval_values = interval_values
  end

  def next_interval
    raise 'FakeBackoffPolicy has no values left' if @interval_values.empty?

    @interval_values.shift
  end
end

# usage:
# it "should return a result of 5" do
#   eventually(options: {timeout: 1}) { long_running_thing.result.should eq(5) }
# end

module AsyncHelper
  def eventually(options = {})
    timeout = options[:timeout] || 2
    interval = options[:interval] || 0.1
    time_limit = Time.now + timeout
    loop do
      begin
        yield
        return
      rescue RSpec::Expectations::ExpectationNotMetError => e
        raise e if Time.now >= time_limit

        sleep interval
      end
    end
  end
end

include AsyncHelper # rubocop:disable Style/MixinUsage
