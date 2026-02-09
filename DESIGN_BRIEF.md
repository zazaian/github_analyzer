# Design Brief: GitHub Event Analyzer

## Problem Understanding

The goal is to build an internal service that ingests GitHub Push events from the public Events API, enriches them with actor and repository metadata, and stores them durably for future analysis. The service must run unattended, handle GitHub's rate limits gracefully, and behave predictably under failure conditions.

Key constraints:
- No authenticated GitHub token (60 requests/hour limit)
- Must avoid wasteful polling
- Must handle rate limits without crashing
- Data must be queryable without parsing raw JSON

## Architecture

```
┌─────────────────┐     ┌──────────────────┐     ┌────────────┐
│ GitHub Events   │────▶│  Solid Queue     │────▶│ PostgreSQL │
│ API             │     │  Workers         │     │            │
└─────────────────┘     └──────────────────┘     └────────────┘
                               │
        ┌──────────────────────┼──────────────────────┐
        ▼                      ▼                      ▼
┌──────────────┐    ┌──────────────────┐    ┌────────────────────┐
│ Ingestion    │    │ Actor Enrichment │    │ Repo Enrichment    │
│ Job (1/min)  │    │ Job              │    │ Job                │
└──────────────┘    └──────────────────┘    └────────────────────┘
```

**Components:**
- **GithubIngestionJob**: Recurring job (every 60s) that fetches events and filters for PushEvents
- **EnrichActorJob/EnrichRepositoryJob**: Background jobs that fetch additional metadata
- **GithubClient**: HTTP client with ETag support and rate limit tracking
- **EventIngestionService**: Orchestrates event processing with idempotency checks

**Data Model:**
- `push_events`: Stores structured fields (ref, head, before, push_id) + raw JSON payload
- `actors`: GitHub users with enriched profile data
- `repositories`: GitHub repos with enriched metadata

## Rate Limit Strategy

GitHub's unauthenticated rate limit is 60 requests/hour with a recommended 60-second poll interval.

