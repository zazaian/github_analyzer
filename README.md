# GitHub Analyzer

A Rails service that ingests GitHub Push events from the public Events API, enriches them with actor and repository metadata, and stores them in PostgreSQL for analysis.

## Requirements

- Docker & Docker Compose
- No other dependencies required

## Quick Start

### 1. Start the System

```bash
docker compose up --build
```

This starts:
- **db**: PostgreSQL database
- **app**: Rails web server (port 3000)
- **worker**: Solid Queue background job processor

The worker automatically runs the ingestion job every 60 seconds.

### 2. Setup Database (first run only)

```bash
docker compose run --rm app bin/rails db:create db:migrate
```

### 3. View Logs

```bash
# All services
docker compose logs -f

# Just the worker (ingestion logs)
docker compose logs -f worker
```

## How to Run Ingestion

Ingestion runs automatically via the `worker` service every 60 seconds. No manual action required.

To trigger a manual one-time ingestion:

```bash
docker compose run --rm app bin/rails runner "GithubIngestionJob.perform_now"
```

## How to Run Tests

```bash
docker compose run --rm test
```

Or run specific tests:

```bash
docker compose run --rm app bin/rails test test/models/push_event_test.rb
```

## How to Verify It's Working

### Expected Logs

After starting with `docker compose up`, you should see logs like:

```
worker-1  | [GithubIngestionJob] Starting ingestion cycle...
worker-1  | [GitHub] Rate limit: 58 remaining, resets at 2024-..., poll interval: 60s
worker-1  | [Ingestion] Found 12 PushEvents out of 30 total events
worker-1  | [Ingestion] Ingested event 12345 (push 67890 to user/repo)
worker-1  | [GithubIngestionJob] Cycle complete: 12 processed, 0 skipped, 0 errors
```

### Check Database Records

```bash
# Open Rails console
docker compose run --rm app bin/rails console

# Check counts
PushEvent.count
Actor.count
Repository.count

# View recent events
PushEvent.order(created_at: :desc).limit(5).each do |e|
  puts "#{e.github_event_id}: #{e.repository.name} by #{e.actor.login}"
end

# Check enrichment status
Actor.where.not(enriched_at: nil).count
Repository.where.not(enriched_at: nil).count
```

### Timeline

- **Immediately**: Database tables created
- **Within 1 minute**: First ingestion cycle runs, events appear
- **Within 2-3 minutes**: Enrichment jobs complete for actors/repositories

## Architecture Overview

See [DESIGN_BRIEF.md](DESIGN_BRIEF.md) for detailed architecture documentation.

**Key components:**
- `GithubIngestionJob`: Recurring job that polls GitHub Events API
- `EventIngestionService`: Processes and stores PushEvents
- `EnrichActorJob` / `EnrichRepositoryJob`: Fetches additional metadata
- `GithubClient`: HTTP client with rate limit handling and ETag support

**Data flow:**
1. Worker polls GitHub `/events` every 60 seconds
2. PushEvents are filtered and stored with structured fields
3. Enrichment jobs queue for new actors/repositories
4. All data stored in PostgreSQL with raw JSON preserved

## Configuration

Environment variables (set in `docker-compose.yml`):

| Variable | Description | Default |
|----------|-------------|---------|
| `GITHUB_ANALYZER_DATABASE_HOST` | PostgreSQL host | `db` |
| `GITHUB_ANALYZER_DATABASE_USERNAME` | Database user | `postgres` |
| `GITHUB_ANALYZER_DATABASE_PASSWORD` | Database password | `postgres` |
| `GITHUB_ANALYZER_DATABASE_NAME` | Database name | `github_analyzer_development` |

## Stopping the Service

```bash
docker compose down

# To also remove the database volume:
docker compose down -v
```
