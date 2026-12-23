# Changelog (harness)

## [0.21.0] — 2026-12-22
A faster flow with no manual steps, and agents can take work as far as an open pull request. CI spent whole jobs on
seconds of work, nothing checked `main` after a merge, broken code was found only after a push, and Dependabot ran
weekly with one PR per major.
### Added
- `.githooks/pre-push`, turned on by `package.json` `"prepare": "git config core.hooksPath .githooks || true"`
  (`/scaffold` writes it). Lets a push through at once when this exact code already passed in full; otherwise starts
  Docker if it is off (up to 15 s, `PRE_PUSH_DOCKER_WAIT`) and runs `SKIP_E2E=1 make check`. Without Docker it runs the
  checks that need no database, says so, and only those can stop the push.
- Agents may push feature branches and open pull requests. Pushes to `main` are refused by the pre-push hook, whatever
  form the command has; `.claude/hooks/guard-push.sh` blocks `--no-verify`, turning the hook off and `gh pr merge`.
  Auto mode still pushes nothing. `harness/rules/ci.md` says what is enforced and what is only a written rule.
- `harness/rules/ci.md`, and six checks in `scripts/rule-checks.sh`: `ci-full-checks`, `ci-main-skip`,
  `ci-no-approval`, `ci-image-inputs`, `ci-macos-reason`, `pre-push-hook`.
- `scripts/ci-already-passed.sh` and the `merged` job in `ci.yml`: CI now also runs on pushes to `main`, and skips its
  checks when the merged pull request passed on exactly this code. When it cannot tell, they run.
- `SKIP_DB=1 ./scripts/check.sh`: the checks that need no database. Never recorded as a pass.
- `tests/ci-flow-test.sh`. FAILURE-DRILL row 24.
### Changed
- `ci.yml`: the secret scan is a step of `check`; pixel baselines are the last step of e2e shard 1, on a fresh database
  and with their own output folder. `weekly.yml`: one job; every step runs even when an earlier one found something.
- `dependabot.yml`: monthly, minor and patch updates grouped, majors grouped, no automatic rebases, no TypeScript
  majors. Security updates still arrive at once. `/deps` splits the majors PR into one card per package.
### Fixed
- `scripts/check.sh`: a full pass with `SKIP_E2E=1` no longer counts as the base for selecting affected tests, nor clears
  a failed full verify. A browser test broken before such a pass was never selected again.
### Upgrading
- Add the `prepare` script to `package.json` (`make check` fails until it is there) and run `npm install`. Copy
  `ci.yml`, `weekly.yml` and `dependabot.yml` again from `harness/templates/github/`. Edited copies of `AGENTS.md`,
  `scripts/check.sh` and `.claude/settings.json` are kept: merge them from `.harness/upgrade/0.21.0/`.

## [0.20.0] — 2026-12-11
The harness checked its output with the same agent, on the same model, that wrote it: the builder wrote the code
and the tests, the reviewer ran on the builder's model, and nothing covered running the app in production. Tests
that cannot fail, state bugs only a long random sequence reaches, shared blind spots and data loss in production
all passed every gate. This release checks the checks, and turns rules a script can verify into checks.
### Added
- `make mutation` (`scripts/mutation.sh`, StrykerJS with the vitest runner): mutates the modules that 🔴 story
  cards write (or `MUTATION_PATHS`), writes `docs/MUTATION.md` (score, unexplained survivors, marked equivalents),
  fails on any survivor that is neither killed nor marked `// Stryker disable next-line <Mutator>: <reason>`, and
  refuses blanket or unexplained disables. Each Stryker worker gets its own test database (`app_test_w<n>`).
  `/release` and on request only (10–40 min).
- Random-workload invariant test (`harness/templates/workload/`, `make workload`): a seeded random sequence of valid
  API actions (default 1,000, mixed users, parallel groups), then every check in `load/verify.sql`. Prints the seed;
  `WORKLOAD_SEED` replays it; failing seeds stay in `test/workload/seeds.json`. Short run (`WORKLOAD_SHORT_STEPS`)
  in every full-scope `make check`, full run at `/release`. Each slice with a write endpoint adds its actions and
  invariants (`rule-checks.sh workload-coverage`).
- Reviewer independence: `scripts/review-model.sh` and `REVIEW_MODEL` (default `other-family`) put the `reviewer`,
  the `/security-audit` test writer and the `/redteam` attacker on another family in `MODEL_TIERS` than the
  builder; every review starts with "Built by · Reviewed by · Independence". One family only: said, not failed.
- `harness/rules/operations.md` and `CAP_DEPLOY` (SPEC.md §1 "Deployment", §16 Backups and Alerts lines):
  `scripts/backup.sh`, `restore.sh` (empty targets only), `make backup-drill` (restore into a scratch database,
  compare row counts, run `load/verify.sql`), `scripts/ops-check.sh` (migration lock and statement timeouts,
  `-- contract: <release tag>` on destructive changes, an old-data test per migration, no `console.*`, a liveness
  route; at `/release` an alerts answer and `docs/OPERATIONS.md`), `LIVENESS_PATH`, `OPS_MIGRATIONS_FROM`.
- Lessons loop: `/redteam` and `/release` write, per finding, whether a harness rule or check would have prevented
  it to `docs/harness/LESSONS.md` (project-owned; proposals only); `scripts/lessons-check.sh` gates `/release`.
  README "Porting lessons into the template".
- `scripts/rule-checks.sh` (`make rules`, and phase `rules` in every `make check`): 19 rules as checks, each
  skipped when its capability is off: applied migrations unchanged, no interpolated SQL, no SQL in routes, no HTTP
  in repos, one pool, no DB mocks, workload coverage, fetch only in the API client, no raw HTML, no fixed e2e waits,
  design tokens only, `.env.example` complete, Node majors agree, no pre-release versions, every dependency
  recorded, model SDKs only in adapters, agent models in `MODEL_TIERS`, small media fixtures, every CR in the
  CHANGELOG (release). Exceptions need `// rule-ok: <check> <why>`. The prose rules now point at their check.
