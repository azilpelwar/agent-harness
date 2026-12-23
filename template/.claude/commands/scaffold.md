---
description: "Create the runnable app skeleton (API, plus the web UI if docs/SCREENS.md exists) with docker compose, migrations, health check, tests"
---

# /scaffold

Create the runnable skeleton described in AGENTS.md. No business endpoints yet — only the health route.
Ports and the health route come from `harness.env` (`APP_PORT`, `HEALTH_PATH`, `HEALTH_BODY`, `WEB_PORT`, `DB_DEV_PORT`),
which `/spec-to-plan` set from SPEC.md. Below, `3000`, `/health`, `8080` and `55432` mean those values: write the real ones.
Write all code now; do not copy from elsewhere (except the design-system files from `harness/design/`, step 13).

**Capabilities first.** Read the `CAP_*` values in `harness.env` (set by `/spec-to-plan`) and build only what is on:
- `CAP_API=no` (frontend-only): skip the server parts of steps 3–9 (no `src/`, no app container). Keep a root
  `package.json` for tooling (`lint`, `typecheck`, `format`, `format:check`, and `test` = `vitest run
  --passWithNoTests`), and let the web container answer `HEALTH_PATH` with `HEALTH_BODY` (an nginx `location`).
- `CAP_DB=none`: skip steps 4 and 7, the `db` service, `docker-compose.dev.yml` and `docker/db-init.sql`; vitest has
  no global setup; the health route returns `HEALTH_BODY` without a database call.
- `CAP_LLM=yes` (`harness/rules/llm.md`): `src/llm/` with the adapter interface, the live and recorded
  implementations switched by `LLM_MODE` (default `recorded` in tests), `test/fixtures/llm/`, `test/evals/`, and
  scripts `eval` and `llm:record`. The key's env var goes in `.env.example`, never a value.
- `CAP_MEDIA≠none` (`harness/rules/media.md`): `src/storage/` interface with a local-volume adapter (a named volume
  in compose), `test/fixtures/media/` with tiny samples, and `ffmpeg`/`ffprobe` in the image if audio or video is on.
- `CAP_MEDIA` includes `camera`/`microphone`: `web/src/core/` for the framework-free real-time logic (with a
  synthetic-input unit test), a capture hook that requests on user action, maps each error to its message and stops
  every track on unmount and `visibilitychange` (`screen`: a `getDisplayMedia` hook that also handles the user
  stopping the share from the browser bar); Playwright launches Chromium with the fake-device flags and a small
  recorded fixture from `test/fixtures/media/` (`harness/rules/media.md`).
- `CAP_LLM=yes` or `CAP_ML≠none`: `evals/ground-truth/README.md` (what the human puts there), `evals/run.ts`,
  `evals/results/`, an `eval` script, and an empty `docs/EVALS.md` table (`harness/rules/evals.md`). `CAP_ML=browser`:
  model and WASM files served from `web/public/models/` with hashed names and long cache headers, plus the CSP preset
  in `harness/rules/security.md`.
- `CAP_JOBS=yes`: `src/worker.ts` (same image, own compose service `worker`, graceful shutdown) and an in-process
  runner for tests.
- `CAP_REALTIME=push`: the websocket/SSE plugin registered in `buildApp()` behind the same auth.
- `CAP_REALTIME=media`: the media server as a compose service (dev config, loopback ports), an `agent` service for
  the agent worker (AGENTS.md "Agent worker runtime"), a join-token route in the API, and a health check per
  service from SPEC.md §16 Additional services.
- `CAP_METERING≠none`: `src/metering/` (`harness/rules/llm.md` "Metering"): usage table migration, price table in
  config, the `meter()` wrapper and cap checks, with tests for 80%, 100% and the period reset.
- `CAP_AUTH=external`: `src/plugins/auth.ts` verifying provider tokens via JWKS, a test JWKS and token helper in
  `test/helpers/`, the provider webhook route, and the provider's env var names in `.env.example`.
