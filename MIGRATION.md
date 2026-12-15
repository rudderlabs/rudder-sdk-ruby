# Move to the Ruby SDK v4

Use Ruby 3.2 or later. After v4 is published, set `gem 'rudder-sdk-ruby', '~> 4.0'` in the Gemfile and run `bundle install`.
Both clients require a write key and a nonblank data plane URL. Keep the queue for background delivery.
Choose the direct client when the application needs a delivery result before continuing.

## From the queued Ruby SDK 3.x

Keep `require 'rudder-sdk-ruby'` and `Rudder::Analytics.new`. The six event methods still return a Boolean.
The client exposes `track`, `identify`, `page`, `screen`, `group`, `alias`, `queued_messages`, `test_queue` and `flush`.
Replace any calls to internal methods. v4 removes the `method_missing` fallback.

`flush` waits up to 45 seconds for the whole queue and returns `nil`. The worker keeps eligible batches and their original retry budgets.
Allow the process to run while delivery continues. Exiting loses in-memory events. Neither client exits the process or needs a separate shutdown call.

The existing error callbacks keep their arguments. The error is a String with an `error.response` accessor.
A timed-out flush reports the latest new failure of each retained batch once. Check `error.response.final?` before handling a batch as permanently failed.
Callbacks can run on worker or notification threads and can finish after the flush. Make shared callback state thread-safe.

## From Ruby Sync 2.x

1. Remove `gem 'rudder_analytics_sync'` and install `rudder-sdk-ruby` as described above.
2. Replace `require 'rudder_analytics_sync'` with `require 'rudder-sdk-ruby'`.
3. Replace `RudderAnalyticsSync::Client` with `Rudder::SyncAnalytics`.
4. Remove `on_error`, `http_options` and `logger`. Inspect the returned response on each call.
5. Remove `retry_enabled`, `respect_retry_after` and `max_retries`. Use `retries: 1` to send once. To preserve an explicit retry count, add one for the initial attempt.
6. Convert delay options from seconds to milliseconds. Use string identifiers and Ruby snake_case option keys.
7. Convert ISO 8601 timestamp strings to Ruby `Time` objects. For example, use `Time.iso8601(value)` after loading `time`.

```ruby
require 'rudder-sdk-ruby'
require 'time'

client = Rudder::SyncAnalytics.new(
  write_key: ENV.fetch('RUDDER_WRITE_KEY'),
  data_plane_url: ENV.fetch('RUDDER_DATA_PLANE_URL')
)
timestamp = Time.iso8601('2026-01-02T03:04:05Z')
result = client.track(user_id: '42', event: 'Trial Started', timestamp: timestamp)
unless result.success? || result.kind == :dropped
  warn "Delivery ended with #{result.kind} after #{result.attempts} attempts"
end
```

Event methods and [manual batches](example/sync.rb) return `Rudder::Analytics::Response` in place of `Net::HTTPResponse`.
A response exposes `status`, `status_text`, `reason`, `retry_reason`, `retry_after_ms`, `next_delay_ms` and `elapsed_ms`.
`:terminal` and `:retry_exhausted` end delivery. `:rate_limited` and `:retryable_later` mean the next wait exceeds the blocking limit.
If the server returns HTTP 413, delivery stops with `kind: :payload_too_large` and `retry_reason: "payload-too-large"`.
Check `reason` for the server message. Local size validation still raises `ArgumentError` on direct calls.
No worker retries a direct call after it returns. A direct `flush` does nothing.

Set batch context and integrations before adding events. Batch context wins on duplicate keys. Batch integrations replace event integrations.
The SDK measures JSON bytes. A direct event above 32,768 bytes, a batch above 512,000 bytes or an empty block raises `ArgumentError`.
Use `batch { |events| ... }` in place of serializing and committing batch objects.

## Retry settings

Both clients retry HTTP 408, 429, unknown 4xx responses, 5xx responses and transient connection failures.
HTTP 400, 401, 403, 404, 413, 415 and 422 end delivery. A complete HTTP status and headers take precedence over a later body read error.
A valid `Retry-After` delay in seconds sets a minimum, even with a custom `backoff_policy`. Remove `respect_retry_after`.
The queued client pauses subsequent batches on a 429. If the remaining cooldown exceeds or equals the configured elapsed budget,
the worker reports a final `:rate_limited` result for the unsent batch with zero attempts. The source remains paused until the server delay expires. Retries reuse the original encoded payload and event IDs.

| Option | v4 default | Migration |
| --- | --- | --- |
| `retries` | 10 total attempts | Queued default unchanged. Direct retries now run by default. Range 1–11. |
| `retry_base_delay` | 100 ms | Queued default unchanged. Range 10–30,000 ms. |
| `max_retry_delay` | 30,000 ms | Queued default unchanged. Range from base delay to 300,000 ms. `maximum_backoff_duration` remains an alias. |
| `retry_jitter_ratio` | 0.2 | Queued default unchanged. Range 0–1. Positive jitter follows doubling, the cap and the server floor. |
| `max_elapsed_retry_time` | 300,000 ms queued, 30,000 ms direct | New per-batch deadline. Range 100–300,000 ms. |
| `max_blocking_retry_delay` | 5,000 ms | New direct-only limit for a single wait. Range 100–300,000 ms. |

Each delivery starts with its own copy of the configured `backoff_policy` using `clone(freeze: false)`.
The copy retains methods defined on the policy object and can update its own retry state.
If a custom policy stores mutable state in nested objects, implement `initialize_copy` to reset or copy that state.
The SDK clamps numeric settings to these ranges. A long server delay can exceed the local backoff cap.
When no retry fits the remaining elapsed budget, delivery ends without shortening the delay.

## Filter or edit an event

Pass `before_enqueue: ->(event) { event }` to either client. The hook runs once per event before delivery, including events in manual batches.
Return a valid event hash or `nil` to drop the event. An implicit Ruby `nil` also drops it.
The SDK restores the server channel, library metadata and a missing message ID.
On a hook error, the default `:send` policy validates the original. Set `before_enqueue_on_error: :drop` to discard it.
An intentional drop returns `true` on the queued client. A direct call with no surviving events returns a response with `result.kind == :dropped`, status 0 and zero attempts.
No request was sent. Check the kind separately because `success?` is false.