- FAILURE-DRILL rows 20–23.
### Changed
- `scripts/check.sh` (project-owned: an edited copy gets the new one in `.harness/upgrade/0.20.0/`) runs the rule
  and ops checks as static phases and the short workload run in full scope. `/scaffold` adds the vitest workload
  exclusion and per-worker mutation databases, `load/verify.sql`, the Stryker dev dependencies and the
  `CAP_DEPLOY` pieces; `/slice` adds workload actions per write endpoint.
## [0.19.0] — 2026-12-11
The harness now builds real apps, not timed entries, so result quality comes before build speed. A review of an app
built with it (Gatehouse) found design gaps the rules did not prevent. The rules offered a locking read-modify-write
as an equal alternative to the atomic conditional UPDATE and said nothing about what runs while a hot row is locked;
nothing capped the total work one request can cause, or kept one tenant's outbound queue from delaying others; the
load test proved only the target, with no headroom figure; rate limits were per IP only, the trusted client IP was
unspecified, and `/load-test` suggested relaxing limits to make a run pass; the plan built auth first and then by
dependency, so the hardest path could land late and get the fewest reviews; and the "trap list" framed spec
ambiguity as guessing what a hidden test suite wants instead of asking the human.
### Added
- `correctness.md` "Lock hold time": fast path first, slow or rare work (expiring holds, promotions, cleanup) only
  when it fails, statements under a contended row's lock counted (more than three needs a DECISIONS.md entry), with a
  statement-count assertion in the concurrency test. Matching checks in the `reviewer` agent.
- `abuse.md` "Request amplification": a total cap per request (lines × quantity, rows per import, recipients per
  send) as an env var, tests at the cap and one over. "Jobs and queues": outbound work for many tenants claimed per
  tenant in turn with a per-tenant in-flight cap, and a slow-tenant test.
- `safety-limit` tag: any decision that removes, raises or turns off a limit is flagged for human review (🔴 review
  flag in human mode; REPORT.md "Review these first" in auto mode; `product-owner` may decide it, never approve it).
- `scripts/limits-check.sh` (run by `make check`): fails when a shipped default limit in `src/config.ts`,
  `.env.example` or `docker-compose.yml` is effectively off (0, negative, `unlimited`, `Infinity`, a rate limit of
  100,000 or more), when `TRUST_PROXY` defaults on, or when an API ships no rate limiter. An exception needs
  `limits-check: ok D-n` on the line and a `safety-limit` decision. `tests/limits-check-test.sh` covers it and runs
  in CI next to the install test.
- Capacity ladder: SPEC.md §13 asks for the expected peak traffic (never invented: an open question when missing),
  `/spec-to-plan` writes it to `LOAD_PEAK_RPS` in `harness.env`, and `make load LADDER=1` runs 1x, 2x, 4x, 8x of it
  on a realistic mix and on every client writing the same row, until a level fails. Results in
  `load/results/ladder.{json,txt}`, "held to N" and what failed first in docs/ARCHITECTURE.md; under 2x headroom
  fails. Runs at `/release` (new step 3c) and on request, not per slice.
- FAILURE-DRILL rows 15–19: long lock hold on a hot row, no headroom, request amplification, noisy tenant, rate
  limits off or spoofable.
### Changed
- Counters with a limit use the atomic conditional UPDATE by default; `FOR UPDATE` needs a reason (AGENTS.md
  non-negotiables, `correctness.md`).
- Rate limits: per IP for anonymous routes, per user for authenticated routes, stricter on auth routes; client IP
  from the socket unless `TRUST_PROXY` is on (off by default), with tests for both. `/scaffold` sets
  `RATE_LIMIT_MAX`, `RATE_LIMIT_AUTH_MAX` and `TRUST_PROXY` and writes `test/rate-limit.test.ts`. Limits are raised
  only in `load/docker-compose.bench.yml`; `/load-test` no longer suggests relaxing them, a 429 in a bench run means
  the bench override is missing a raise.
- `/spec-to-plan` build order is risk-first: after auth, wave 2 is the core path hardest under concurrency with the
  minimum it depends on, so it shapes the data model and receives every later review and red-team pass.
- Spec ambiguity is an open question for the human (`product-owner` in auto mode), logged as `open` in
  DECISIONS.md with the reading taken, never a defensive guess. The "trap list" is now the "precision list", and
  "hidden test suite" wording is gone from `/spec-to-plan`, `product-owner` and `auto-mode.md`. `/spec-to-plan`
  lists every open question (no cap of 5); auto mode asks `product-owner` about each, at most `MAX_PARALLEL` at once.
- `load/smoke.js` takes `PATTERN` and `RATE` for ladder levels (constant arrival rate, one request per iteration,
  dropped iterations count as a failure) and its contention check now fails on 429.
### Upgrading
- `scripts/check.sh`, `Makefile`, `harness.env`, `AGENTS.md` and `/scaffold` are project-owned: if you edited them,
  merge the new copies from `.harness/upgrade/0.19.0/` by hand. Without the `limits` phase in your `check.sh`, run
  `./scripts/limits-check.sh` yourself, and add `LOAD_PEAK_RPS=` to your `harness.env`.

## [0.18.0] — 2026-12-10
Writing the spec for a voice-avatar app (live speech sessions with a server-side agent, paid speech and model calls,
an external identity provider, a custom look) showed that `SPEC.template.md` had nowhere to put real-time media,
cost caps across vendors, privacy, or design overrides, so each would have been guessed during the build.
### Added
- `SPEC.template.md`: §7b Visual design (default, or token overrides for light and dark, fonts, density, radius,
  per-screen theme), §8c Metering and cost caps (`COST-n`), §9b Real-time sessions (`RT-n`: media server, agent
  worker, turn pipeline, latency budget per stage, lifecycle, fallbacks, what is stored), §12b Data handling and
  privacy (`PRIV-n`), optional §18 Decisions already made, Later phases (no ids) in §4, Additional services with
  health checks in §16, tools, retrieved content, guardrails and an eval plan per use in §8, a required "Harness
  defaults that don't fit" line in §14b, sign-up and account lifecycle in §3, and the `(assumed)` tag explained.