**Approach:**
1. **Respect X-Poll-Interval**: Poll every 60 seconds (matches GitHub's recommendation)
2. **ETag/If-None-Match**: Send previous ETag to get 304 responses when no new events exist. 304 responses don't count against rate limits.
3. **Track headers**: Monitor X-RateLimit-Remaining and X-RateLimit-Reset
4. **Graceful degradation**: On 403 rate limit response, log warning and wait for reset
5. **No retry storms**: Single scheduled job prevents multiple concurrent fetches

**Enrichment tradeoff:**
- Enrichment is **disabled by default** to stay within rate limits
- The event payload already contains basic actor/repo info (id, login, name, url)
- Full enrichment would require 1 API call per unique actor + 1 per unique repo
- With 60 req/hr limit, this quickly exhausts the budget
- Enrichment can be enabled when using authenticated tokens (5000 req/hr)

## Durability & Idempotency

**Event ingestion:**
- Each event has a unique `github_event_id` with database uniqueness constraint
- `PushEvent.create_from_event` checks existence before insert
- Safe to re-run ingestion without duplicates

**Enrichment:**
- Jobs check `enriched?` before making API calls
- `find_or_create_by` pattern for actors/repositories prevents duplicates
- Foreign key constraints ensure referential integrity

**Failure handling:**
- All API calls wrapped in error handling
- Malformed data logged but doesn't crash the service
- Solid Queue provides automatic job retries with backoff

## Resilience Patterns

**HTTP Timeouts**: All external HTTP calls use explicit timeouts (10s connect, 30s read) to prevent worker threads from hanging on slow or unresponsive endpoints.

**Persistent API State**: ETag and rate limit headers are persisted to database (`github_api_states` table) so conditional requests work across job runs and container restarts. This maximizes 304 responses and minimizes wasted API calls.

**Avatar Failure Tracking**: Failed avatar downloads are tracked with a 1-day cooldown (`avatar_failed_at`) to prevent retry storms on permanently broken URLs. After cooldown, downloads are retried automatically.

**Redirect Limits**: Avatar downloads follow up to 5 redirects before marking as failed, preventing infinite redirect loops.

**Fresh Data on Re-encounter**: When an actor or repository is seen again in a new event, their basic info (login, avatar_url, name) is refreshed from the payload, keeping data current without additional API calls.

**Configurable Enrichment**: Auto-enrichment is controlled via environment variable (`GITHUB_ANALYZER_AUTO_ENRICH`) rather than code comments, making it easy to toggle in different environments.

## Key Tradeoffs

| Decision | Tradeoff |
|----------|----------|
| Polling vs Webhooks | Polling chosen because we're reading public events, not our own repos. Webhooks would require a public endpoint and GitHub App setup. |
| Async enrichment | Enrichment runs in background jobs to not block ingestion. Accepts eventual consistency for richer data. |
| 60s poll interval | Matches GitHub's recommendation. Could miss events if >30 events/minute occur, but this is acceptable for analysis use case. |
| Store raw payload | Keeps full event data for audit/debug at cost of storage. Structured fields enable queries without JSON parsing. |
| Single recurring job | Simpler than continuous polling loop. Solid Queue handles scheduling and prevents overlap. |

## Extension C: Object Storage (Avatar Downloads)

The service downloads and stores contributor avatars using Rails Active Storage with bounded storage to prevent unbounded growth.

### Architecture

```
┌────────────────────┐     ┌──────────────────────┐     ┌─────────────────┐
│ BatchAvatarDownload│────▶│ DownloadAvatarJob    │────▶│ Active Storage  │
│ (every 10 min)     │     │ (per actor)          │     │ (local disk)    │
└────────────────────┘     └──────────────────────┘     └─────────────────┘
                                                                │
┌────────────────────┐                                          │
│ CleanupOldAvatars  │──────────────────────────────────────────┘
│ (daily at 3am)     │  (enforces MAX_AVATARS=100, 30-day retention)
└────────────────────┘
```

### How It Works

1. **BatchAvatarDownloadJob** (runs every 10 minutes)
   - Finds actors with `avatar_url` but no attached avatar
   - Enqueues 5 `DownloadAvatarJob` per batch to throttle downloads
   - Avatar URLs from `avatars.githubusercontent.com` are separate from API rate limits

2. **DownloadAvatarJob** (per actor)
   - Downloads avatar via HTTP with redirect following
   - Attaches to Actor via Active Storage
   - Retries on network errors; discards on 404/4xx

3. **CleanupOldAvatarsJob** (runs daily at 3am)
   - Removes avatars for actors inactive >30 days (no recent PushEvents)
   - Enforces hard cap of 100 stored avatars
   - Keeps avatars for most recently active actors when over limit

### Bounded Storage Strategy

| Control | Value | Rationale |
|---------|-------|----------|
| MAX_AVATARS | 100 | Prevents unbounded storage growth |
| RETENTION_DAYS | 30 | Removes stale data for inactive contributors |
| BATCH_SIZE | 5 | Throttles concurrent downloads |
| Batch interval | 10 min | Max 30 downloads/hour |

### Avoiding Re-downloads

- `actor.avatar.attached?` check before downloading
- `needs_avatar_download?` helper returns false if already stored
- Job skips actors that already have avatars

### Durable References

- Active Storage creates `active_storage_blobs` entries with:
  - `key`: Unique identifier for the stored file
  - `filename`: Original filename
  - `checksum`: MD5 for integrity verification
- References survive restarts; files stored in `storage/` directory

### Rake Tasks for Management

```bash
bin/rails avatars:stats     # Show storage statistics
bin/rails avatars:download  # Trigger batch download
bin/rails avatars:cleanup   # Run cleanup job
bin/rails avatars:purge_all # Remove all avatars (with confirmation)
```

## What I Did Not Build

- **Authentication**: Spec requires unauthenticated access. Would increase rate limit to 5000/hr if added.
- **Pagination**: GitHub events endpoint returns ~30 events. For this use case, single page is sufficient.
- **Event types beyond PushEvent**: Only PushEvent required per spec. Architecture supports adding more.
- **API endpoints**: Service is ingestion-focused. Query interface could be added via Rails controllers.
- **Metrics/dashboards**: Logs provide observability. Production would benefit from Prometheus/Grafana.
- **Webhook receiver**: Would complement polling for real-time updates but requires infrastructure.
- **Cloud object storage**: Active Storage uses local disk. Production would use S3/GCS backends.

## Assumptions

1. Event volume is manageable within rate limits (~30 events per poll is typical)
2. Eventual consistency for enrichment data is acceptable
3. PostgreSQL JSONB queries are sufficient for analysis needs
4. Local Docker environment mirrors production sufficiently
