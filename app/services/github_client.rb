require "net/http"
require "json"

class GithubClient
  EVENTS_URL = "https://api.github.com/events".freeze
  DEFAULT_POLL_INTERVAL = 60
  HTTP_OPEN_TIMEOUT = 10
  HTTP_READ_TIMEOUT = 30

  # Configuration flags
  class_attribute :persist_state, default: true

  attr_reader :state

  def initialize
    @state = load_or_initialize_state
  end

  # Delegate state accessors
  def rate_limit_remaining = state.rate_limit_remaining
  def rate_limit_reset = state.rate_limit_reset
  def poll_interval = state.poll_interval || DEFAULT_POLL_INTERVAL
  def last_etag = state.last_etag

  # Fetch public events from GitHub API
  # Returns { events: [...], not_modified: false } or { events: [], not_modified: true }
  def fetch_events
    uri = URI(EVENTS_URL)
    request = build_request(uri)

    response = Net::HTTP.start(
      uri.hostname,
      uri.port,
      use_ssl: true,
      open_timeout: HTTP_OPEN_TIMEOUT,
      read_timeout: HTTP_READ_TIMEOUT
    ) do |http|
      http.request(request)
    end

    parse_rate_limit_headers(response)

    case response.code.to_i
    when 200
      update_state(last_etag: response["etag"])
      { events: JSON.parse(response.body), not_modified: false }
    when 304
      Rails.logger.info "[GitHub] Not modified (ETag match), no new events"
      { events: [], not_modified: true }
    when 403
      handle_rate_limit_exceeded(response)
      { events: [], not_modified: false, rate_limited: true }
    else
      Rails.logger.error "[GitHub] Unexpected response: #{response.code} - #{response.body}"
      { events: [], not_modified: false, error: response.code }
    end
  rescue Net::OpenTimeout, Net::ReadTimeout => e
    Rails.logger.error "[GitHub] Request timeout: #{e.class} - #{e.message}"
    { events: [], not_modified: false, error: "timeout" }
  rescue StandardError => e
    Rails.logger.error "[GitHub] Request failed: #{e.class} - #{e.message}"
    { events: [], not_modified: false, error: e.message }
  end

  def rate_limited?
    return false if rate_limit_remaining.nil?

    rate_limit_remaining <= 0
  end

  def seconds_until_reset
    return 0 if rate_limit_reset.nil?

    [ rate_limit_reset - Time.now.to_i, 0 ].max
  end

  private

  def load_or_initialize_state
    if self.class.persist_state && defined?(GithubApiState)
      GithubApiState.events_state
    else
      OpenStruct.new(
        last_etag: nil,
        rate_limit_remaining: nil,
        rate_limit_reset: nil,
        poll_interval: DEFAULT_POLL_INTERVAL
      )
    end
  end

  def update_state(attributes)
    if state.respond_to?(:update)
      state.update(attributes)
    else
      attributes.each { |k, v| state.send("#{k}=", v) }
    end
  end

  def build_request(uri)
    request = Net::HTTP::Get.new(uri)
    request["Accept"] = "application/vnd.github+json"
    request["User-Agent"] = "GithubAnalyzer/1.0"
    request["X-GitHub-Api-Version"] = "2022-11-28"
    request["If-None-Match"] = last_etag if last_etag
    request
  end

  def parse_rate_limit_headers(response)
    update_state(
      rate_limit_remaining: response["x-ratelimit-remaining"]&.to_i,
      rate_limit_reset: response["x-ratelimit-reset"]&.to_i,
      poll_interval: response["x-poll-interval"]&.to_i || DEFAULT_POLL_INTERVAL
    )

    Rails.logger.info "[GitHub] Rate limit: #{rate_limit_remaining} remaining, resets at #{Time.at(rate_limit_reset || 0)}, poll interval: #{poll_interval}s"
  end

  def handle_rate_limit_exceeded(response)
    reset_time = Time.at(rate_limit_reset || 0)
    Rails.logger.warn "[GitHub] Rate limit exceeded! Resets at #{reset_time} (#{seconds_until_reset}s from now)"
  end
end