- Capabilities: `CAP_AUTH=external`, `CAP_SIGNUP` (open, invite-only, allowlist), `CAP_METERING` (none, global,
  per-user), `UI_DESIGN` (default, custom), media `document` and `screen`.
- Rules: external auth in `security.md` and AGENTS.md (JWKS verification, allowlist check on every request, signed
  deletion webhook); one metering layer for every paid call in `llm.md`; tools and retrieved content rules in
  `llm.md`; documents, `getDisplayMedia` and media sessions in `media.md`; live media session limits in `abuse.md`;
  custom design overrides in `design-system.md`; the agent worker runtime in AGENTS.md; matching `/scaffold` steps.
### Changed
- `CAP_REALTIME` is `none|push|media` (was `yes|no`). `scripts/harness-env.sh` reads an old `yes` as `push` and
  `no` as `none`.
- `/spec-to-plan` sets the new capabilities, copies §18 into `docs/DECISIONS.md`, applies §14b's replacements and
  lists open `(assumed)` lines.

## [0.17.0] — 2026-12-08
Upgrading a project was unsafe: re-running `install.sh` only filled in missing files and silently skipped every
copy that failed (`cp -n ... 2>/dev/null || true`), and `--force` overwrote everything, including the project
profile. There was no way to see what an upgrade would change.
### Added
- `harness/manifest.tsv` in the project: harness version plus a checksum of every managed file as installed.
- `install.sh --dry-run`: reports each managed file as new, unchanged, updated, modified, project-owned or obsolete
  against the manifest and writes nothing.
