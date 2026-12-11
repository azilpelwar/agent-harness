---
description: Correctness under concurrency and load — transactions, locks, idempotency, pooling
globs: src/modules/**,src/db/**,migrations/**
alwaysApply: false
---

# Correctness under load

Load tests send many requests at once. Code that works one-at-a-time can corrupt data in parallel.

## Race conditions (read-modify-write)
Bad: `SELECT balance` → compute in JS → `UPDATE balance = <new>` — two requests overwrite each other.
- **Counters with a limit (stock, seats, balance, quota) use the atomic conditional UPDATE. It is the default, not
  one option of two:** `UPDATE accounts SET balance = balance - $1 WHERE id = $2 AND balance >= $1 RETURNING *`
  (0 rows → 422). The check and the write are one statement, so the row is locked only for that statement.
- `SELECT ... FOR UPDATE` inside `withTransaction` only when the decision needs more than one row or a rule one
  `WHERE` can't express. Log why in docs/DECISIONS.md.
- When locking multiple rows (e.g. transfers), lock in a consistent order (sort ids) to avoid deadlocks.

## Lock hold time (hot rows)
Every request for the same event, product or account queues on the same row. Throughput on that row is
1 / (time the lock is held), so the work done while holding it decides the capacity of the whole feature.
- **Fast path first.** Try the atomic UPDATE. Slow or rare work (expiring stale holds, applying promotions,
  cleanup, recounts) runs only when the fast path fails (0 rows), then the fast path is retried once. Never on
  every request.
- **Count the statements** executed between taking a contended row's lock and commit (the UPDATE that takes it
  counts as one). More than three needs a docs/DECISIONS.md entry saying why. No network calls, model calls,
  password hashing or file I/O while the lock is held: do them before the transaction or after commit (outbox).
- Test: wrap the transaction's `client.query` in a counter in the concurrency test and assert the count on the
  fast path (`expect(statementsWhileLocked).toBeLessThanOrEqual(3)`), plus a test that the slow path runs only when
  the fast path finds nothing.

## Transactions
- Any operation that writes more than one row/table uses `withTransaction(async (client) => ...)`.
- Use the transaction's `client`, never the pool, inside the callback.
- Release clients always (`finally`). A leaked client = pool exhaustion under load.

## Constraints in the DB, not only in code
- `UNIQUE` for things that must be unique (email, idempotency key). Handle 23505 → 409.
- `CHECK (amount > 0)`, `CHECK (balance >= 0)` where the domain requires it.
- `NOT NULL` by default. Foreign keys with explicit `ON DELETE` behaviour.
- Index every foreign key and every column used in WHERE/ORDER BY of list endpoints.

## Idempotency
- If the spec mentions retries or `Idempotency-Key`: store key + user + response in a table with a UNIQUE
  constraint; replay the stored response on repeat. Insert the key inside the same transaction as the write.

## Timers are configuration
- Every duration the spec defines (hold or reservation TTL, retry backoff, token expiry, sweep interval) is an env
  var with the spec's value as default, read through `src/config.ts`. Tests use an injectable clock; `/redteam` and
  e2e runs start the app with short values (e.g. a 5 s hold) so expiry and retries can be observed black-box.
- Background sweepers can be disabled by env for deterministic tests, and the request path never relies on the
  sweeper having run (check expiry in the same statement that acts on the row). Expiring stale rows on the request
  path happens only when the fast path fails ("Lock hold time").

## Pool and server
- One `pg.Pool` (checked: `rule-checks.sh one-pool`), `max` from env (default 20). Statement timeout (e.g. 5s) to stop runaway queries.
- Graceful shutdown: on SIGTERM close Fastify, then the pool.
- No in-memory state for anything shared (counters, sessions, caches) — it breaks with concurrency and restarts.

## Invariants (`load/verify.sql`)
- Every rule that must always hold for stored data (no oversell, no negative balance, totals equal their parts,
  at most one active hold per seat, counters equal a recount) is a query in `load/verify.sql` that returns only the
  rows breaking it. The slice that adds the write adds the query. The random workload (`harness/rules/testing.md`),
  `make load`, `/redteam` and the restore drill (`harness/rules/operations.md`) all run it.

## Tests
- For every write that changes a shared value, add a concurrency test: fire 20–50 parallel requests with
  `Promise.all` and assert the final state is exact (no lost updates, no negative balance).
