class PushEvent < ApplicationRecord
  belongs_to :actor
  belongs_to :repository

  validates :github_event_id, presence: true, uniqueness: true
  validates :push_id, presence: true

  # Enrichment disabled to stay within GitHub's 60 req/hr rate limit
  # Uncomment to enable enrichment when using authenticated requests
  # after_create :queue_enrichment_jobs

  # Create a push event from GitHub API event data
  # Returns nil if event already exists (idempotent)
  def self.create_from_event(event_data)
    return nil if exists?(github_event_id: event_data["id"])

    actor = Actor.find_or_create_from_event(event_data["actor"])
    repository = Repository.find_or_create_from_event(event_data["repo"])
    payload = event_data["payload"]

    create(
      github_event_id: event_data["id"],
      push_id: payload["push_id"],
      actor: actor,
      repository: repository,
      ref: payload["ref"],
      head: payload["head"],
      before: payload["before"],
      raw_payload: event_data,
      github_created_at: event_data["created_at"]
    )
  end

  # Check if an event has already been ingested
  def self.already_ingested?(github_event_id)
    exists?(github_event_id: github_event_id)
  end

  private

  def queue_enrichment_jobs
    EnrichActorJob.perform_later(actor_id) if actor.needs_enrichment?
    EnrichRepositoryJob.perform_later(repository_id) if repository.needs_enrichment?
  end
end
