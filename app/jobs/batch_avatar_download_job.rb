class BatchAvatarDownloadJob < ApplicationJob
  queue_as :default

  # Process a limited batch of avatars per run to stay within rate limits
  BATCH_SIZE = 5

  def perform
    # Find actors that need avatar downloads:
    # - Have an avatar_url
    # - Don't have an avatar attached
    # - Haven't failed recently (respects AVATAR_RETRY_COOLDOWN)
    actors_needing_avatars = Actor
      .left_joins(:avatar_attachment)
      .where(active_storage_attachments: { id: nil })
      .where.not(avatar_url: nil)
      .where("avatar_failed_at IS NULL OR avatar_failed_at < ?", Actor::AVATAR_RETRY_COOLDOWN.ago)
      .limit(BATCH_SIZE)

    if actors_needing_avatars.empty?
      Rails.logger.info "[BatchAvatarDownloadJob] No actors need avatar downloads"
      return
    end

    Rails.logger.info "[BatchAvatarDownloadJob] Queuing avatar downloads for #{actors_needing_avatars.count} actors"

    actors_needing_avatars.each do |actor|
      DownloadAvatarJob.perform_later(actor.id)
    end
  end
end
