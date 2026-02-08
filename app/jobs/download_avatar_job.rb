require "net/http"
require "uri"

class DownloadAvatarJob < ApplicationJob
  queue_as :default

  # Retry with exponential backoff on rate limits
  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(actor_id)
    actor = Actor.find_by(id: actor_id)

    unless actor
      Rails.logger.warn "[DownloadAvatarJob] Actor #{actor_id} not found, skipping"
      return
    end

    if actor.avatar_stored?
      Rails.logger.debug "[DownloadAvatarJob] Avatar already stored for #{actor.login}, skipping"
      return
    end

    unless actor.avatar_url.present?
      Rails.logger.debug "[DownloadAvatarJob] No avatar URL for #{actor.login}, skipping"
      return
    end

    Rails.logger.info "[DownloadAvatarJob] Downloading avatar for #{actor.login}..."

    download_and_attach_avatar(actor)
  end

  private

  def download_and_attach_avatar(actor)
    uri = URI(actor.avatar_url)

    response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https") do |http|
      request = Net::HTTP::Get.new(uri)
      request["User-Agent"] = "GithubAnalyzer/1.0"
      http.request(request)
    end

    case response
    when Net::HTTPSuccess
      content_type = response["content-type"] || "image/png"
      extension = content_type.split("/").last.split(";").first
      filename = "#{actor.login}_avatar.#{extension}"

      actor.avatar.attach(
        io: StringIO.new(response.body),
        filename: filename,
        content_type: content_type
      )

      Rails.logger.info "[DownloadAvatarJob] Successfully stored avatar for #{actor.login} (#{response.body.bytesize} bytes)"
    when Net::HTTPRedirection
      # Follow redirect (GitHub avatars often redirect)
      new_url = response["location"]
      Rails.logger.debug "[DownloadAvatarJob] Following redirect to #{new_url}"
      actor.update(avatar_url: new_url)
      download_and_attach_avatar(actor)
    else
      Rails.logger.error "[DownloadAvatarJob] Failed to download avatar for #{actor.login}: HTTP #{response.code}"
    end
  rescue StandardError => e
    Rails.logger.error "[DownloadAvatarJob] Error downloading avatar for #{actor.login}: #{e.class} - #{e.message}"
    raise # Re-raise to trigger retry
  end
end
