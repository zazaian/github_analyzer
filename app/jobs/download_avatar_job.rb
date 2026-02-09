require "net/http"
require "uri"

class DownloadAvatarJob < ApplicationJob
  queue_as :default

  HTTP_OPEN_TIMEOUT = 10
  HTTP_READ_TIMEOUT = 30
  MAX_REDIRECTS = 5

  # Retry with exponential backoff on transient errors
  retry_on Net::OpenTimeout, Net::ReadTimeout, wait: :polynomially_longer, attempts: 3

  # Don't retry on permanent failures
  discard_on ActiveRecord::RecordNotFound

  def perform(actor_id, redirect_count: 0)
    actor = Actor.find(actor_id)

    if actor.avatar_stored?
      Rails.logger.debug "[DownloadAvatarJob] Avatar already stored for #{actor.login}, skipping"
      return
    end

    unless actor.avatar_url.present?
      Rails.logger.debug "[DownloadAvatarJob] No avatar URL for #{actor.login}, skipping"
      return
    end

    if actor.avatar_failed_recently?
      Rails.logger.debug "[DownloadAvatarJob] Avatar download failed recently for #{actor.login}, skipping"
      return
    end

    Rails.logger.info "[DownloadAvatarJob] Downloading avatar for #{actor.login}..."

    download_and_attach_avatar(actor, redirect_count: redirect_count)
  end

  private

  def download_and_attach_avatar(actor, redirect_count:)
    if redirect_count >= MAX_REDIRECTS
      Rails.logger.error "[DownloadAvatarJob] Too many redirects for #{actor.login}, marking as failed"
      actor.mark_avatar_failed!
      return
    end

    uri = URI(actor.avatar_url)

    response = Net::HTTP.start(
      uri.hostname,
      uri.port,
      use_ssl: uri.scheme == "https",
      open_timeout: HTTP_OPEN_TIMEOUT,
      read_timeout: HTTP_READ_TIMEOUT
    ) do |http|
      request = Net::HTTP::Get.new(uri)
      request["User-Agent"] = "GithubAnalyzer/1.0"
      http.request(request)
    end

    case response
    when Net::HTTPSuccess
      attach_avatar(actor, response)
      actor.clear_avatar_failure!
    when Net::HTTPRedirection
      handle_redirect(actor, response, redirect_count)
    when Net::HTTPNotFound, Net::HTTPGone
      Rails.logger.warn "[DownloadAvatarJob] Avatar not found for #{actor.login}: HTTP #{response.code}"
      actor.mark_avatar_failed!
    when Net::HTTPForbidden, Net::HTTPTooManyRequests
      Rails.logger.warn "[DownloadAvatarJob] Rate limited downloading avatar for #{actor.login}"
      raise "Rate limited" # Trigger retry
    else
      Rails.logger.error "[DownloadAvatarJob] Failed to download avatar for #{actor.login}: HTTP #{response.code}"
      actor.mark_avatar_failed!
    end
  end

  def attach_avatar(actor, response)
    content_type = response["content-type"] || "image/png"
    extension = content_type.split("/").last.split(";").first
    filename = "#{actor.login}_avatar.#{extension}"

    actor.avatar.attach(
      io: StringIO.new(response.body),
      filename: filename,
      content_type: content_type
    )

    Rails.logger.info "[DownloadAvatarJob] Successfully stored avatar for #{actor.login} (#{response.body.bytesize} bytes)"
  end

  def handle_redirect(actor, response, redirect_count)
    new_url = response["location"]
    Rails.logger.debug "[DownloadAvatarJob] Following redirect to #{new_url} (#{redirect_count + 1}/#{MAX_REDIRECTS})"
    actor.update!(avatar_url: new_url)
    download_and_attach_avatar(actor, redirect_count: redirect_count + 1)
  end
end