- `UI_DESIGN=custom`: apply SPEC.md §7b to `web/src/styles/tokens.css` and `tailwind.preset.cjs` only
  (`harness/rules/design-system.md` "Custom design").
- `CAP_DEPLOY=yes` (`harness/rules/operations.md`): `migrations/001_init.sql` starts with `SET LOCAL lock_timeout = '5s';`
  and `SET LOCAL statement_timeout = '60s';`; `GET <LIVENESS_PATH>` (no database call) beside the readiness route
  `HEALTH_PATH`, which answers 503 with the error shape when `SELECT 1` fails; `test/health.test.ts` covers both,
  including readiness against an unreachable database; Fastify `requestIdHeader` / `genReqId` with the id echoed in
  a response header; `test/helpers/migrate.ts` (`migrateTo(client, '<file>.sql')` applies migrations up to and
  including that file, for old-data tests); and `docs/OPERATIONS.md` with the sections Backups, Migrations, Logs,
  Health, Alerts (from SPEC.md §16; a missing alerts answer goes to the open questions).
- `CAP_UI=yes`: the Web UI section below (`docs/SCREENS.md` exists exactly when it is yes).

## Create
1. `package.json` (type: module) with scripts: `dev`, `build` (tsc), `start` (node dist/server.js),
   `test` (vitest run), `prepare` (the pre-push hook, step 11b), `lint`, `typecheck` (tsc --noEmit), `format` (prettier --write .), `format:check`
   (prettier --check .; `make check` and the Stop hook run it). Install the stack from AGENTS.md.
2. `tsconfig.json` (strict, NodeNext, outDir dist), ESLint flat config (ignores `web/` and `harness/`, which are
   not part of the API build), Prettier config plus a `.prettierignore` (dist, coverage, `.harness/`, `harness/`,
   `.claude/`, `docs/`, `*.md`, lockfiles, `web/` if it gets its own Prettier), `vitest.config.ts`
   (globalSetup runs migrations on `app_test`, `fileParallelism: false`; `DATABASE_URL` defaults to
   `TEST_DATABASE_URL` or `postgres://app:app@localhost:<DB_DEV_PORT>/app_test`). Two more lines in it:
   `exclude` adds `test/workload/**` unless `process.env.WORKLOAD === '1'` (the random workload runs only through
   `make workload` and full-scope checks), and when `STRYKER_MUTATOR_WORKER` is set (mutation testing) the test
   database is `app_test_w<that number>`, which globalSetup creates if missing and migrates.
3. `src/config.ts` — zod-parsed env with defaults: `PORT=3000`, `DATABASE_URL=postgres://app:app@db:5432/app`,
   `JWT_SECRET=dev-only-change-me`, `DB_POOL_MAX=20`, `LOG_LEVEL=info`, `RATE_LIMIT_MAX=300` (per minute: per IP
   for anonymous requests, per user for authenticated ones), `RATE_LIMIT_AUTH_MAX=10` (per minute per IP on auth
   routes), `TRUST_PROXY=false`. Later slices add one env var per timer the spec defines (hold TTLs, retry backoff,
   sweep intervals; `harness/rules/correctness.md`) and per cap (`harness/rules/abuse.md`).
4. `src/db/pool.ts` (Pool + `withTransaction`, statement_timeout 5s), `src/db/migrate.ts`
   (creates `schema_migrations`, takes `pg_advisory_lock`, applies `migrations/*.sql` in order, each in a transaction).
5. `src/app.ts` `buildApp()`: Fastify `trustProxy` from `TRUST_PROXY` (off: the socket address is the client IP),
   zod type provider, helmet, cors, rate-limit (global, `max: RATE_LIMIT_MAX`, a `keyGenerator` that returns
   `user:<id>` for a request with a valid token and `ip:<request.ip>` otherwise; auth routes get
   `RATE_LIMIT_AUTH_MAX` per IP; `harness/rules/security.md` "Abuse"), request-id, pino with `redact`
   for authorization/password fields, global error handler (shape from api-contract rule), 404 handler, `GET <HEALTH_PATH>`
   that runs `SELECT 1` and returns exactly `HEALTH_BODY` with `application/json` (`make fresh-clone` checks it byte for byte).
