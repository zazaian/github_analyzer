require "net/http"
require "json"

class GithubClient
  EVENTS_URL = "https://api.github.com/events".freeze
  DEFAULT_POLL_INTERVAL = 60

  attr_reader :rate_limit_remaining, :rate_limit_reset, :poll_interval, :last_etag

  def initialize
    @rate_limit_remaining = nil
    @rate_limit_reset = nil
    @poll_interval = DEFAULT_POLL_INTERVAL
    @last_etag = nil
  end

  # Fetch public events from GitHub API
  # Returns { events: [...], not_modified: false } or { events: [], not_modified: true }
  def fetch_events
    uri = URI(EVENTS_URL)
    request = build_request(uri)

    response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) do |http|
      http.request(request)
    end

    parse_rate_limit_headers(response)

    case response.code.to_i
    when 200
      @last_etag = response["etag"]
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

  def build_request(uri)
    request = Net::HTTP::Get.new(uri)
    request["Accept"] = "application/vnd.github+json"
    request["User-Agent"] = "GithubAnalyzer/1.0"
    request["X-GitHub-Api-Version"] = "2022-11-28"
    request["If-None-Match"] = @last_etag if @last_etag
    request
  end

  def parse_rate_limit_headers(response)
    @rate_limit_remaining = response["x-ratelimit-remaining"]&.to_i
    @rate_limit_reset = response["x-ratelimit-reset"]&.to_i
    @poll_interval = response["x-poll-interval"]&.to_i || DEFAULT_POLL_INTERVAL

    Rails.logger.info "[GitHub] Rate limit: #{@rate_limit_remaining} remaining, resets at #{Time.at(@rate_limit_reset || 0)}, poll interval: #{@poll_interval}s"
  end

  def handle_rate_limit_exceeded(response)
    reset_time = Time.at(@rate_limit_reset || 0)
    Rails.logger.warn "[GitHub] Rate limit exceeded! Resets at #{reset_time} (#{seconds_until_reset}s from now)"
  end
end
