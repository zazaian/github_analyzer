class Actor < ApplicationRecord
  has_many :push_events, dependent: :restrict_with_error
  has_one_attached :avatar

  validates :github_id, presence: true, uniqueness: true

  # Configuration: whether to update existing records with fresh data
  class_attribute :update_existing_records, default: true

  # Cooldown period after avatar download failure before retrying
  AVATAR_RETRY_COOLDOWN = 1.day

  # Find or create an actor from GitHub event data
  # Also updates existing records with fresh data if configured
  def self.find_or_create_from_event(actor_data)
    actor = find_or_initialize_by(github_id: actor_data["id"])

    if actor.new_record? || update_existing_records
      actor.assign_attributes(
        login: actor_data["login"],
        avatar_url: actor_data["avatar_url"],
        url: actor_data["url"]
      )
    end

    actor.save! if actor.changed?
    actor
  end

  def enriched?
    enriched_at.present?
  end

  def needs_enrichment?
    !enriched?
  end

  def avatar_stored?
    avatar.attached?
  end

  def needs_avatar_download?
    return false if avatar_url.blank?
    return false if avatar_stored?
    return false if avatar_failed_recently?

    true
  end

  def avatar_failed_recently?
    avatar_failed_at.present? && avatar_failed_at > AVATAR_RETRY_COOLDOWN.ago
  end

  def mark_avatar_failed!
    update!(avatar_failed_at: Time.current)
  end

  def clear_avatar_failure!
    update!(avatar_failed_at: nil) if avatar_failed_at.present?
  end
end
