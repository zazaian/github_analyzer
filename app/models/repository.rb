class Repository < ApplicationRecord
  has_many :push_events, dependent: :restrict_with_error

  validates :github_id, presence: true, uniqueness: true

  # Configuration: whether to update existing records with fresh data
  class_attribute :update_existing_records, default: true

  # Find or create a repository from GitHub event data
  # Also updates existing records with fresh data if configured
  def self.find_or_create_from_event(repo_data)
    repo = find_or_initialize_by(github_id: repo_data["id"])

    if repo.new_record? || update_existing_records
      repo.assign_attributes(
        name: repo_data["name"],
        url: repo_data["url"]
      )
    end

    repo.save! if repo.changed?
    repo
  end

  def enriched?
    enriched_at.present?
  end

  def needs_enrichment?
    !enriched?
  end
end