6. `src/server.ts`: run migrations → build app → listen on `0.0.0.0:PORT`; SIGTERM/SIGINT → close app, end pool.
7. `migrations/001_init.sql`: `CREATE EXTENSION IF NOT EXISTS pgcrypto;` only (tables come per slice).
8. `Dockerfile`: multi-stage, `node:<Node.js major from the docs/PLAN.md Versions table>-alpine`, `npm ci`, build, run as non-root `node` user, `CMD ["node","dist/server.js"]`.
9. `docker-compose.yml`:
   - `db`: `postgres:<major from the Versions table>-alpine`, env `POSTGRES_USER/PASSWORD/DB=app`, healthcheck `pg_isready -U app`,
     named volume, init script `docker/db-init.sql` creating databases `app_test` and `app_verify` (the background
     full verify's own database, `scripts/verify-full.sh`), **no host port** (a reviewer's
     machine may already run Postgres on 5432).
   - `app`: build `.`, ports `3000:3000`, env with the committed defaults above,
     `depends_on: db: condition: service_healthy`, healthcheck hitting the health route, `restart: unless-stopped`.
   - `docker-compose.dev.yml` (local tests only): publishes `db` on `127.0.0.1:<DB_DEV_PORT>:5432`. The Makefile
     always uses both files for local work; a fresh clone uses `docker-compose.yml` alone.
10. `.dockerignore` (node_modules, dist, .git, .harness), `.env.example` documenting every variable.
11. `test/health.test.ts` + `test/helpers/` (app factory, db reset, a way to build the app with overridden config).
    `test/rate-limit.test.ts` (with a low `RATE_LIMIT_MAX` in the test app): anonymous requests get 429 after the
    limit; with `TRUST_PROXY=false`, requests with different `X-Forwarded-For` values share one bucket; with it
    on, they get separate buckets. Auth slices add the per-user and auth-route cases. `./scripts/limits-check.sh`
    passes (it is part of `make check`).
11a. Pin the Node.js major from the Versions table in `.nvmrc` (CI reads it) and in `engines.node` in
    `package.json` (`>=<major>`). `@types/node` uses the same major. Install every package at the version its
    Versions row says; a package missing from the table gets a row first (`harness/rules/versions.md`).
11b. CI: copy `harness/templates/github/workflows/ci.yml` and `weekly.yml` to `.github/workflows/`, and
    `harness/templates/github/dependabot.yml` to `.github/dependabot.yml` (drop its `/web` entry if there is no UI).
    No UI: delete the `e2e` job from `ci.yml` (it needs `docker-compose.e2e.yml`). The default branch is not `main`:
    put its name in `ci.yml` under `push: branches:`. Changing a workflow later: `harness/rules/ci.md`.
    Pre-push hook: `.githooks/pre-push` is already installed with the harness; the root `package.json` turns it on with
    `"prepare": "git config core.hooksPath .githooks || true"`. Keep `|| true`: `npm ci` in the Docker image also runs
    `prepare`, and that image has no git. Run `npm install` once and check `git config core.hooksPath`.
    Deploy workflows are project-specific: write them only if SPEC.md asks for deployment, and make each one skip
    with a message when its secrets are not set, so a fresh fork stays green.
11c. `CAP_API=yes` and `CAP_DB=postgres`: `load/verify.sql` with only its header comment (one `\echo == <name>`
    line before each query; each query returns only violating rows; slices add them), and dev dependencies
    `@stryker-mutator/core` and `@stryker-mutator/vitest-runner` (rows added to the Versions table first, looked
    up now) for `make mutation`. The random workload itself (`test/workload/`) arrives with the first slice that
    adds a write endpoint (`/slice` step 2).

