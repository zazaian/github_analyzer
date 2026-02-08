require "test_helper"
require "webmock/minitest"

class GithubClientTest < ActiveSupport::TestCase
  def setup
    @client = GithubClient.new
  end

  test "fetch_events returns events on success" do
    events = [ { "id" => "123", "type" => "PushEvent" } ]

    stub_request(:get, "https://api.github.com/events")
      .to_return(
        status: 200,
        body: events.to_json,
        headers: {
          "Content-Type" => "application/json",
          "X-RateLimit-Remaining" => "59",
          "X-RateLimit-Reset" => (Time.now.to_i + 3600).to_s,
          "X-Poll-Interval" => "60",
          "ETag" => "abc123"
        }
      )

    result = @client.fetch_events

    assert_equal events, result[:events]
    assert_equal false, result[:not_modified]
  end

  test "fetch_events parses rate limit headers" do
    stub_request(:get, "https://api.github.com/events")
      .to_return(
        status: 200,
        body: "[]",
        headers: {
          "X-RateLimit-Remaining" => "42",
          "X-RateLimit-Reset" => "1700000000",
          "X-Poll-Interval" => "120"
        }
      )

    @client.fetch_events

    assert_equal 42, @client.rate_limit_remaining
    assert_equal 1700000000, @client.rate_limit_reset
    assert_equal 120, @client.poll_interval
  end

  test "fetch_events stores etag for subsequent requests" do
    stub_request(:get, "https://api.github.com/events")
      .to_return(
        status: 200,
        body: "[]",
        headers: { "ETag" => "\"etag-value\"" }
      )

    @client.fetch_events

    assert_equal "\"etag-value\"", @client.last_etag
  end

  test "fetch_events sends etag on subsequent request" do
    # First request - get the etag
    stub_request(:get, "https://api.github.com/events")
      .to_return(status: 200, body: "[]", headers: { "ETag" => "\"my-etag\"" })

    @client.fetch_events

    # Second request - should send If-None-Match
    stub_request(:get, "https://api.github.com/events")
      .with(headers: { "If-None-Match" => "\"my-etag\"" })
      .to_return(status: 304, body: "")

    result = @client.fetch_events

    assert result[:not_modified]
  end

  test "fetch_events handles 304 not modified" do
    stub_request(:get, "https://api.github.com/events")
      .to_return(status: 304, body: "")

    result = @client.fetch_events

    assert_equal [], result[:events]
    assert result[:not_modified]
  end

  test "fetch_events handles 403 rate limit" do
    stub_request(:get, "https://api.github.com/events")
      .to_return(
        status: 403,
        body: '{"message": "API rate limit exceeded"}',
        headers: {
          "X-RateLimit-Remaining" => "0",
          "X-RateLimit-Reset" => (Time.now.to_i + 3600).to_s
        }
      )

    result = @client.fetch_events

    assert_equal [], result[:events]
    assert result[:rate_limited]
  end

  test "rate_limited? returns true when remaining is zero" do
    stub_request(:get, "https://api.github.com/events")
      .to_return(
        status: 200,
        body: "[]",
        headers: { "X-RateLimit-Remaining" => "0" }
      )

    @client.fetch_events

    assert @client.rate_limited?
  end

  test "rate_limited? returns false when remaining is positive" do
    stub_request(:get, "https://api.github.com/events")
      .to_return(
        status: 200,
        body: "[]",
        headers: { "X-RateLimit-Remaining" => "10" }
      )

    @client.fetch_events

    assert_not @client.rate_limited?
  end

  test "seconds_until_reset calculates time correctly" do
    future_time = Time.now.to_i + 300

    stub_request(:get, "https://api.github.com/events")
      .to_return(
        status: 200,
        body: "[]",
        headers: { "X-RateLimit-Reset" => future_time.to_s }
      )

    @client.fetch_events

    # Should be approximately 300 seconds (allow for test execution time)
    assert_in_delta 300, @client.seconds_until_reset, 5
  end

  test "fetch_events handles network errors gracefully" do
    stub_request(:get, "https://api.github.com/events")
      .to_raise(Errno::ECONNREFUSED)

    result = @client.fetch_events

    assert_equal [], result[:events]
    assert result[:error].present?
  end

  test "fetch_events handles JSON parse errors" do
    stub_request(:get, "https://api.github.com/events")
      .to_return(status: 200, body: "invalid json{")

    result = @client.fetch_events

    assert_equal [], result[:events]
    assert result[:error].present?
  end
end
