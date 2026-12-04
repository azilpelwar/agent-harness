# AGENTS.md

Instructions for any coding agent (Cursor, Claude Code, Codex) working in this repo.
Read this file fully before writing code. Rules in `harness/rules/` add detail per concern.

## Mission

Build what `SPEC.md` describes so that it:
1. Matches the spec's contract **exactly** (routes, methods, status codes, field names, error shapes).
2. Starts from a fresh clone with **only** `docker compose up`.
3. Holds up against malicious input and concurrent load.
4. Is documented well enough that a new developer understands it without reading code.

> **Project profile.** The Stack, Project structure and Commands sections below are this project's profile.
> Humans edit them per project (along with `/scaffold` and `scripts/check.sh`). Agents treat them as fixed.

When the spec is ambiguous: pick the most conventional REST behaviour, write the decision in
`docs/DECISIONS.md`, and move on. Never block on ambiguity.

## Stack (project profile — agents: do not substitute)

| Concern | Choice | Why |
|---|---|---|
| Runtime | Node.js 22 + TypeScript (strict) | |
| HTTP | Fastify 5 | built-in JSON-schema validation, pino logging, fast |
| Validation | zod + `fastify-type-provider-zod` | one schema = validation + types + docs |
| DB | PostgreSQL 16, `pg` driver, raw parameterized SQL | explicit transactions and row locks |
| Migrations | plain `.sql` files in `migrations/`, applied on startup by `src/db/migrate.ts` | zero manual steps |
| Auth | `@fastify/jwt`, passwords hashed with `node:crypto` scrypt | no native build deps |
| Hardening | `@fastify/helmet`, `@fastify/rate-limit`, `@fastify/cors` | |
| Tests | Vitest + `app.inject()` against a real Postgres | API clients hit HTTP, so tests do too |
| Load | k6 (`load/`) | |
| Lint/format | ESLint (typescript-eslint) + Prettier | |

## Project structure

```
src/
  app.ts            # buildApp(): registers plugins + routes, NO listen() — used by tests
  server.ts         # entry: migrate → buildApp → listen; graceful shutdown on SIGTERM
  config.ts         # env parsing with zod; every var has a safe non-secret default
  db/pool.ts        # single pg Pool; withTransaction(fn) helper
  db/migrate.ts     # applies migrations/*.sql in order, guarded by pg_advisory_lock
  plugins/          # auth, error-handler, rate-limit, request-id
  modules/<name>/   # routes.ts, schema.ts, service.ts, repo.ts  (one folder per resource)
  lib/errors.ts     # AppError + error codes
migrations/         # 001_init.sql, 002_..., additive only
test/               # <module>.test.ts, helpers/ (app factory, db reset, auth helper)
load/               # k6 scripts
docs/               # API.md, ARCHITECTURE.md, DECISIONS.md, PLAN.md
```

Layering: `routes` (HTTP + schemas) → `service` (business rules, transactions) → `repo` (SQL only).
Routes never contain SQL. Repos never know about HTTP.

## Commands

| Task | Command |
|---|---|
| Start everything | `docker compose up --build` |
| Start DB only (for local tests) | `docker compose up -d db` |
| Tests | `npm test` |
| Lint / typecheck | `npm run lint` / `npm run typecheck` |
| All checks | `make check` |
| Load test | `make load` |
| Fresh-clone proof | `make fresh-clone` |

## Definition of done (every slice, every change)

- [ ] `make check` passes (lint + typecheck + tests).
- [ ] New/changed endpoints have tests: happy path, validation error, auth error, not-found, ownership violation.
- [ ] `docs/API.md` matches the code. `CHANGELOG.md` updated if behaviour changed.
- [ ] No secrets, no TODOs that hide missing behaviour.
- [ ] Not committed by you: reply with the "Ready to commit" block from `harness/rules/00-core.md`, with a
      suggested message `feat(<module>): ...` / `fix(...)` / `docs: ...`. The human reviews and commits.
- [ ] Before a release only: `make fresh-clone` passes.

## Non-negotiables

- Every SQL query is parameterized (`$1, $2`). Never interpolate input into SQL.
- Every resource read/write checks ownership (`WHERE id = $1 AND user_id = $2`). Return 404, not 403, for other users' resources.
- Every multi-step write runs in `withTransaction`. Balance/counter/stock changes use `SELECT ... FOR UPDATE` or an atomic `UPDATE ... SET x = x + $1`.
- Every input is validated by a zod schema. Unknown fields are stripped.
- Errors use one shape (see `harness/rules/api-contract.md`). Never leak stack traces or SQL errors.
- Migrations are additive after the first commit: new files only, never edit an applied migration.

## Working style

- Small slices: one resource or one behaviour at a time, tests included, then stop and say it is ready to commit.
- Never run `git commit`, `git push` or `git add`; the human commits after reviewing each step.
- Run the checks yourself; do not ask the human to verify things you can verify.
- If you make the same mistake twice, say so — the human will add a rule.

## Rules — read before working on that concern

| File | Read when |
|---|---|
| `harness/rules/00-core.md` | Always |
| `harness/rules/api-contract.md` | Adding or changing any endpoint, error handling, docs/API.md |
| `harness/rules/security.md` | Any route, auth, input handling or SQL |
| `harness/rules/correctness.md` | Writes, transactions, migrations, anything shared under concurrency |
| `harness/rules/testing.md` | Writing or fixing tests |
| `harness/rules/docs.md` | README, docs/, CHANGELOG |

## Workflows

Step-by-step workflows live in `.claude/commands/<name>.md`:
`spec-to-plan` → `scaffold` → `slice <name>` (repeat) → `change-request` (when a new requirement arrives)
→ `edge-cases` → `security-review` → `load-test` → `docs` → `ship`. Plus `intervention` to log human step-ins.

- Claude Code: run them as slash commands (`/slice auth`).
- Codex or any agent without these commands: when the human says "run the slice workflow for auth",
  open `.claude/commands/slice.md` and follow it exactly, treating `$ARGUMENTS` as "auth".
- No stop hook outside Claude Code: run `make check` yourself before saying a task is done.
