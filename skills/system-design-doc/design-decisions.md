# Design Decisions Reference

Technical judgment for the decisions inside a design doc. `checklist.md` checks the *doc*; this file checks the *design*. Use it in three places:

- **Mode B (B3):** start from the default in each area. A non-default choice needs a one-sentence reason tied to a stated requirement or number ("Cassandra, because chat writes peak at 50k/s and every read is by chat ID").
- **Mode A (A5):** for each mechanism you found in the code, look up its row in [Failure-mode pairings](#failure-mode-pairings). If the code has the mechanism but not the countermeasure, record it in Open Questions. Do not assume the countermeasure exists somewhere you did not read.
- **Reviewing any design:** run both tables, then sanity-check claims with [Numbers](#numbers-for-estimation).

## Defaults and switch conditions

Start with the default. Switch only when the condition holds and you can name it. "It scales better" is not a condition; a number or a hard requirement is.

| Area | Default | Switch when | Cost you accept by switching |
|---|---|---|---|
| Deployment shape | Monolith behind a load balancer | The monolith clearly blocks teams (deploy contention) or one part needs very different scaling or isolation | Network calls, partial failure, distributed debugging, no cross-service joins or transactions |
| Scaling compute | Scale up (bigger box) | One box cannot carry the peak, or one box going down is not acceptable | Servers must be stateless; you need a load balancer and health checks |
| Server state | Stateless; sessions in a shared store or a signed token; files in object storage | Never keep request state on local disk or memory if you have more than one server | n/a |
| Load balancing | Round robin, L7 | Request cost varies a lot → least connections. Raw TCP or extreme throughput → L4 | L4 cannot route by path or header |
| Primary store | Relational SQL | Huge simple key lookups, very high write volume read by a known key, schema that really varies per record, or graph traversal as the main query | Weaker transactions and constraints; queries limited to the access patterns you designed for |
| NoSQL family | (only after the switch above) | Key-value: get/set by key, TTL. Document: varying fields. Wide-column: write-heavy, read by partition key. Graph: relationship-first queries | Each family is fast only on its designed access path |
| Read scaling | Indexes on hot filter/join/sort columns, then cache, then read replicas | Replicas only after indexes and cache stop being enough | Replication lag (see pairings) |
| Write scaling | One leader | One machine cannot take the writes or hold the data | Shard key is near-permanent; cross-shard joins and transactions become slow and hard |
| Shard placement | Consistent hashing with virtual nodes | Range sharding when range scans by the key dominate | Range sharding creates hot spots |
| Caching | No cache, until a measured read hotspot exists. Then cache-aside with TTL, LRU eviction | Write-through when reads must be fresh and slower writes are fine. Write-back only when losing recent writes is acceptable | Stale reads, stampede, cold start (see pairings) |
| Static assets | CDN with content-hashed file names (`app.3f9a.js`), long cache lifetime | Changing content at a stable URL → short TTL or purge | n/a |
| Public API style | REST + JSON, versioned (`/v1/`) | Internal high-volume service-to-service calls → gRPC. Complex client screens that need many resources in one call → GraphQL | gRPC: schema and codegen, awkward in browsers. GraphQL: HTTP caching gets harder, query cost needs limits |
| List endpoints | Cursor pagination with a capped page size | Small, bounded, rarely changing lists → offset is fine | Offset gets slow deep in the list and skips or repeats items when rows are inserted |
| Server → client push | Server-sent events | Client also sends frequently on the same channel (chat, games, co-editing) → WebSockets. Low update rate and simplicity matters most → polling | WebSockets: connection registry, reconnect logic, sticky routing |
| Service communication | Async via queue when the caller does not need the result now | Caller needs the answer to continue → sync REST/gRPC with timeout | Sync chains: one slow service stalls the chain |
| Slow work in a request | Queue + workers; API replies at once | Work is fast and must finish before the reply | n/a |
| Multi-step change across services | Avoid it: keep the change inside one service and one DB transaction | Unavoidable → saga with a compensating step for each step | Intermediate states are visible; every step and compensation must be idempotent |
| Auth state | Server-side sessions (easy to revoke) | Many services must verify identity without a lookup → short-lived JWT + refresh token | JWT cannot be revoked before expiry |
| Third-party login | OpenID Connect (on top of OAuth 2.0) | n/a | n/a |
| Consistency under partition | Decide per data type, not per system | Money, inventory, uniqueness → CP (refuse rather than be wrong). Feeds, likes, counters → AP (answer, maybe stale, converge later) | CP: lower availability. AP: users see stale or conflicting data |

## Failure-mode pairings

Each mechanism brings a known failure. A design that uses the mechanism must show the countermeasure, or must state why the failure is acceptable.

| Mechanism | Failure it brings | Required countermeasure |
|---|---|---|
| Client retries, at-least-once queue delivery | Duplicate execution ("pay $50" twice) | Idempotency key checked server-side; idempotent handlers; dead-letter queue after N failures |
| Retries in general | Retry storm amplifies an outage | Retry only retryable errors (timeout, 503, never 4xx); exponential backoff with jitter; retry budget |
| Any remote call | Hangs forever, holds threads/connections | Timeout on every call; timeout shorter than the caller's own deadline |
| Sync call chain across services | One slow dependency stalls everything | Circuit breaker; fallback (stale cache, simpler response); move non-critical calls to async |
| Cache | Stale reads | TTL that matches how stale the data may be; on write, **delete** the key, do not update it |
| Cache, hot key | Stampede: key expires, many requests hit the DB at once | Single-flight lock for refill; random jitter on TTLs |
| Cache, restart | Cold start sends all reads to the DB | Warm-up, or DB capacity for cache-miss load, or gradual traffic ramp |
| Cache in front of exact data | Wrong balance or stock shown | Do not cache data that must be exact now; read it from the source of truth |
| Async replication | Read-your-writes violation: user saves, refreshes, sees old data | Read the user's own data from the leader for a short window after a write |
| Async replication + failover | Last writes lost when the leader dies | Accept and state the loss window, or use sync/semi-sync replication for that data |
| `hash(key) % N` placement | Adding one node remaps most keys (4 → 5 nodes moves ~80%) | Consistent hashing with virtual nodes |
| Sharding | Hot shard; cross-shard queries | Shard key that spreads load and keeps common queries on one shard; design queries around it |
| Concurrent update of one row (last ticket) | Lost update, overselling | Row lock, or optimistic version check (`UPDATE ... WHERE version = ?`) |
| DB write + publish event / update cache / call another system | Dual write: one side succeeds, the other fails, state diverges silently | Transactional outbox: write the event to an outbox table in the same DB transaction; a relay publishes it. Or change data capture. Consumers stay idempotent |
| Queue between producer and consumer | Unbounded queue hides overload until memory or disk runs out, and latency grows without limit | Bounded queue; backpressure (reject, 429, or slow the producer) when full; alert on queue depth and on age of the oldest message |
| Long-lived connections (WebSocket, SSE) | Sender and receiver sit on different servers; connections drop | Pub/sub between servers (Redis Pub/Sub, Kafka); connection registry; client reconnect with resume from last event ID |
| Public API | Breaking change breaks clients you do not control | Versioning; additive-only changes within a version; same error shape everywhere |
| List endpoint | Unbounded response | Pagination with a maximum page size |
| Rate limiter on many servers | Each server counts separately, limit becomes N × limit | Counters in a shared store; token bucket; return 429 with `Retry-After` |
| Schema or data-format change | Old and new code run at the same time during deploy; rollback breaks on new data | Expand/contract: add new (nullable) column or field → dual-write → backfill → switch reads → remove old in a later deploy. Each step must be safe to roll back |
| JWT | Stolen token stays valid until expiry | Short lifetime + refresh token; revocation list only if required |
| Authorization | Client-side checks are bypassed | Check permissions on the server on every request; least privilege for users and services |
| Secrets and passwords | Leaks through code, logs, or DB dump | Secrets manager, not code; passwords as slow salted hash (bcrypt, scrypt, Argon2); never log passwords, tokens, or personal data |
| Microservices | Cannot see where a request spends time | Distributed tracing with propagated trace IDs; structured logs collected in one place |
| Alerting | Noisy alerts get ignored | Alert on user-visible symptoms (error rate, latency, failing checkout), not on causes like CPU. Every alert must need an action |
| SLO without error budget | Reliability versus feature speed is argued by opinion | Error budget = 1 − SLO over a window. Budget left → ship. Budget spent → prioritize reliability work. Alert on burn rate, not on single failures |
| Single instance of anything (LB, DB leader, region, zone) | Single point of failure | Redundancy across availability zones; health checks that remove failed instances; tested failover |

## Numbers for estimation

Do the arithmetic before you draw boxes. Most "we need sharding" claims die here.

| Quantity | Value |
|---|---|
| 1M requests/day | ≈ 12 requests/s average |
| Peak vs average | Several times the average; size for the peak, measure the real ratio |
| Main memory reference | ~100 ns |
| SSD random read | ~100 µs |
| Disk seek (HDD) | ~10 ms (100,000× memory) |
| Round trip inside a data center | ~0.5 ms |
| Round trip across continents | ~150 ms |
| In-memory cache read over network | ~1 ms |
| 99.9% availability | ~8.8 h down/year, ~43 min/month |
| 99.99% availability | ~53 min down/year, ~4.3 min/month |

Latency: report p50 and p99, never only the average. The average hides the slow requests that users notice. Track the four golden signals: latency, traffic, errors, saturation.
