class Repository < ApplicationRecord
  has_many :push_events, dependent: :restrict_with_error

  validates :github_id, presence: true, uniqueness: true

  # Find or create a repository from GitHub event data
  def self.find_or_create_from_event(repo_data)
    find_or_create_by(github_id: repo_data["id"]) do |repo|
      repo.assign_attributes(
        name: repo_data["name"],
        url: repo_data["url"]
      )
    end
  end

  def enriched?
    enriched_at.present?
  end

  def needs_enrichment?
    !enriched?
  end
end
