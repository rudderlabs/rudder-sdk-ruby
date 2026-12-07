# frozen_string_literal: true

return if ENV['LEGACY_RUBY_SPECS'] == '1'

require 'simplecov'
require 'simplecov_json_formatter'
require 'active_support'
require 'active_support/time'

SimpleCov::Formatter.autoload(:Codecov, 'codecov')

SimpleCov.start do
  track_files 'lib/**/*.rb'
  # Enforced in CI only so focused local runs (`bundle exec rspec <path>`) do not fail the suite-wide floor.
  minimum_coverage 90 if ENV['CI'] == 'true'
  if ENV['CODECOV_TOKEN'].to_s.empty?
    # SonarCloud reads coverage/coverage.json. The HTML report is for local use.
    self.formatters = [SimpleCov::Formatter::HTMLFormatter, SimpleCov::Formatter::JSONFormatter]
  else
    formatter SimpleCov::Formatter::Codecov
  end
end

Time.zone = 'UTC'
