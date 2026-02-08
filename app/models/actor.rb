class Actor < ApplicationRecord
  has_many :push_events, dependent: :restrict_with_error
  has_one_attached :avatar

  validates :github_id, presence: true, uniqueness: true

  # Find or create an actor from GitHub event data
  def self.find_or_create_from_event(actor_data)
    find_or_create_by(github_id: actor_data["id"]) do |actor|
      actor.assign_attributes(
        login: actor_data["login"],
        avatar_url: actor_data["avatar_url"],
        url: actor_data["url"]
      )
    end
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
    avatar_url.present? && !avatar_stored?
  end
end
