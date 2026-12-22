---
description: Testing rules — what every endpoint needs, how tests are structured
globs: test/**,src/**
alwaysApply: false
---

# Testing

Tests are how the agent checks its own work. No tests = the human has to check by hand = slow.

## Setup
- Vitest. Tests build the app with `buildApp()` and call `app.inject()` — no network port.
- Real Postgres (compose `db` service), separate database `app_test`. Migrations run once in global setup.
- Reset data between test files with `TRUNCATE ... RESTART IDENTITY CASCADE` — not between every test
  if it slows the suite; tests must create their own data and not depend on order.
- Helpers in `test/helpers/`: `createUser()` → returns `{ user, token }`, `authHeader(token)`.

## Every endpoint gets at least
1. Happy path — status code AND exact response shape (field names, types).
2. Validation — missing field, wrong type, out-of-range value → 400 with the error shape.
3. Auth — no token / bad token → 401.
4. Ownership — another user's resource → 404.
5. Not found — random valid UUID → 404; malformed id → 400.
Plus, where relevant: duplicates (409), business rule violation (422), pagination bounds, concurrency (see correctness rule).

## Style
- One `describe` per endpoint: `describe('POST /accounts', ...)`.
- Test names state behaviour: `it('returns 404 when account belongs to another user')`.
- Assert on the contract, not on internals. Don't mock the DB (checked: `rule-checks.sh no-db-mock`).
- A failing test is information: fix the code, not the test — unless the test contradicts SPEC.md.

## The human's tests
- `test/human/` holds tests the human wrote. Never edit or delete them (settings deny it). If one fails, the code is
  wrong or the spec reading is: fix the code, or stop and ask.
- `make check` fails on `.only` / `.skip` anywhere in tests.

## Tests that can fail (mutation testing; `make mutation`, at `/release` and on request: 10–40 min)
The same agent writes the code and its tests, so a test can pass for the wrong reason. `make mutation`
(`scripts/mutation.sh`, StrykerJS) changes the code of every module a 🔴 story card writes (auth, money, stock,
holds, ownership) and reruns its tests. Each surviving mutant is killed by a new or stronger test, or marked on the
line above with `// Stryker disable next-line <Mutator>: <why it behaves exactly like the original>`. `/release`
fails on any unexplained survivor; `docs/MUTATION.md` holds the score and the list. Never in a step's gate.

## Random workload (`make workload`)
Example-based tests reach the states the agent thought of. `test/workload/` runs a seeded random sequence of valid
API actions (`WORKLOAD_STEPS`, default 1,000; mixed users, about one tick in five a parallel group), then every
check in `load/verify.sql`, and fails on a 5xx, an action's own assertion or any violating row.
- **Runs:** a short run (`WORKLOAD_SHORT_STEPS`) in every full-scope `make check` (milestones, full verify, CI); the
  full run at `/release` and on request. Applies when `CAP_API=yes` and `CAP_DB=postgres`.
- **Each slice that adds a write endpoint** (checked: `rule-checks.sh workload-coverage`) adds `test/workload/actions/<module>.ts` (valid requests only, every
  random choice in `prepare`, the async part accepts only the statuses SPEC.md allows) and its invariants to
  `load/verify.sql` (one `\echo == <name>` line, then a query returning only violating rows).
- **A failure prints its seed.** Replay with `WORKLOAD_SEED=<seed> WORKLOAD_STEPS=<n> make workload`. After the fix,
  the seed goes into `test/workload/seeds.json` with a note; it replays on every run and is never removed.

## Size the check to the change
Checks are scoped to what just changed. The full suite, the full e2e run, pixel baselines and screenshots of every
screen are for milestones, not for every step.

| Change | Run | Do not run |
|---|---|---|
| Small fix or enhancement (a few files, no new slice) | lint / typecheck / format, the tests of the changed files (`npx vitest related <files> --run`, web: `npx --prefix web vitest related <files> --run`), and the one e2e spec of a changed screen if behaviour on it changed. `make check` (affected scope) picks the same set | the full suite, every e2e spec, `make visual`, screenshots of unchanged screens |
| Slice or screen (`/slice`, `/ui-slice`, `/wave`) | `make check`: affected scope (below) | a background full verify (unless `FULL_VERIFY` asks for one), `make visual` |
| Milestone: before `/redteam`, `/spec-audit`, `/release`; before opening a pull request, and CI on it (`harness/rules/ci.md`); whenever the human asks | `CHECK_SCOPE=full make check`, plus `make visual` when pixel baselines exist | — |

- A change to a shared file (migrations, configs, lockfiles, shared UI pieces, test helpers) still selects
  everything: the selector decides that, not the size of the diff.
- Report the check in the reply in 2–4 lines: what ran (scope, counts), the result, and what was left for the next
  milestone. No screenshot dumps (`harness/rules/ui.md`, "Screenshots").

## Speed
- Whole suite should run in < 30s (API) and e2e in a few minutes. If slower, read `.harness/timings.log` (every
  `make check` phase's duration), find the slow setup, don't skip tests.
- **Inner loop vs gate.** While fixing a failure or a review finding, rerun only what the change can affect:
  `npx vitest run test/<module>.test.ts` or `npx vitest related <changed files> --run`; web:
  `npx --prefix web vitest related <files> --run`, `npx --prefix web playwright test e2e/<screen>.spec.ts`
  (or `--only-changed`). `make check` runs once when the fixes are in: it is the gate, and nothing is
  checkpointed or handed over without it.
- **A step's gate runs affected tests; full runs catch the rest at milestones.** `make check` defaults to
  `CHECK_SCOPE=affected`: static checks in full, plus the tests the change can reach since the last full pass
  (`scripts/affected-tests.sh`: the module's own tests, tests of modules that import it, tests and specs whose
  `@covers` header names it; anything shared, such as migrations, `src/` outside a module, test helpers, configs,
  lockfiles, shared UI pieces, means everything).
- **Full runs at milestones, not after every step.** Full runs (`CHECK_SCOPE=full`) happen before `/redteam`,
  `/spec-audit` and `/release`, before a pull request is opened, in CI on it, and when the human asks. `FULL_VERIFY` in
  `harness.env` (default `milestone`) says whether the background full verify (`scripts/verify-full.sh`: the whole
  suite on a frozen snapshot of the code, in its own worktree, `app_verify` databases and `VERIFY_*_PORT`s) also
  starts after each wave (`wave`) or after every slice and checkpoint (`slice`). Workflows call
  `verify-full.sh start slice|wave`; the script skips the call when the setting does not cover it. Every step still
  starts with `./scripts/verify-full.sh wait` (instant when none is running). If a verify fails, the failure is
  fixed first and `make check` stays full until it passes. `FULL_EVERY` (default 0, off) forces a full run after
  that many commits without one. Trade-off: a break that a step's affected tests cannot reach is found at the next
  milestone or in CI, not one step later.
- **`@covers` headers.** Every test file and e2e spec starts with `// @covers <module or Screen>[, ...]` naming what
  it exercises beyond its own module (API test) or screen (e2e: also every API module the screen calls). When
  unsure, list more: a missing name can hide a break until the next full run; an extra name only costs a rerun.
  An e2e spec without a header runs for every API change.
- **Never rerun a green suite on unchanged code.** `make check` reuses its last full pass when the fingerprint is
  unchanged (working tree incl. untracked files, installed deps, Node, SKIP_E2E, .env), and the Stop hook and the
  auto-mode checkpoint use the same cache. An affected pass never counts as a full pass. `/release` and CI use
  `FORCE=1 CHECK_SCOPE=full`.
- **E2E in parallel.** `E2E_WORKERS` in `harness.env` (default 1). Raise it only when every e2e spec creates its own
  data (unique names/emails per test) and never depends on another spec's rows; read-only apps can raise it at once.

## Visual regression baselines (only when SPEC.md asks for them)
- **One pinned environment.** A baseline only matches the browser build and fonts it was made with, so baselines are
  made and checked only in the pinned Playwright image (`docker-compose.e2e.yml`, the image CI uses):
  `make visual` checks them, `make visual UPDATE=1` rewrites them. Never generate them on the host or in a cloud
  sandbox: they will fail in CI with a few % of pixels different on unchanged code. The image tag equals
  `@playwright/test` in `web/package-lock.json` (`docker/e2e-run.sh` refuses a mismatch); after a Playwright
  upgrade, bump the tag and regenerate in the same change.
- **Not in `make check`.** Pixel specs live in `web/e2e/visual/`, in a Playwright project `visual` that exists only
  when `PW_PINNED_IMAGE=1` or `VISUAL=1`. They run at milestones (`/release`, after a deliberate visual change, when
  the human asks) and in CI (last step of e2e shard 1), never in a step's gate.
- **Only baselines are committed** (`web/e2e/__screenshots__/`), because a test asserts against them. Diff images,
  review screenshots and reports of a visual run stay out of git; a milestone run adds a few lines to
  `docs/VISUAL-REPORT.md` (date, screens × viewports × themes, pass / which differed, baselines updated and why).
- **Golden first.** Baselines record the look, so they are made only after the look is settled: build the reference
  screen first (the one SPEC.md's prototype or mock shows), match it against the prototype at every spec viewport
  and theme, and finish the shared layout pieces (shell, spacing, cards, player bars...). Only then generate
  baselines, in one dedicated step for all screens (`make visual UPDATE=1`), and
  commit them together. Until then each screen's e2e spec asserts structure, axe and `expectNoOverflow`, not pixels.
- After baselines exist, a diff is a failure to investigate. Update a baseline only for an intended visual change,
  and say which ones and why in the reply.
