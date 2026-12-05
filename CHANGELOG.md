# Changelog (harness)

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
