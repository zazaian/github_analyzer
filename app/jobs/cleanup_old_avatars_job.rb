class CleanupOldAvatarsJob < ApplicationJob
  queue_as :default

  # Maximum number of avatars to keep (bounded storage)
  MAX_AVATARS = 100

  # Actors inactive for this long may have avatars purged
  INACTIVE_THRESHOLD = 30.days

  def perform
    Rails.logger.info "[CleanupOldAvatarsJob] Starting avatar cleanup..."

    # Strategy 1: Remove avatars for actors with no recent push events
    cleanup_inactive_actors

    # Strategy 2: If still over limit, remove oldest avatars
    enforce_storage_limit

    Rails.logger.info "[CleanupOldAvatarsJob] Cleanup complete"
  end

  private

  def cleanup_inactive_actors
    # Use github_created_at (actual event time) if available, fall back to created_at (ingest time)
    inactive_actors = Actor
      .joins(:avatar_attachment)
      .left_joins(:push_events)
      .group("actors.id")
      .having(
        "MAX(COALESCE(push_events.github_created_at, push_events.created_at)) < ? OR MAX(push_events.id) IS NULL",
        INACTIVE_THRESHOLD.ago
      )

    count = 0
    inactive_actors.find_each do |actor|
      actor.avatar.purge
      count += 1
    end

    Rails.logger.info "[CleanupOldAvatarsJob] Purged #{count} avatars from inactive actors" if count > 0
  end

  def enforce_storage_limit
    current_count = ActiveStorage::Attachment.where(record_type: "Actor", name: "avatar").count

    return unless current_count > MAX_AVATARS

    excess = current_count - MAX_AVATARS
    Rails.logger.info "[CleanupOldAvatarsJob] Storage limit exceeded (#{current_count}/#{MAX_AVATARS}), removing #{excess} oldest avatars"

    # Find oldest avatars by attachment creation date
    oldest_attachments = ActiveStorage::Attachment
      .where(record_type: "Actor", name: "avatar")
      .order(created_at: :asc)
      .limit(excess)

    oldest_attachments.each do |attachment|
      attachment.purge
    end
  end
end
