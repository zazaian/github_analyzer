# GitHub Analyzer

A Rails service that ingests GitHub Push events from the public Events API, enriches them with actor and repository metadata, and stores them in PostgreSQL for analysis.

## Features Implemented

### Core User Stories (All Complete)

**Story 1: Ingest GitHub Push Events** ✅
- Events ingested from GitHub Public Events API (`https://api.github.com/events`)
- Only `PushEvent` items are processed
- Each event persisted durably to PostgreSQL
- Events uniquely identified by `github_event_id`
- Continuous ingestion via recurring background job (every 60 seconds)

**Story 2: Persist Raw and Structured Data** ✅
- Raw event payloads retained in `raw_payload` JSONB column
- Queryable fields without JSON parsing:
  - `repository_id` (foreign key to repositories table)
  - `push_id`
  - `ref`
  - `head`
  - `before`
- Data modeling documented in [DESIGN_BRIEF.md](DESIGN_BRIEF.md)

**Story 3: Enrich Push Events** ✅
- Actor data retrieved and stored (login, avatar_url, profile URL)
- Repository data retrieved and stored (name, URL)
- Enrichment jobs avoid unnecessary repeated fetches (checks `enriched?` before API calls)
- Approach documented in design brief

**Story 4: Operability and Observability** ✅
- Logs indicate ingestion behavior, successful processing, failures/retries
- Malformed or unexpected data handled gracefully (logged, not crashed)
- Service does not crash-loop on transient failures (Solid Queue retry with backoff)

### Optional Extensions (All Complete)

**Extension A: Rate Limiting & Fan-Out Control** ✅
- Controls API request amplification (single recurring job, no concurrent fetches)
- Respects `X-Poll-Interval` header (60-second minimum between requests)
- Uses ETag/If-None-Match for conditional requests (304 responses don't count against limits)
- Tracks `X-RateLimit-Remaining` and `X-RateLimit-Reset` headers
- Background processing via Solid Queue (non-blocking)
- Behavior documented in design brief

**Extension B: Idempotency & Restart Safety** ✅
- Duplicate events prevented via unique constraint on `github_event_id`
- `PushEvent.create_from_event` checks existence before insert
- Safe to restart or re-run ingestion without duplicates
- Foreign key constraints ensure referential integrity
- Tradeoffs documented in design brief

**Extension C: Object Storage** ✅
- Contributor avatars stored via Rails Active Storage
- Durable references persisted in `active_storage_blobs` table
- Avoids re-downloads (`avatar.attached?` check before downloading)
- Bounded storage: max 100 avatars, 30-day retention for inactive actors
- `CleanupOldAvatarsJob` enforces limits daily
- Documented in design brief

**Extension D: Testing Strategy** ✅
- 57 unit tests covering key logic (models, services, jobs)
- Integration tests for GitHub client and ingestion flow
- WebMock for HTTP stubbing
- Tests run via `docker compose run --rm test`
- Testing approach: focused on critical paths (idempotency, rate limiting, avatar storage)

## Requirements

- Docker & Docker Compose
- No other dependencies required

## Quick Start (One Command)

```bash
./bin/quickstart
```

This single command will:
1. Build all Docker containers
2. Start the PostgreSQL database
3. Run database migrations
4. Start all services (web app, worker)

Once complete, the worker automatically ingests GitHub events every 60 seconds.

### Manual Setup (Alternative)

If you prefer to run steps individually:

```bash
# Build and start all services
docker compose up --build -d

# Setup database (first run only)
docker compose run --rm app bin/rails db:create db:migrate

# View logs
docker compose logs -f worker
```

### Services Started

- **db**: PostgreSQL database (port 5432)
- **app**: Rails web server (http://localhost:3000)
- **worker**: Solid Queue background job processor

## How to Run Ingestion

Ingestion runs automatically via the `worker` service every 60 seconds. No manual action required.

To trigger a manual one-time ingestion:

```bash
docker compose run --rm app bin/rails runner "GithubIngestionJob.perform_now"
```

## How to Run Tests & CI Checks

### Run All Tests

```bash
docker compose run --rm test
```

Or run specific tests:

```bash
docker compose run --rm app bin/rails test test/models/push_event_test.rb
```

### Run Full CI Suite

```bash
# All tests (57 tests, 249 assertions)
docker compose run --rm test

# Linting (RuboCop with rubocop-rails-omakase style)
docker compose run --rm app bin/rubocop

# Security scan
docker compose run --rm app bin/brakeman --no-pager -q

# Dependency audit
docker compose run --rm app bin/bundler-audit
```

### Run All CI Checks

Use the verification script to run all checks at once:

```bash
./bin/verify
```

This runs:
- Unit tests (57 tests, 249 assertions)
- RuboCop linting (50 files)
- Brakeman security scan
- Data ingestion check
- Avatar storage stats

Or run checks individually:

```bash
# Tests (using test container with isolated database)
docker compose run --rm test

# Linting
docker compose run --rm app bin/rubocop

# Security
docker compose run --rm app bin/brakeman --no-pager -q
docker compose run --rm app bin/bundler-audit
```

Expected results:
- **Tests**: 57 tests, 249 assertions, 0 failures
- **RuboCop**: 50 files, no offenses
- **Brakeman**: 0 security warnings
- **Bundler-audit**: No vulnerabilities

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

### Check System Status

```bash
docker compose run --rm app bin/rails status
```

Example output:

```
==================================================
GitHub Analyzer Status
==================================================

Record Counts
------------------------------
  PushEvents:    1672
  Actors:        1070
  Repositories:  1502

Recent Events (last 5)
------------------------------
  8261355766: venkatengineer/Vibeathon_code_cookers by venkatengineer
  8261355912: OpenDocCN/dsai-notes-zh by wizardforcel
  8261355772: akash-ramasani/greenhouse-jobs-scrapper by akash-ramasani
  8261355779: cheeseburger9309/AstraSim by cheeseburger9309
  8261355780: harrystark01/DRAGON-BYTE-Phishing-Tool by harrystark01

Enrichment Status
------------------------------
  Actors:        67/1070 enriched
  Repositories:  104/1502 enriched

Avatar Status
------------------------------
  Stored:        35
  Failed:        0

API State
------------------------------
  Rate limit:    58 remaining
  ETag cached:   yes
  Poll interval: 60s

==================================================
```

Additional status commands:

```bash
bin/rails status:counts      # Just record counts
bin/rails status:recent      # Just recent events
bin/rails status:enrichment  # Just enrichment status
bin/rails avatars:stats      # Avatar storage statistics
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
- `BatchAvatarDownloadJob` / `DownloadAvatarJob`: Downloads contributor avatars
- `CleanupOldAvatarsJob`: Enforces bounded avatar storage (max 100, 30-day retention)

**Data flow:**
1. Worker polls GitHub `/events` every 60 seconds
2. PushEvents are filtered and stored with structured fields
3. Enrichment jobs queue for new actors/repositories
4. Avatar download jobs run every 10 minutes (5 per batch)
5. All data stored in PostgreSQL with raw JSON preserved

**Avatar Management:**

```bash
# View storage statistics
docker compose run --rm app bin/rails avatars:stats

# Trigger batch download
docker compose run --rm app bin/rails avatars:download

# Run cleanup job
docker compose run --rm app bin/rails avatars:cleanup
```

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
