class EnrichRepositoryJob < ApplicationJob
  queue_as :default

  def perform(repository_id)
    repository = Repository.find_by(id: repository_id)

    unless repository
      Rails.logger.warn "[EnrichRepositoryJob] Repository #{repository_id} not found, skipping"
      return
    end

    if repository.enriched?
      Rails.logger.debug "[EnrichRepositoryJob] Repository #{repository.name} already enriched, skipping"
      return
    end

    Rails.logger.info "[EnrichRepositoryJob] Enriching repository #{repository.name} (#{repository.github_id})..."

    enrichment_service = RepositoryEnrichmentService.new
    result = enrichment_service.enrich(repository)

    if result[:success]
      Rails.logger.info "[EnrichRepositoryJob] Successfully enriched repository #{repository.name}"
    else
      Rails.logger.error "[EnrichRepositoryJob] Failed to enrich repository #{repository.name}: #{result[:error]}"
    end
  end
end
