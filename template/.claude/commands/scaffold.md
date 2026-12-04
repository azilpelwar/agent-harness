---
description: "Create the runnable app skeleton with docker compose, migrations, health check, tests"
---

# /scaffold

Create the runnable skeleton described in AGENTS.md. No business endpoints yet — only `GET /health`.
Write all code now; do not copy from elsewhere.

## Create
1. `package.json` (type: module) with scripts: `dev`, `build` (tsc), `start` (node dist/server.js),
   `test` (vitest run), `lint`, `typecheck` (tsc --noEmit), `format`. Install the stack from AGENTS.md.
2. `tsconfig.json` (strict, NodeNext, outDir dist), ESLint flat config, Prettier config, `vitest.config.ts`
   (globalSetup runs migrations on `app_test`, `fileParallelism: false`).
3. `src/config.ts` — zod-parsed env with defaults: `PORT=3000`, `DATABASE_URL=postgres://app:app@db:5432/app`,
   `JWT_SECRET=dev-only-change-me`, `DB_POOL_MAX=20`, `LOG_LEVEL=info`, `RATE_LIMIT_MAX=300`.
4. `src/db/pool.ts` (Pool + `withTransaction`, statement_timeout 5s), `src/db/migrate.ts`
   (creates `schema_migrations`, takes `pg_advisory_lock`, applies `migrations/*.sql` in order, each in a transaction).
5. `src/app.ts` `buildApp()`: zod type provider, helmet, cors, rate-limit, request-id, pino with `redact`
   for authorization/password fields, global error handler (shape from api-contract rule), 404 handler, `GET /health`
   that runs `SELECT 1` and returns `{ "status": "ok" }`.
6. `src/server.ts`: run migrations → build app → listen on `0.0.0.0:PORT`; SIGTERM/SIGINT → close app, end pool.
7. `migrations/001_init.sql`: `CREATE EXTENSION IF NOT EXISTS pgcrypto;` only (tables come per slice).
8. `Dockerfile`: multi-stage, `node:22-alpine`, `npm ci`, build, run as non-root `node` user, `CMD ["node","dist/server.js"]`.
9. `docker-compose.yml`:
   - `db`: `postgres:16-alpine`, env `POSTGRES_USER/PASSWORD/DB=app`, healthcheck `pg_isready -U app`,
     named volume, init script `docker/db-init.sql` creating database `app_test`, port `5432:5432`.
   - `app`: build `.`, ports `3000:3000`, env with the committed defaults above,
     `depends_on: db: condition: service_healthy`, healthcheck hitting `/health`, `restart: unless-stopped`.
10. `.dockerignore` (node_modules, dist, .git, chat-logs), `.env.example` documenting every variable.
11. `test/health.test.ts` + `test/helpers/` (app factory, db reset).

## Verify — do not finish until all pass
- `npm run lint && npm run typecheck && npm test`
- `docker compose up -d --build` then `curl -fsS localhost:3000/health` returns ok, then `docker compose down`.
- Do not commit. End with the "Ready to commit" block, suggested message `chore: scaffold app skeleton`.
