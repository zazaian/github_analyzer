class EventIngestionService
  attr_reader :client, :stats

  def initialize(client: GithubClient.new)
    @client = client
    @stats = { processed: 0, skipped: 0, errors: 0 }
  end

  # Run a single ingestion cycle
  # Returns stats hash with processed/skipped/errors counts
  def ingest_once
    Rails.logger.info "[Ingestion] Starting ingestion cycle..."

    result = client.fetch_events

    if result[:not_modified]
      Rails.logger.info "[Ingestion] No new events (304 Not Modified)"
      return stats
    end

    if result[:rate_limited]
      Rails.logger.warn "[Ingestion] Rate limited, waiting #{client.seconds_until_reset}s"
      return stats
    end

    if result[:error]
      Rails.logger.error "[Ingestion] Failed to fetch events: #{result[:error]}"
      return stats
    end

    process_events(result[:events])

    Rails.logger.info "[Ingestion] Cycle complete: #{stats[:processed]} processed, #{stats[:skipped]} skipped, #{stats[:errors]} errors"
    stats
  end

  # Run continuous ingestion with polling
  def ingest_continuously(max_cycles: nil)
    cycles = 0

    loop do
      ingest_once

      cycles += 1
      break if max_cycles && cycles >= max_cycles

      if client.rate_limited?
        sleep_duration = client.seconds_until_reset + 1
        Rails.logger.info "[Ingestion] Rate limited, sleeping #{sleep_duration}s until reset"
        sleep(sleep_duration)
      else
        Rails.logger.info "[Ingestion] Sleeping #{client.poll_interval}s until next poll"
        sleep(client.poll_interval)
      end
    end

    stats
  end

  private

  def process_events(events)
    push_events = events.select { |e| e["type"] == "PushEvent" }
    Rails.logger.info "[Ingestion] Found #{push_events.size} PushEvents out of #{events.size} total events"

    push_events.each do |event_data|
      process_single_event(event_data)
    end
  end

  def process_single_event(event_data)
    github_event_id = event_data["id"]

    # Single idempotency check in create_from_event (returns nil if exists)
    push_event = PushEvent.create_from_event(event_data)

    if push_event.nil?
      @stats[:skipped] += 1
      Rails.logger.debug "[Ingestion] Skipping already ingested event #{github_event_id}"
    elsif push_event.persisted?
      @stats[:processed] += 1
      Rails.logger.info "[Ingestion] Ingested event #{github_event_id} (push #{push_event.push_id} to #{push_event.repository.name})"
    else
      @stats[:errors] += 1
      Rails.logger.error "[Ingestion] Failed to create event #{github_event_id}: #{push_event.errors.full_messages}"
    end
  rescue StandardError => e
    @stats[:errors] += 1
    Rails.logger.error "[Ingestion] Error processing event #{event_data['id']}: #{e.class} - #{e.message}"
  end
end