## Web UI — only if `CAP_UI=yes` (`docs/SCREENS.md` exists)
If `docs/SCREENS.md` does not exist, skip this section entirely: the project is API-only.
Otherwise read `harness/rules/ui.md` and the Frontend profile in AGENTS.md, then create `web/` as its own package:

12. `web/package.json` (type: module) with scripts: `dev` (vite), `build` (tsc -b && vite build), `preview`,
    `lint`, `typecheck` (tsc --noEmit), `test` (vitest run), `e2e` (playwright test). Install the Frontend profile.
    The root `format` / `format:check` scripts cover `web/` too (one Prettier config for the repo).
13. Vite + React + TypeScript (strict) + Tailwind 4 (`tailwindcss@^4` with `@tailwindcss/vite` in `vite.config.ts`, plus
    `@tailwindcss/forms`). Install current versions (`npm install <pkg>@latest`), never older majors. `vite.config.ts` proxies `/api` →
    `http://localhost:3000` (rewriting away the `/api` prefix) so the browser never needs CORS, and maps the
    `@/` alias to `src/`. Vitest with jsdom + Testing Library setup.
    **Design system** (read `harness/rules/design-system.md`): copy, do not rewrite,
    `harness/design/tokens.css` → `web/src/styles/tokens.css`, `harness/design/tailwind.preset.cjs` →
    `web/tailwind.preset.cjs`, `harness/design/tokens.ts` → `web/src/design/tokens.ts`,
    `harness/design/components/*` → `web/src/components/ui/`. `web/src/index.css` is exactly:
    `@import 'tailwindcss';` `@import './styles/tokens.css';` `@config '../tailwind.preset.cjs';`
    `@plugin '@tailwindcss/forms';` (one per line; no `tailwind.config.*` or PostCSS config needed).
    `main.tsx` imports `@fontsource/inter/400.css`, `@fontsource/inter/500.css` and `./index.css`, and calls
    `watchSystemTheme()` from `src/design/tokens.ts` once (light and dark follow the system live; skip it and the
    toggle only when `UI_THEMES=light`).
    `web/index.html` gets the no-flash theme script from the rule's "App shell" section.
