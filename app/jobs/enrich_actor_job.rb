class EnrichActorJob < ApplicationJob
  queue_as :default

  def perform(actor_id)
    actor = Actor.find_by(id: actor_id)

    unless actor
      Rails.logger.warn "[EnrichActorJob] Actor #{actor_id} not found, skipping"
      return
    end

    if actor.enriched?
      Rails.logger.debug "[EnrichActorJob] Actor #{actor.login} already enriched, skipping"
      return
    end

    Rails.logger.info "[EnrichActorJob] Enriching actor #{actor.login} (#{actor.github_id})..."

    enrichment_service = ActorEnrichmentService.new
    result = enrichment_service.enrich(actor)

    if result[:success]
      Rails.logger.info "[EnrichActorJob] Successfully enriched actor #{actor.login}"
    else
      Rails.logger.error "[EnrichActorJob] Failed to enrich actor #{actor.login}: #{result[:error]}"
    end
  end
end
