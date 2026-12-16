# frozen_string_literal: true

require 'rudder-sdk-ruby'

client = Rudder::SyncAnalytics.new(
  :write_key => ENV.fetch('RUDDER_WRITE_KEY'),
  :data_plane_url => ENV.fetch('RUDDER_DATA_PLANE_URL')
)
result = client.batch do |events|
  events.context = { :locale => 'en-US' }
  events.identify(:user_id => '42', :traits => { :plan => 'trial' })
  events.track(:user_id => '42', :event => 'Trial Started')
end
warn "Delivery ended with #{result.kind} (#{result.status})" unless result.success?
