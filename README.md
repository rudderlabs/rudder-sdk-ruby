<p align="center">
  <a href="https://rudderstack.com/">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://cdn.rudderlabs.com/brand/logo_watermark_dark.png">
      <img alt="RudderStack" width="512" src="https://cdn.rudderlabs.com/brand/logo_watermark_light.png">
    </picture>
  </a>
</p>

<p align="center"><b>The Customer Data Platform for Developers</b></p>

<p align="center">
  <b>
    <a href="https://rudderstack.com">Website</a>
    ·
    <a href="https://www.rudderstack.com/docs/sources/event-streams/sdks/rudderstack-ruby-sdk/">Documentation</a>
    ·
    <a href="https://rudderstack.com/join-rudderstack-slack-community">Community Slack</a>
  </b>
</p>

<p align="center"><a href="https://rubygems.org/gems/rudder-sdk-ruby"><img src="https://img.shields.io/gem/v/rudder-sdk-ruby?style=flat"/></a></p>

<p align="center"><a href="https://deepwiki.com/rudderlabs/rudder-sdk-ruby"><img src="https://deepwiki.com/badge.svg" alt="Ask DeepWiki"/></a></p>

----

# RudderStack Ruby SDK

The RudderStack Ruby SDK lets you send customer event data from your Ruby applications to your specified destinations.

The installed SDK requires Ruby 3.2 or later. To build the gem or run the development suite, use the Ruby version in `.ruby-version` (3.4.7). Oj is a development dependency.


## Choose a v4 client

Use `Rudder::Analytics` for background batching. The event methods return true when the event is queued or dropped by the hook.
Use `Rudder::SyncAnalytics` to wait for delivery. It returns a response for each event or manual batch.

See the [migration guide](MIGRATION.md) for queued 3.x and Ruby Sync 2.x, including retry defaults, callback timing and event hooks.

## SDK setup requirements

- Set up a [RudderStack open source](https://app.rudderstack.com/signup?type=opensource) account.
- Set up a Ruby source in the dashboard.
- Copy the write key and the data plane URL. For more information, refer to the [Ruby SDK documentation](https://www.rudderstack.com/docs/sources/event-streams/sdks/rudderstack-ruby-sdk/#sdk-setup-requirements).

## Installation

To install the RudderStack Ruby SDK, add this line to your application's Gem file:

```ruby
gem 'rudder-sdk-ruby'
```

You can also install the SDK into your environment gems by running the following command:

```ruby
gem install 'rudder-sdk-ruby'
```

## Using the SDK

To use the Ruby SDK, create a client instance as shown:

```ruby
require 'rudder-sdk-ruby'

analytics = Rudder::Analytics.new(
  :write_key => 'WRITE_KEY',
  :data_plane_url => 'DATA_PLANE_URL',
  :gzip => true
)
```

| Make sure to replace `WRITE_KEY` and `DATA_PLANE_URL` in the above snippet with the actual values from your RudderStack dashboard. |
| :--- |

You can then use this client to send the events. A sample `track` call sent using the client is shown below:

```ruby
analytics.track(
  :user_id => '1hKOmRA4GRlm',
  :event => 'Item Sold',
  :properties => { :revenue => 9.95, :shipping => 'Free' }
)
```

### Wait for a result

```ruby
direct = Rudder::SyncAnalytics.new(write_key: 'WRITE_KEY', data_plane_url: 'DATA_PLANE_URL')
result = direct.track(user_id: '42', event: 'Trial Started')
warn result.kind.to_s unless result.success? || result.kind == :dropped
```

See the [manual batch example](example/sync.rb). Omit queue options and callbacks on this client.

## Gzipping requests

The Gzip feature is enabled by default in the Ruby SDK. However, you can disable this feature by setting the `gzip` parameter to `false` while initializing the SDK:

```ruby
analytics = Rudder::Analytics.new(
  :write_key => 'WRITE_KEY', # required
  :data_plane_url => 'DATA_PLANE_URL',
  :gzip => false, # Set to true to enable Gzip compression
  :on_error => proc { |status, error|
    # defaults to an empty proc
  }
)
```

| Note: Gzip requires `rudder-server` version 1.4 or later. Otherwise, your events might fail. |
| :-----|

## Queued error handling

You can pass `:on_error` and `:on_error_with_messages` callbacks when initializing the SDK. Both callbacks report terminal failures, exhaustion, serialization errors and oversized events.
A flush waits up to 45 seconds. It can report a retained failure while the worker retries.
Check `error.response.final?` before treating an event as lost. Both callbacks default to an empty `proc`:

```ruby
analytics = Rudder::Analytics.new(
  :write_key => 'WRITE_KEY',
  :data_plane_url => 'DATA_PLANE_URL',
  :on_error => proc { |status, error|
    puts "Request failed with status #{status}: #{error}"
  },
  :on_error_with_messages => proc { |status, error, messages|
    puts "Failed to send #{messages.length} message(s) (status #{status}): #{error}"
  }
)
```

Callback parameters:

- `status`: Integer HTTP status code returned by the data plane, or `-1` for transport exceptions, JSON serialization errors, and oversized events.
- `error`: Response body for HTTP errors, or the error message for a transport, serialization, or size failure.
- `messages` (`on_error_with_messages` only): Message hashes from the failed batch, an array containing the rejected oversized event, or `[]` for a JSON serialization error before batching.

The SDK does not retry an oversized event. Reduce its size before sending it again.

### Waiting for a failure report during shutdown

A flush can return at its deadline before a queued error callback runs.
Ruby can stop that callback when the process exits. If a script needs to wait for an expected report,
signal an application-owned queue from the callback. Give the wait its own finite budget.
This optional wait is separate from the SDK's 45-second flush limit.

```ruby
reports = Queue.new
client = Rudder::Analytics.new(
  write_key: ENV.fetch('RUDDER_WRITE_KEY'),
  data_plane_url: ENV.fetch('RUDDER_DATA_PLANE_URL'),
  on_error: proc { |_status, error| reports << error.response }
)
client.track(user_id: '42', event: 'Trial Started')
client.flush
report = reports.pop(timeout: 1)
warn report.kind.to_s if report
```

A missing report can mean success or a pending delivery. Use the direct client when the script must know the delivery result.

## Sending events

Refer to the [RudderStack Ruby SDK documentation](https://www.rudderstack.com/docs/sources/event-streams/sdks/rudderstack-ruby-sdk/) for more information on the supported event types.

## Test queue

Enable the `stub` option while initializing the SDK to stub all the requests, making it easier for you to test with this library.

## License

The RudderStack Ruby SDK is released under the [MIT license](https://github.com/rudderlabs/rudder-sdk-ruby/blob/readme-update/LICENSE).

## Published-package E2E acceptance

Release completion also requires the exact public package to pass full E2E delivery and cleanup checks. See [release acceptance and validation-only retries](.github/RELEASE_E2E.md). Hosted acceptance remains pending the next normal release.
