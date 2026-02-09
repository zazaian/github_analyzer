namespace :status do
  desc "Show overall system status including counts, recent events, and enrichment status"
  task all: :environment do
    puts "=" * 50
    puts "GitHub Analyzer Status"
    puts "=" * 50
    puts ""

    # Record counts
    puts "Record Counts"
    puts "-" * 30
    puts "  PushEvents:    #{PushEvent.count}"
    puts "  Actors:        #{Actor.count}"
    puts "  Repositories:  #{Repository.count}"
    puts ""

    # Recent events
    puts "Recent Events (last 5)"
    puts "-" * 30
    recent = PushEvent.includes(:actor, :repository).order(created_at: :desc).limit(5)
    if recent.any?
      recent.each do |e|
        puts "  #{e.github_event_id}: #{e.repository.name} by #{e.actor.login}"
      end
    else
      puts "  No events ingested yet"
    end
    puts ""

    # Enrichment status
    puts "Enrichment Status"
    puts "-" * 30
    actors_enriched = Actor.where.not(enriched_at: nil).count
    actors_total = Actor.count
    repos_enriched = Repository.where.not(enriched_at: nil).count
    repos_total = Repository.count
    puts "  Actors:        #{actors_enriched}/#{actors_total} enriched"
    puts "  Repositories:  #{repos_enriched}/#{repos_total} enriched"
    puts ""

    # Avatar status
    puts "Avatar Status"
    puts "-" * 30
    avatars_stored = Actor.joins(:avatar_attachment).count
    avatars_failed = Actor.where.not(avatar_failed_at: nil).count
    puts "  Stored:        #{avatars_stored}"
    puts "  Failed:        #{avatars_failed}"
    puts ""

    # API state
    puts "API State"
    puts "-" * 30
    if defined?(GithubApiState) && GithubApiState.table_exists?
      state = GithubApiState.find_by(key: "events")
      if state
        puts "  Rate limit:    #{state.rate_limit_remaining || 'unknown'} remaining"
        puts "  ETag cached:   #{state.last_etag.present? ? 'yes' : 'no'}"
        puts "  Poll interval: #{state.poll_interval}s"
      else
        puts "  No API state recorded yet"
      end
    else
      puts "  API state table not available"
    end
    puts ""
    puts "=" * 50
  end

  desc "Show record counts"
  task counts: :environment do
    puts "PushEvents:    #{PushEvent.count}"
    puts "Actors:        #{Actor.count}"
    puts "Repositories:  #{Repository.count}"
  end

  desc "Show recent events"
  task recent: :environment do
    PushEvent.includes(:actor, :repository).order(created_at: :desc).limit(5).each do |e|
      puts "#{e.github_event_id}: #{e.repository.name} by #{e.actor.login}"
    end
  end

  desc "Show enrichment status"
  task enrichment: :environment do
    puts "Actors enriched:        #{Actor.where.not(enriched_at: nil).count}/#{Actor.count}"
    puts "Repositories enriched:  #{Repository.where.not(enriched_at: nil).count}/#{Repository.count}"
  end
end

desc "Show system status (alias for status:all)"
task status: "status:all"
