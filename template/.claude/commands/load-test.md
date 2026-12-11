---
description: "Adapt and run the k6 load test, verify data integrity, fix bottlenecks; capacity ladder at release"
---

# /load-test

`make load` runs `load/bench.sh`: an isolated stack (its own Compose project and volume, loopback port
`BENCH_PORT` from `harness.env`), so the dev stack and its data are never touched and every run starts from the same seed.

1. Adapt `load/smoke.js` to this API: exercise the main read and write endpoints in proportion to realistic use
   (e.g. 70% reads, 30% writes), with exact `check`s on status and response shape, and one scenario where many VUs
   write to the SAME record (race detector). In `mixed` and `contention`, one iteration is one request (pick it at
   random by weight), so the capacity ladder's rate is requests per second. If the spec states a data volume or a
   latency target, write
   `load/seed.mjs`: it seeds that volume through the API at `SEED_URL` and writes ids and tokens to the fixture file
   path it is given (`smoke.js` reads it from `FIXTURE`). Otherwise `setup()` creates the data.
2. Write `load/verify.sql`: one `\echo == <check name>` line before each query, and each query returns ONLY
   violating rows (sum of transactions ≠ balance, negative values, duplicates, counters ≠ recount, oversell).
   `bench.sh` fails if any row comes back.
3. `make load`. Read the summary: p95 latency, error rate, failed checks. Thresholds: the spec's, else p95 < 500ms,
   errors < 1%. Results land in `load/results/latest.json` and `load/results/latest-verify.txt` (committed).
4. If anything fails: check missing indexes (`EXPLAIN ANALYZE`), pool exhaustion (leaked clients, pool size),
   N+1 queries, missing locks, lock hold time on hot rows (`harness/rules/correctness.md`). Fix, rerun, compare.
   A 429 in a bench run means a limit the bench trips is not raised in `load/docker-compose.bench.yml`: raise it
   there. Never raise or disable a limit in `src/config.ts`, `.env.example` or `docker-compose.yml` to make a run
   pass (`scripts/limits-check.sh` fails on it); a run that only passes that way is a failed run.
5. Record results (before/after numbers) in docs/ARCHITECTURE.md "Performance" section.
6. **Capacity ladder** (at `/release`, and when the human asks; not per slice). Proves headroom over the expected
   peak, not only that the target passes.
   - Skip it, with one line in the "Performance" section saying why, only when the app has no contended resource
     (nothing like stock, seats, balances or a shared counter) and SPEC.md states no load.
   - Needs `LOAD_PEAK_RPS` in `harness.env` (SPEC.md §13 expected peak, set by `/spec-to-plan`). Empty: stop and ask
     the human for the expected peak. Never invent a number, and in auto mode don't ask `product-owner` to guess
     one: add a `docs/auto/BLOCKERS.md` entry asking for it and continue without the ladder.
   - `make load LADDER=1`: after the target run passes, runs 1x, 2x, 4x, 8x of the peak on two patterns, `mixed`
     (realistic mix) and `contention` (every client writing the same row), until a level fails (p95, error rate,
     checks, or k6 unable to keep the rate). Results: `load/results/ladder.json` and `ladder.txt` (committed).
   - Record in docs/ARCHITECTURE.md "Capacity": per pattern `held to Nx (R req/s)`, the level that failed first and
     **what failed first** (the threshold from ladder.txt plus the bottleneck you found: lock wait on which row, pool
     exhaustion, CPU, a slow query), and the date and commit.
   - Headroom under 2x on either pattern fails the ladder: fix the first bottleneck and rerun until both hold 2x.
     If it cannot be fixed in this step, say so in the review flag and log it in docs/DECISIONS.md tagged
     `safety-limit` for the human to accept.
7. Do not commit. Review flag: 🟡 SPOT-CHECK (p95, error rate, the `load/verify.sql` invariants and their result,
   and the ladder's held-to lines when it ran). End with the "Ready to commit" block, suggested message `perf: ...`.
