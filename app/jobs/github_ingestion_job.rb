class GithubIngestionJob < ApplicationJob
  queue_as :default

  def perform
    Rails.logger.info "[GithubIngestionJob] Starting ingestion cycle..."

    service = EventIngestionService.new
    stats = service.ingest_once

    Rails.logger.info "[GithubIngestionJob] Cycle complete: #{stats[:processed]} processed, #{stats[:skipped]} skipped, #{stats[:errors]} errors"

    stats
  end
end
