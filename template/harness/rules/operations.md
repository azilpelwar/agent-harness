---
description: Running the app in production — backups and restore drills, migrations on live data, logs, health, alerts. Only when CAP_DEPLOY=yes.
globs: migrations/**,src/plugins/**,src/server.ts,src/app.ts,scripts/backup*.sh,scripts/restore.sh,docs/OPERATIONS.md
alwaysApply: false
---

# Operations (only when `CAP_DEPLOY=yes`: SPEC.md §16 names a deployment)

Tests prove the code is right on a fresh database. Production adds old data, live traffic and failures nobody is
watching. The agent prepares config, scripts and `docs/OPERATIONS.md`; it never deploys, never runs anything against
a production database, and never restores over live data (`harness/rules/security.md` "Deployment").

**Checks.** `scripts/ops-check.sh` runs inside `make check` (static, under a second) and with `--release` at
`/release`. `make backup-drill` runs at `/release` and on request (under a minute). Each rule below names its check.

## Backups (`CAP_DB=postgres`)
- `scripts/backup.sh [url]` writes a `pg_dump` custom-format file; `scripts/restore.sh <dump> <url>` restores into
  an empty database only. `docs/OPERATIONS.md` "Backups" says how often the host or the human runs them, where they
  are kept, and for how long (SPEC.md §16, else an open question).
- **A backup that was never restored does not count.** `make backup-drill` backs up the test database after a
  workload run, restores it into a scratch database, compares every table's row count and runs `load/verify.sql`
  on the copy. It appends its result to `docs/OPERATIONS.md` "Restore drills".

## Migrations on live data (`CAP_DB=postgres`; checked by `ops-check.sh`)
- Every migration starts with `SET LOCAL lock_timeout = '5s';` and `SET LOCAL statement_timeout = '<n>s';`.
- Destructive changes (drop, rename, column type change) use expand and contract: release N adds the new shape and
  stops reading the old one; a later release drops it, in a migration headed `-- contract: <tag of release N>`.
- Each migration after the first has a test that migrates to the one before it, inserts rows in the old shape,
  applies it and checks those rows still read and update (`test/helpers/migrate.ts`, written by `/scaffold`).

## Logs (checked: no `console.*` in `src/`)
- JSON lines through Fastify's logger (`request.log` in handlers, `app.log` elsewhere). One request id per request
  (`requestIdHeader` and `genReqId`), returned in a response header and on every line the request writes.
- No secrets or personal data: pino `redact` covers auth headers, cookies, passwords, tokens and the personal fields
  SPEC.md §12b lists. `/security-audit` scans the real log output.
- Each error is logged once, with context (request id, route, user id, error code), by the error handler.
  Services throw; they do not log and rethrow.

## Health (checked: `LIVENESS_PATH` in `src/` and `test/`)
- Liveness `LIVENESS_PATH` (default `/livez`): the process answers, no dependency calls.
- Readiness `HEALTH_PATH`: returns exactly `HEALTH_BODY` only when the database answers; otherwise 503 with the
  error shape. A test points the app at an unreachable database and expects 503. The compose healthcheck and the
  host's readiness probe use `HEALTH_PATH`; the host's liveness probe uses `LIVENESS_PATH`.

## Alerts (checked at `/release`: SPEC.md §16 has an `Alerts:` line)
- SPEC.md §16 names where errors and downtime are reported (an error tracker, an uptime check, an email). No answer
  is an open question for the human in `/spec-to-plan`, never a choice the agent makes.
- `docs/OPERATIONS.md` "Alerts" says what triggers each alert and who receives it. Accounts, keys and dashboards
  are the human's steps, listed there and in `.env.example` (placeholders only).