14. `web/src/`: `main.tsx`, `router.tsx` (one route per screen, plus a not-found route), `api/client.ts` and
    `api/types.ts` (see ui.md), a `QueryClientProvider` and the kit's `ToastProvider`, the kit's `ErrorPage` as the router's error element, the app shell built from the kit's `AppShell` (brand
    with the app's name from SPEC.md, nav from docs/SCREENS.md, logout as a ghost button), and a placeholder
    `pages/Home.tsx` in a `PageShell` that calls `GET /health` through the client and shows the result with
    the kit's loading, error and success patterns.
15. `web/src/pages/Home.test.tsx`: loading, error and success states with the client mocked.
16. Playwright: `web/playwright.config.ts` with two `webServer`s it starts itself, the API (`npm run dev` in the
    repo root, `PORT=$E2E_API_PORT`, `DATABASE_URL=process.env.E2E_DATABASE_URL ??
    postgres://app:app@localhost:<DB_DEV_PORT>/app_e2e`) and the web
    dev server (`vite --port $E2E_WEB_PORT --strictPort`, its `/api` proxy pointed at `E2E_API_PORT`), ports read from
    `process.env` with the `harness.env` values as defaults (3100 / 5174), **`reuseExistingServer: false`** (a
    leftover server would serve old code or the wrong database; `scripts/e2e-ports.sh` clears or reports one before
    each run), `workers: Number(process.env.E2E_WORKERS ?? 1)`, chromium only: a `chromium` project
    (`testIgnore: ['visual/**']`, `fullyParallel: true` so CI can shard one spec file across jobs) and, only when
    `process.env.PW_PINNED_IMAGE === '1' || process.env.VISUAL === '1'`, a `visual` project (`testDir: './e2e/visual'`,
    `snapshotPathTemplate: '{testDir}/../__screenshots__/{platform}/{arg}{ext}'`, `retries: 0`). Without pixel specs
    the `visual` project simply finds nothing. Add `app_e2e` and `app_verify_e2e` to `docker/db-init.sql`.
    `web/e2e/helpers/layout.ts`: `expectNoOverflow(page)`, which asserts
    `document.documentElement.scrollWidth <= clientWidth` and lists the widest offending elements in the failure
    message, and `VIEWPORTS` (default `[{ width: 375, height: 800 }, { width: 1280, height: 800 }]`; use the
    viewports SPEC.md names instead, if it names any). Every screen spec runs it at each viewport. Same file:
    `snap(page, name)`, which writes `../.harness/screenshots/<name>.png` only when `process.env.SCREENSHOTS === '1'`
    and otherwise does nothing (review screenshots are opt-in and never committed: `harness/rules/ui.md`).
    `web/e2e/home.spec.ts`: home page loads, shows "ok" from /health, axe scan has no serious/critical violations,
    `expectNoOverflow` at every viewport, `snap(page, 'home')`.
    `web/e2e/theme.spec.ts` (unless `UI_THEMES=light`): with `colorScheme: 'dark'` the page loads dark
    (`html[data-theme="dark"]`), with `'light'` and with `'no-preference'` it loads light; `page.emulateMedia`
    switching the scheme while open re-themes the page; the toggle switches theme, the choice survives a reload, and
    toggling back to the system's theme follows the system again; axe passes in both themes.
17. `web/Dockerfile`: multi-stage, build with the same `node:<major>-alpine`, serve `dist/` with `nginx:alpine`.
    `web/nginx.conf`: SPA fallback (`try_files $uri /index.html`) and `location /api/ { proxy_pass http://app:3000/; }`.
18. `docker-compose.yml`: add `web` (build `./web`, ports `8080:80`, `depends_on: app: condition: service_healthy`).
    The API stays on 3000 for API clients; people use the UI on 8080.
19. `web/.dockerignore`. Install the browser once: `npx --prefix web playwright install chromium`.
19b. Pinned e2e image (the one CI and `make visual` / `make e2e-docker` use): copy
    `harness/templates/e2e/docker-compose.e2e.yml` to the repo root and `harness/templates/e2e/e2e-run.sh` to
    `docker/e2e-run.sh` (executable). Set the image to `mcr.microsoft.com/playwright:v<@playwright/test version in
    web/package-lock.json>-noble` and Postgres to the same image as `docker-compose.yml` (drop `db` when
    `CAP_DB=none`). The e2e API reads `E2E_DATABASE_URL` (already in the config above), so it reaches `db` by name.

## Verify — do not finish until all pass
- `npm run lint && npm run typecheck && npm test`
- `docker compose up -d --build` then `curl -fsS localhost:<APP_PORT><HEALTH_PATH>` returns `HEALTH_BODY`, then
  `docker compose down`. Then `make fresh-clone` (after the human commits) passes.
- If `web/` was created: `make check` (includes web lint, typecheck, component tests and e2e), and with the
  stack up, `curl -fsS localhost:8080/` returns the page and `curl -fsS localhost:8080/api/health` returns ok.
  The "What to test yourself" UI line is: open http://localhost:8080, expect the app shell and "API: ok",
  toggle the theme (light/dark both readable, no flash on reload). Check it once with
  `SCREENSHOTS=1 npx --prefix web playwright test e2e/home.spec.ts` and give the local path (not committed).
- Do not commit. Review flag: 🟢 GLANCE AND APPROVE (only `docker-compose.yml` ports/env and `.env.example` deserve a look).
  End with the "Ready to commit" block, suggested message `chore: scaffold app skeleton`.
