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

## Key Tradeoffs

| Decision | Tradeoff |
|----------|----------|
| Polling vs Webhooks | Polling chosen because we're reading public events, not our own repos. Webhooks would require a public endpoint and GitHub App setup. |
| Async enrichment | Enrichment runs in background jobs to not block ingestion. Accepts eventual consistency for richer data. |
| 60s poll interval | Matches GitHub's recommendation. Could miss events if >30 events/minute occur, but this is acceptable for analysis use case. |
| Store raw payload | Keeps full event data for audit/debug at cost of storage. Structured fields enable queries without JSON parsing. |
| Single recurring job | Simpler than continuous polling loop. Solid Queue handles scheduling and prevents overlap. |

## What I Did Not Build

- **Authentication**: Spec requires unauthenticated access. Would increase rate limit to 5000/hr if added.
- **Pagination**: GitHub events endpoint returns ~30 events. For this use case, single page is sufficient.
- **Event types beyond PushEvent**: Only PushEvent required per spec. Architecture supports adding more.
- **API endpoints**: Service is ingestion-focused. Query interface could be added via Rails controllers.
- **Metrics/dashboards**: Logs provide observability. Production would benefit from Prometheus/Grafana.
- **Webhook receiver**: Would complement polling for real-time updates but requires infrastructure.

## Assumptions

1. Event volume is manageable within rate limits (~30 events per poll is typical)
2. Eventual consistency for enrichment data is acceptable
3. PostgreSQL JSONB queries are sufficient for analysis needs
4. Local Docker environment mirrors production sufficiently