- Project-owned files (`AGENTS.md`, `harness.env`, `Makefile`, `scripts/check.sh`, `.claude/settings.json`,
  `/scaffold`, `.gitignore`, `docs/harness/INTERVENTIONS.md`, and anything in the project's `.harness-keep`) are kept
  once edited, even with `--force`. Kept files that changed upstream get the new copy in
  `.harness/upgrade/<version>/` for a manual merge.
- `harness/rules/cleanup.md`: checklist before deleting, renaming or moving anything (imports, dynamic entry points,
  CI, build inputs, test oracles), listed in AGENTS.md.
- `tests/install-test.sh` (fresh install, dry run, upgrade with a modified AGENTS.md, overrides, `--force`, obsolete
  files, pre-manifest installs, copy failures) and a CI workflow running it on Linux and on macOS's bash 3.2.
### Changed
- Re-running `install.sh` upgrades: files untouched since the last install are updated, edited ones are kept.
- `--force` replaces only locally edited harness files, never project-owned ones.
- Copy failures are listed with the OS error and the installer exits 2. Obsolete files are reported, never deleted.

## [0.16.0] — 2026-12-08
Preparing the repo to go public. `docs/harness/INTERVENTIONS.md` stayed empty in every project built so far, even
when the human had stepped in, because `/release` only asked when it could see a step-in itself.
### Added
- `/release` step 5 is a hard gate: it always asks the human whether they stepped in manually, lists what it can see
  only as hints, and stays ❌ ("Release not ready") until they answer. It never answers for them, never reads an
  empty log as `no`, and never writes an entry they did not describe. `yes` runs `/intervention` per step-in.
- Release check-in lines in `docs/harness/INTERVENTIONS.md` (`- <date> · release at <commit> · answer: ...`),
  written only after the human answers, and `scripts/interventions-check.sh`, which fails when there is none or
  when code changed after the last one.
- Auto mode: neither the orchestrator nor `product-owner` answers the question; the final reply ends with it.
- README "Built with this": TicketDrop, Gatehouse, GTA Atlas, Stepwise, Pulsewise, with a note that each carries
  its own, differing copy of the template.
### Changed
- `/intervention` appends under `## Entries` and logs only step-ins the human made or confirmed.

## [0.15.0] — 2026-12-08
Lessons from building a UI app with the harness: the full suite, every e2e spec and 188 pixel baselines ran on every
step, review screenshots were generated and committed each time, and baselines made in a cloud sandbox failed in
GitHub CI (different Chromium build). Checks are now sized to the change, full runs and pixel checks are for
milestones and CI, and screenshots are for looking at, never for git.
### Added
- `harness/rules/testing.md` "Size the check to the change": small fix → static checks + tests of the changed files
  + the one e2e spec of a changed screen; slice/screen → affected gate; milestone (`/redteam`, `/spec-audit`,
  `/release`, CI, or when the human asks) → full suite + `make visual`. Replies report checks in 2–4 lines.
- `harness/rules/ui.md` "Screenshots": opt-in (`SCREENSHOTS=1`, `snap(page, name)` in `web/e2e/helpers/layout.ts`),
  only of screens the change touched, kept in `.harness/screenshots/`, never committed. A short report goes in the
  reply; milestone visual runs add a few lines to `docs/VISUAL-REPORT.md`.
- `make check` fails when a review screenshot (`.harness/`, `docs/screenshots/`, `test-results/`,
  `playwright-report/`) would be committed. Pixel baselines in `web/e2e/__screenshots__/` are still allowed.
- Pinned Playwright image: `harness/templates/e2e/docker-compose.e2e.yml` + `e2e-run.sh` (copied by `/scaffold`;
  refuses an image tag that differs from `@playwright/test` in the lockfile). `make visual [UPDATE=1]` makes and
  checks pixel baselines only there; `make e2e-docker [ARGS=...]` runs the functional e2e as CI does.
- `harness.env`: `FULL_VERIFY` (`milestone` default, `wave`, `slice`) and `SCREENSHOTS` (default 0).
- One shared brief: `/wave` and auto mode write `.harness/brief.md` once (state, shared rules, test policy, existing
  builds); worker prompts point to it and add only their task. Workers never rebuild images or reinstall deps.
### Changed
- `scripts/verify-full.sh start [slice|wave|milestone]` runs only when `FULL_VERIFY` covers that point, so by
  default there is no background full verify after each slice, screen, wave or auto-mode checkpoint (the 0.11
  behaviour is `FULL_VERIFY=slice`). Trade-off: a break the affected tests cannot reach is found at the next
  milestone or in CI.
- `FULL_EVERY` defaults to 0 (off); `scripts/affected-tests.sh` treats 0 as off.
- Pixel baselines are no longer part of `make check`: the `visual` Playwright project exists only in the pinned
  image (`PW_PINNED_IMAGE=1`) or with `VISUAL=1`.
- CI template: pull requests and manual runs only (no re-run on push to main), cancel-in-progress, `check` job
  without e2e, functional e2e in 3 shards in the pinned image (`fullyParallel` chromium project so one file can
  split), a separate `visual` job, failure artifacts only (no screenshot uploads).
- `/ui-slice`, `/slice`, `/wave`, `/autopilot`, `/scaffold`, `/docs`, `/release`, `/spec-to-plan`, `reviewer`,
  00-core "Ready to commit" block (`Full suite: not run: next milestone or CI`, `Visual check:` line), AGENTS.md
  definition of done, design-system checklist: follow the above. `/docs` no longer copies screenshots into
  `docs/screenshots/` (only if the human asks, at most one per main screen).

## [0.14.0] — 2026-12-07
Builds started on old majors (Node 22 when 24 and 26 were LTS) because the profile named version numbers and
nothing told the agent to check. Versions are now looked up at plan time and recorded.
### Added
- `harness/rules/versions.md`: pick the current Active LTS for runtimes and the newest stable major for everything
  else, verified by a registry or release-page lookup (never from memory); no odd-numbered/non-LTS, pre-release or
  EOL majors, and no major a peer or a harness-provided file does not support yet. Choices go in a **Versions**
  table in docs/PLAN.md with the source and date of each lookup.
### Changed
- `/spec-to-plan` writes the Versions table first; `/scaffold` installs from it (Dockerfile `node:<major>`,
  `postgres:<major>`, `.nvmrc`, `engines.node`, `@types/node` on the same major).
- AGENTS.md stack table and README: version numbers are a floor, not the pick.
- CI templates read the Node version from `.nvmrc` instead of a hard-coded 22.
- Dependabot template: no major updates for the `node` image or `@types/node` (Dependabot cannot tell LTS from
  non-LTS majors); also watches `web/Dockerfile`. `/deps` rejects off-LTS runtime majors and checks the LTS line
  itself.

## [0.13.0] — 2026-12-07
More of the component kit, taken from what two apps built with the harness had to add themselves, made generic
(`ds-*` tokens only, light and dark ready, no app naming), so future apps do not rebuild them.
### Added
- `ChipGroup`: filter / toggle pills, single or `multiple` choice, `aria-pressed`, `disabledReason` shown and read
  out instead of hiding an option, `scroll` for one-row toolbars.
- `ToastProvider` + `useToast()`: short confirmations with an optional action (Undo), max three, auto-dismiss,
  always-mounted live region.
- `Combobox` (+ `useDebouncedValue`): search with suggestions on the ARIA 1.2 combobox pattern; debounced
  `onSearch`, keyboard and mouse, loading / no-match / error inside the dropdown.
- `Popover` and `Menu`: a trigger with a floating panel (with an optional count) or a short command list; Esc
  returns focus to the trigger, outside click closes.
- `BarList` and `ProgressBar`: no-library bars for breakdowns, rankings and comparisons, and one value out of a max
  (`marker` for a position in a range), values always printed.
- `DescriptionList`: label / value rows with `hint`, `extra`, `dense`, `mono` and a `changed` mark.
- `Kbd`, `ButtonLink` + `buttonClasses()` (button look for links, router-agnostic), `ErrorPage` (router error
  element with Reload), removable `Chip` (`onRemove`).
- 28 more icons (chevrons, copy, external link, link, play / pause, edit, trash, filter, menu, more, user, ...).
### Changed
- `AppShell`: `brandIcon`, custom `brand`, and `homeHref` (brand links home through `renderLink`). `BrandMark`
  takes `children` for a custom white mark. `EmptyState` takes `headingLevel` to keep heading order.
- **Tailwind 4 for new projects.** `/scaffold` installs current Tailwind with `@tailwindcss/vite` and loads the
  same preset through `@config`; the kit's classes work the same on 3.4, so existing projects keep working.
  The design rule says to keep dependencies current (security and version bumps) instead of pinning old majors.
- `/scaffold` wraps the app in `ToastProvider` and uses `ErrorPage` as the router's error element.

## [0.12.0] — 2026-12-07
Planning and spec structure: every build starts from a spec in a known shape, the harness adapts to what the product
needs, and every slice has a standard story card.
### Added
- `SPEC.template.md`: requirement ids, a capabilities table, numbered sections for flows, scope, functional rules,
  API, screens, LLM behaviour (uses, output schema, example set, cost cap, fallback, safety), media (formats, limits,
  storage, processing), jobs, integrations, data, non-functional, edge cases, acceptance, runtime profile.
- `/spec-draft`: idea → SPEC.md in the template, guesses tagged `(assumed)`, at most 10 questions, never overwrites
  an existing SPEC.md.
- Capabilities `CAP_UI`, `CAP_API`, `CAP_DB`, `CAP_AUTH`, `CAP_LLM`, `CAP_MEDIA`, `CAP_JOBS`, `CAP_REALTIME` in
  `harness.env`, set by `/spec-to-plan`; `/scaffold` builds only what is on (frontend-only, no-database, LLM adapter,
  storage adapter, worker, realtime); the Makefile and hooks skip Postgres when `CAP_DB=none`.
- `harness/rules/llm.md` and `harness/rules/media.md`; LLM and media blocks in the feature-specific attacks;
  `make eval` for live LLM evals (never part of `make check`).
- **Light and dark themes for every UI** (`UI_THEMES=both`, default): first load follows `prefers-color-scheme`,
  light when there is no preference; `watchSystemTheme()` re-themes the open app when the OS switches, while the user
  has not picked one; `ThemeToggle` stays in sync and picking the system's own theme returns to following it;
  `/scaffold` writes `web/e2e/theme.spec.ts` for all of it.
- **Device capture, real-time code, ML and evals** (from a gap review of camera, on-device ML and LLM apps):
  `CAP_MEDIA` gains `camera` / `microphone` (permission on a user action, one message per `getUserMedia` error,
  secure-context check, tracks always stopped, framework-free real-time core with synthetic-input tests, fake-device
  Playwright setup with recorded fixtures); `CAP_ML=browser|server`; `harness/rules/evals.md` (human-owned ground
  truth in `evals/ground-truth/`, denied to agents and refused by the auto checkpoint; results in `evals/results/`;
  thresholds only from the spec; no tuning to single items).
- Audit statuses `needs-human-data` (proof needs data only the human has; never synthesised) and `manual-pending`
  (hardware-only checks with a written procedure; only the human records the result).
- Immersive screens (declared in SCREENS.md): skip the page shell, keep tokens, kit, one primary action, a visible way
  back and both themes.
- Security headers per capability (WASM, workers, blob media, `Permissions-Policy` for camera and microphone),
  self-hosted model and WASM files; a Deployment section (env-only differences, one origin, HTTPS off localhost, health
  without secrets, stateless containers) and `scripts/smoke.sh <url>` for the human's post-deploy check.
- LLM: scripted fake with hostile outputs, code-side bounds on consequential values, concurrency cap, usage counters in
  the database, one provider plus the spec's fallback by default, a note on running local models natively.
- `make check` scans for secrets and un-ignored env files; auto mode may never create accounts, open tunnels, change
  DNS or spend money.
- **Isolated attacker.** `scripts/attack-sandbox.sh` (`make attack`) runs `/redteam`'s attack in a fresh background
  `claude -p` session whose working directory is a sandbox outside the repo holding only the spec, change requests,
  attack rules, the target URL and its own earlier probes; reads of the repo are denied and `collect` refuses
  anything but probes and findings. It writes probes and findings, never fixes; the coordinator boots the app, runs
  the checks that need the repo (invariant SQL, log scan against the secrets the attacker sent, load), fixes with
  regression tests, then reruns the attacker (up to 3 rounds) to look for a way around each fix. Isolation is by
  absence, not a hard sandbox; a run without it is marked "not isolated" and `/release` checks for that.
- `/security-audit`: attack tests are written by a fresh-context subagent given only the spec, the rules and the
  code; the builder runs and fixes them and may not weaken them.
- **Functional abuse** (`harness/rules/abuse.md`): per-capability defaults for valid-but-harmful use: LLM scope guard
  (no free general chatbot), system-prompt extraction, input and output caps, per-user/IP quotas, multi-account
  spreading, cost cap; signup farming, trial resets, referral loops; enumeration, bulk reads and exports; storage
  quotas and processing amplification; job, messaging and realtime limits. `SPEC.template.md` gains Abuse cases
  (`AB-n`); `/spec-to-plan` logs the defaults it applies and puts them on story cards; the attacker has an `abuse`
  area; missing limits are reported as RISK. Failure drill rows 13 (builder bias) and 14 (functional abuse).
- `/deps` (`make deps`): triage Dependabot PRs and alerts and `npm audit`; security fixes and safe minors applied
  together behind a full check; majors become story cards; packages the harness configures (design kit CSS
  framework, test runners, lint) move only with a harness update; high or critical alerts are never ignored without
  the human. Dependabot groups minor and patch updates into one PR per directory. `/release` checks open alerts.
### Fixed
- The auto checkpoint refused `.env.example` (its env-file guard matched it).
- Story cards: `docs/stories/README.md` (format), one `ST-nn` card per slice and screen from `/spec-to-plan`;
  `scripts/story-check.sh` (in `make check`) for card format, spec-id coverage, named tests and done cards' tests.
### Changed
- `/spec-to-plan` decides every capability (not only UI), writes story cards before PLAN.md, and PLAN.md holds the
  order while cards hold the detail. `/slice`, `/ui-slice`, `/wave` build from the card and gate each criterion;
  `/change-request` adds `CR-n.k` rows to cards; the reviewer checks criteria against tests.

## [0.11.0] — 2026-12-07
Lessons from a real auto-mode UI build (a mid-scale app, 14-15 hours, an 11.6-minute suite): the full suite ran 3-4
times per step on unchanged code, a second agent re-ran each batch's tests because subagents could not register their
items, one shared bug was reported 8 times, overflow and visual baselines were fixed late and redone, and a leftover
dev server and missing Prettier checks caused avoidable failed runs. Every change keeps the full gate before each
checkpoint; UI-only parts apply only when the project has a UI.
### Added
- `scripts/fingerprint.sh`: fingerprint of everything a check run depends on (working tree incl. untracked file
  contents via a temporary index, installed deps, Node version, SKIP_E2E, .env hash).
- **Pass cache.** `make check` reuses its last full pass when the fingerprint is unchanged; the Stop hook and
  `auto-checkpoint.sh commit` use the same cache, so a green step is never re-tested before its checkpoint, and the
  Stop hook no longer re-runs tests right after a commit. `FORCE=1` runs everything; `/release` and CI always do.
- **Timings.** Every `make check` phase and every `scripts/autopilot.sh` session (wall time, cost) is logged to
  `.harness/timings.log`; RUN.md lines carry the step's minutes.
- **Parallel checks.** `scripts/check.sh` runs lint, typecheck, format and the web equivalents together, then API and
  web unit tests together, then e2e; all failures are reported at once. `CHECK_PARALLEL=0` runs them one by one.
- **Prettier.** `format:check` in `make check` and the Stop hook; a PostToolUse hook formats each edited file.
- **E2E server guard.** Playwright starts fresh servers (`reuseExistingServer: false`) on `E2E_API_PORT` /
  `E2E_WEB_PORT`; `scripts/e2e-ports.sh` stops leftovers from this repo and names any other process on those ports.
  `E2E_WORKERS` sets Playwright workers (default 1).
- **Affected-test gates.** `scripts/affected-tests.sh` selects the tests a change can reach since the last full pass:
  the module's own tests, tests of modules that import it (transitively), files whose `// @covers` header names it,
  and screen specs by page name; any shared change (migrations, `src/` outside a module, helpers, configs, lockfiles,
  shared UI pieces) selects everything. `make check` defaults to `CHECK_SCOPE=affected` for a slice's gate; full runs
  happen at the end of every wave, after `FULL_EVERY` (3) commits without one, before `/redteam`, `/spec-audit` and
  `/release`, and in CI. An affected pass never counts as a full pass. The Stop hook uses the same selection.
- **Background full verify after every slice** (`scripts/verify-full.sh`). Right after a slice's affected gate
  passes, the full suite runs on a frozen snapshot of exactly that code (a commit object of the working tree, in its
  own git worktree, `app_verify` databases and `VERIFY_*_PORT`s) while the reply is written or the next step starts.
  Every step begins with `verify-full.sh wait`, and the auto-mode checkpoint waits for the previous verify and starts
  the next, so nothing is committed on top of unverified code. A failure is fixed first, against the slice that caused
  it; until then `make check` runs the full suite. A verify whose runner died counts as failed. A passing verify also
  fills the main tree's full-pass cache, so `/redteam`, `/spec-audit` and `/release` full runs are instant on the same code.
- **Return check per subagent.** `/slice` step 4b and `/wave` step 3b: as each subagent comes back, a quick check
  (only its files, its tests pass once, its interface exists, nothing skipped or loosened) before the full gate.
- **Tiered subagent models** (`harness/rules/models.md`). Only families in `MODEL_TIERS` (`harness.env`, strongest
  first; default `fable opus sonnet`) may run anything. The coordinator picks its own tier for judgment work
  (reviews, product questions, 🔴 slices, re-runs) and at most one tier below for well-briefed build work, with a
  six-part brief for a lighter model. `scripts/autopilot.sh` refuses `AUTOPILOT_MODEL` / `AUTOPILOT_SUBAGENT_MODEL`
  outside the list. No model is hard-coded in harness instructions.
- **Overflow check from day one.** `/scaffold` creates `web/e2e/helpers/layout.ts` (`expectNoOverflow`, `VIEWPORTS`);
  every screen's e2e spec runs it at each viewport.
### Changed
- `/slice`, `/ui-slice`, `/wave`: `make check` and the `reviewer` run at the same time; fixes use affected tests only
  (`vitest related`, one Playwright spec); one final `make check` is the gate.
- `/wave`: stub entries in every registry or index before subagents start (no integration pass); subagents may run
  their own component or pure unit tests (never API tests, the database or e2e); findings are merged across items
  and shared-file bugs are fixed once, before the next wave, and logged in `.harness/shared-findings.md`.
- Auto mode: the workflow's own `reviewer` pass is the 🟡 review (no second pass); the 🔴 spec-conformance pass runs
  alongside it. Group items are marked `gated` in STATE.md, so a retry after a crash skips them.
- Visual baselines (only when SPEC.md asks): golden first. The reference screen is matched to the prototype and the
  shared layout finished before one dedicated baselines step (`harness/rules/testing.md`, `/spec-to-plan`).

## [0.10.0] — 2026-12-06
Lessons from a real auto-mode build (a data-heavy map app): every check was green, yet nine features had no live data
source and the gaps sat in build notes instead of the report.
### Added
- **Spec-vs-delivered audit**, mandatory in both modes.
  - `docs/SPEC-AUDIT.md`: one row per spec requirement (`| ID | SPEC line | Requirement | Status | Evidence |`).
    Statuses: `planned`, `delivered` (seen working in the running app on real data, with evidence), `fixture-only`,
    `partial`, `worked-around`, `missing`, `deferred`. A gap passes release only with `accepted: <ref>` from the human.
  - `/spec-audit` (`.claude/commands/spec-audit.md`): verifies every row black-box on real data, measures coverage
    for data-backed features, writes evidence, and opens its reply with "Not delivered".
  - `scripts/spec-audit.sh` / `make spec-audit` (`RELEASE=1` for the gate): checks format, that every requirement id
    in the spec files (`SPEC_FILES`, `SPEC_ID_PATTERN` in `harness.env`) has a row, that cited lines exist, that
    `delivered` rows have evidence, and that code has not changed since the audited commit; lists gaps (`--gaps`).
  - `make check` runs the format and coverage check whenever `docs/SPEC-AUDIT.md` exists.
- **Parallel waves.** `/spec-to-plan` writes a Parallel plan in `docs/PLAN.md`: each slice and screen with its
  dependencies and files, grouped into waves of independent items. New `/wave <n>` builds one wave at once, one
  subagent per item: the main agent first reserves migration numbers and edits the shared files, then runs red and
  green rounds in parallel, gates every item like `/slice`, runs one `make check`, and reviews each item in parallel.
  `MAX_PARALLEL` in `harness.env` (default 5) caps concurrent subagents everywhere (`/wave`, `/slice` waves,
  auto-mode groups, which now come from the plan's waves), so parallel work doesn't exhaust token limits.
- `Makefile.local`, included by the Makefile, for project-specific targets (the build above had to work around not
  being allowed to add a `make approve` target).
- `harness/templates/redteam/run.mjs`: starter red-team runner (PASS / FAIL / SKIP lines, request helper, error-shape
  check), ported from the same build.
- `harness/templates/github/`: CI (`make check` + gitleaks on every PR), weekly `npm audit` + Trivy image scan,
  Dependabot. `/scaffold` copies them.
### Changed
- `/spec-to-plan` writes the requirement inventory (every row `planned`), sets `SPEC_FILES` / `SPEC_ID_PATTERN`, and
  names the real source for every data- or service-backed feature (no live URL → open question now).
- `/slice`, `/ui-slice`: update the slice's audit rows honestly; reply lists "Not delivered".
- `/change-request`: one audit row per `CR-n.k` item.
- `/redteam`: SKIP outcome; two-pass runs when a strict rate limit would mask other probes; conformance results feed
  the audit.
- `/release`: step 0b spec-audit gate; the reply opens with the gap list; not ready while an unaccepted gap remains.
- Auto mode: `spec-audit` is a mandatory STATE.md step before `docs`; fixtures or workarounds standing in for a real
  source mark rows `fixture-only` / `worked-around`; REPORT.md and the final reply open with "Not delivered";
  `AUTO-RESULT: partial` while gaps remain; auto mode may never write `accepted:`.
- `00-core.md`: "Report what is not delivered, first"; the "Ready to commit" block has a "Not delivered" line.
- `AGENTS.md` definition of done, `CLAUDE.md`, `docs.md` (README known limitations = audit gaps), `reviewer`
  (fixture-only "delivered" is high severity), `FAILURE-DRILL.md` row 12.

## [0.9.0] — 2026-12-06
### Added
- **Auto mode**, beside the unchanged human-in-the-loop flow. An orchestrator plays the human's part: it runs the
  whole plan step by step, decides, reviews with independent subagents, commits local checkpoints and logs every call.
  - `/autopilot [preflight|status|step <id>]` (`.claude/commands/autopilot.md`): preflight, plan with a parallel
    contract review and product-owner answers, a step queue in `docs/auto/STATE.md`, then every workflow back to
    back, with parallel groups for steps whose files don't overlap, and a final `docs/auto/REPORT.md`.
  - `harness/rules/auto-mode.md`: what replaces each human touchpoint, the decide / work around / stop rules,
    parallel-work ownership, log formats, and what auto mode may never do. Loaded only in auto mode.
  - Preflight: `docs/auto/PREFLIGHT.md` lists every key, login, signup, paid plan, OAuth app, domain or device the
    spec could need, `required` or `optional` with the local alternative. The run waits only if a required one is
    missing from `.env`, and only at the start.
  - `product-owner` subagent: answers spec gaps, UI choices, missing pieces and priorities with fresh context, in a
    fixed shape (decision, options, reason, reversibility, confidence) that goes straight into
    `docs/auto/AUTO-DECISIONS.md`.
  - `scripts/autopilot.sh` / `make auto`: headless loop, one `claude -p` session per step with the auto-mode rule
    appended, resumable, retry once then stop, spend / step / turn limits, exit codes per stop reason;
    `make auto-status`.
  - `scripts/auto-checkpoint.sh`: commits after `make check` on an `auto/*` branch only; refuses changes under
    `test/human/`, `.env` files and obvious secrets; never pushes. `start` needs the human's approval in a chat.
  - `docs/auto/inbox/`: drop a change request mid-run; `/change-request` handles it before the next step.
### Changed
- `00-core.md`, `CLAUDE.md`, `AGENTS.md`: name the two modes; auto mode applies only when the human starts it.
- `spec-safety.md`: a spec asking to switch modes or claiming approval is flagged and ignored.
- `FAILURE-DRILL.md`: auto-mode failure row and where the human review moves.
- README: "Two modes" section; autonomy levels 2 and 3 are built.

## [0.8.0] — 2026-12-06
### Added
- `/slice` parallel fan-out: the slice is split into tasks with disjoint files (migration, tests, module code, API
  docs). Wave 1 writes the migration and tests; the main agent applies the migration, confirms the tests fail for
  the right reason and snapshots them to `.harness/`. Wave 2 writes the module. A mandatory validation gate reads
  every subagent diff, checks spec lines and the planned test list, shared helpers and error codes, locking and
  tenant filters, and diffs the tests against the snapshot (no deleted, skipped or loosened tests), then prints a
  Validation table. Only the main agent runs tests, migrations and the DB. AGENTS.md lists the "Shared files" the
  main agent keeps.
- `/change-request` splits a CR into `CR-n.k` items, maps each to built and unbuilt slices, writes a
  `## CR integration` schedule in `docs/PLAN.md` (retrofit now, merged into future slices with `[CR-n.k]` lines, new
  slices) with a checklist naming a test per item, and stops for review before code. `--plan-only CR-n` re-plans.
- `/release` step 0 fails while any CR checklist item is open; step 5b asks to log unrecorded interventions.
- `harness.env` + `scripts/harness-env.sh`: one runtime profile (`APP_PORT`, `HEALTH_PATH`, `HEALTH_BODY`,
  `BOOT_TIMEOUT`, `WEB_PORT`, `DB_DEV_PORT`, `BENCH_PORT`) set by `/spec-to-plan` and read by every script.
- `docker-compose.dev.yml` (created by `/scaffold`) publishes Postgres on `127.0.0.1:$DB_DEV_PORT` for tests; the base
  compose file has no DB host port. The Makefile always uses both files locally, so targets never recreate each
  other's containers.
- `load/bench.sh` + `load/docker-compose.bench.yml`: `make load` runs on an isolated stack (own Compose project and
  volume, loopback port), seeds through `load/seed.mjs` if present, runs a pinned k6 image, fails if any
  `load/verify.sql` query returns a row, and writes `load/results/`. `smoke.js` writes a JSON summary.
- `harness/rules/security.md` "Feature-specific attacks": SSRF (every redirect hop, IPv6 and alternate IP
  spellings, DNS rebinding, test-only allowlist), signed webhooks, CSV formula injection, imports, upload magic bytes
  and polyglots, log redaction scan, user-presented tokens. `/security-audit` tests them; `/redteam` probes them and
  scans the app's logs.
- `harness/rules/correctness.md` "Timers are configuration": every spec duration is an env var, so red-team and e2e
  runs use short values; sweepers can be disabled and the request path never depends on them.
### Changed
- `/ship` renamed `/release`, and `/security-review` renamed `/security-audit`: Claude Code built-ins with those
  names shadow project commands, so the project versions never ran.
- `make fresh-clone` times from `docker compose up --build` (build included) against `BOOT_TIMEOUT`, prints build
  and start-to-healthy times, and only passes on HTTP 200 + JSON + the exact `HEALTH_BODY`. Port and route come
  from `harness.env`.
- `/redteam` reads its target from `harness.env` (no hard-coded port), keeps one probe file per area and runs one
  area per session once the suite exists, and records the env it started the app with.
- `/slice` builds one slice per run; `/intervention` redirects requirements to `/change-request`.
### Removed
- Chat-log export and publishing: `scripts/export-claude-logs.sh`, `export-codex-logs.sh`, `claude-log-to-md.mjs`,
  `sanitize-logs.sh`, `chat-logs/`, `make sanitize`, `.harness/private-words.txt` and the `/release` chat-log step.

## [0.7.0] — 2026-12-05
### Added
- Design system for UI projects: `harness/rules/design-system.md` (colour roles, type scale, spacing, layout,
  shape, app shell, components, state patterns, motion, per-screen checklist) and `harness/design/` with
  `tokens.css` (light/dark CSS variables, all text pairs WCAG AA), `tailwind.preset.cjs` (`ds-*` classes, no
  shadows), `tokens.ts` (chart palette, theme helpers) and a typed component kit in `components/`.
- Frontend profile adds `react-icons` (Line Awesome) and `@fontsource/inter`.
### Changed
- `/scaffold` copies the tokens, preset and kit into `web/`, builds the app shell from `AppShell`, adds the
  no-flash theme script, and keeps `web/` and `harness/` out of the root ESLint run.
- `/ui-slice` builds screens from the kit and walks the design checklist; its 🟡 flag and reply include it.
- `/spec-to-plan` names each screen's lead element and single primary action in SCREENS.md.
- `reviewer` checks UI diffs against the design system.

## [0.6.0] — 2026-12-04
### Added
- "What to test yourself" gives copy-paste curl sequences: `BASE` with the real port, numbered setup steps that
  capture `$TOKEN` / ids with `jq`, full headers and bodies, expected status and fields, rerun-safe data. The agent runs them first.
- `/redteam`: black-box attack on the running app (spec conformance from SPEC.md lines, security, concurrency,
  idempotency, TTL edges, change-request regressions, fresh boot, short load). Writes `redteam/` and `docs/REDTEAM.md`;
  `make redteam` reruns it. Runs mid-way and before `/ship` (which now requires it).
- `docs/harness/FAILURE-DRILL.md`: failure modes, the step that catches each, and the human checks that matter most.
- Review flags: every step's reply starts with 🔴 REVIEW CAREFULLY / 🟡 SPOT-CHECK / 🟢 GLANCE AND APPROVE, naming
  exactly what to check. Each command has a default level.
- Spec prompt-injection guard: `harness/rules/spec-safety.md` (always loaded) and `scripts/spec-scan.sh`, run by
  `/spec-to-plan` and `/change-request`, which report "Suspicious spec content".
- `test/human/` for the human's own tests; edits to it are denied in settings.
- `/spec-to-plan` writes a trap list in PLAN.md; `/change-request` adds an old-data test.
### Changed
- `make check` fails on `.only` / `.skip`. The reviewer compares against SPEC.md itself and flags drift
  (out-of-scope edits, weakened tests).

## [0.5.0] — 2026-12-04
### Added
- The "Ready to commit" block ends with "Run /clear before the next step? Yes/No" and a reason (advice only;
  Yes only when everything the next step needs is written to files).
- Optional UI layer, switched on by the spec (no install flag). `/spec-to-plan` decides from SPEC.md whether there
  is a UI, logs it in DECISIONS.md and, if so, writes `docs/SCREENS.md`; that file turns on everything below.
- `/scaffold` creates `web/` (React 19 + Vite + TypeScript + Tailwind + TanStack Query) with a typed API client,
  component tests, Playwright e2e with axe, and an nginx container on :8080 that proxies `/api` to the API.
- `/ui-slice <screen>` command and `harness/rules/ui.md` (states, forms, security, accessibility, tests, screenshots).
- AGENTS.md "Frontend profile"; `make e2e`.
### Changed
- `make check` and the Stop hook also run the web checks when `web/` exists (`SKIP_E2E=1` skips e2e).
- `reviewer`, `/security-review` and `/docs` cover the UI; the fresh-clone proof checks the UI and its proxy.
- "What to test yourself" gives the UI URL, clicks, expected result and a screenshot path.

## [0.4.0] — 2026-12-04
### Changed
- The "Ready to commit" block also lists "What to test yourself": exact API calls with expected status/body,
  UI steps if there is a frontend, or "None".
- The agent no longer commits. `git add`, `git commit` and `git push` are denied in `.claude/settings.json`,
  and every command ends with a "Ready to commit" block (changes, check results, suggested message) for the human to
  review and commit. Defined once in `harness/rules/00-core.md`; AGENTS.md definition of done updated to match.
- `reviewer` reviews the uncommitted work (`git diff HEAD` + untracked files) instead of `HEAD~1`.
- `/ship` asks the human to commit and push, and re-runs the fresh-clone proof after they do.

## [0.3.0] — 2026-12-03
### Changed
- Generic, project-neutral wording throughout.
- `/submit` renamed to `/ship`: a pre-release checklist; chat-log export is now optional.
- AGENTS.md marks Stack / Project structure / Commands as the per-project **profile**.
### Added
- README: "Adapting it to your project" (what to keep, rewrite, swap per app type) and "Scaling up autonomy".

## [0.2.0] — 2026-12-01
### Changed
- Claude Code is now the primary agent. Rules moved to tool-neutral `harness/rules/*.md`, imported by CLAUDE.md
  and indexed in AGENTS.md (which Codex reads natively). Commands moved to `.claude/commands/` with `$ARGUMENTS`.
- Stop hook rewritten for Claude Code (exit 2 blocks finishing while checks fail; skips if nothing changed).
### Added
- `.claude/settings.json` with permission allowlist for npm/make/docker/git; `reviewer` subagent.
- `export-claude-logs.sh` (transcripts → markdown), `export-codex-logs.sh`; sanitizer handles .jsonl.
- `install.sh --cursor` (generate .cursor files from the same sources) and `--codex` (copy prompts to ~/.codex/prompts).

## [0.1.0] — 2026-12-01
### Added
- AGENTS.md, CLAUDE.md, 6 Cursor rules (core, api-contract, security, correctness, testing, docs).
- 10 commands: spec-to-plan, scaffold, slice, change-request, edge-cases, security-review, load-test, docs, submit, intervention.
- Stop hook (lint/typecheck/tests), Makefile, check / fresh-clone / sanitize scripts, k6 template, installer.
