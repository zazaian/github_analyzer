require "net/http"
require "json"

class ActorEnrichmentService
  HTTP_OPEN_TIMEOUT = 10
  HTTP_READ_TIMEOUT = 30

  def enrich(actor)
    return { success: false, error: "No URL available" } if actor.url.blank?

    uri = URI(actor.url)
    response = fetch_with_rate_limit_awareness(uri)

    case response
    when Net::HTTPSuccess
      data = JSON.parse(response.body)
      actor.update(
        raw_data: data,
        enriched_at: Time.current
      )
      { success: true }
    when Net::HTTPNotFound
      Rails.logger.warn "[ActorEnrichmentService] Actor not found at #{actor.url}"
      { success: false, error: "Not found" }
    when Net::HTTPForbidden
      Rails.logger.warn "[ActorEnrichmentService] Rate limited fetching #{actor.url}"
      { success: false, error: "Rate limited", rate_limited: true }
    else
      { success: false, error: "HTTP #{response.code}" }
    end
  rescue Net::OpenTimeout, Net::ReadTimeout => e
    Rails.logger.error "[ActorEnrichmentService] Timeout enriching actor: #{e.class} - #{e.message}"
    { success: false, error: "timeout" }
  rescue StandardError => e
    Rails.logger.error "[ActorEnrichmentService] Error enriching actor: #{e.class} - #{e.message}"
    { success: false, error: e.message }
  end

  private

  def fetch_with_rate_limit_awareness(uri)
    request = Net::HTTP::Get.new(uri)
    request["Accept"] = "application/vnd.github+json"
    request["User-Agent"] = "GithubAnalyzer/1.0"
    request["X-GitHub-Api-Version"] = "2022-11-28"

    Net::HTTP.start(
      uri.hostname,
      uri.port,
      use_ssl: true,
      open_timeout: HTTP_OPEN_TIMEOUT,
      read_timeout: HTTP_READ_TIMEOUT
    ) do |http|
      http.request(request)
    end
  end
end
