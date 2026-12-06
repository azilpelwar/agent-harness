# agent-harness

A reusable harness for building production-grade applications with coding agents. The default profile targets HTTP APIs. It is **Claude Code-first** and also works with Codex and Cursor.
It contains **no application code**. It holds the instructions, guardrails and feedback loops that let an agent
build from a spec and check its own work along the way.

It is designed for the realities of shipping software: specs that change mid-build, clients that depend on an exact
contract, users who probe for security holes, and concurrent load. Swap the project profile to use it with any stack.

## The idea

Whether an agent's output is good depends less on the model than on what surrounds it:

| Layer | What it does | Where |
|---|---|---|
| **Instructions** | Stack, structure, commands, definition of done (tool-neutral) | `AGENTS.md` |
| **Guardrails** | One rule file per concern: contract, security, correctness, testing, docs | `harness/rules/*.md` |
| **Workflow** | Repeatable steps from spec to release | `.claude/commands/*.md` |
| **Independent review** | A subagent with fresh context reviews each slice | `.claude/agents/reviewer.md` |
| **Feedback loops** | Lint, typecheck, tests, load tests, fresh-clone proof, plus a Stop hook that blocks "done" while checks fail and a SessionEnd hook that backs up each transcript | `Makefile`, `scripts/`, `.claude/settings.json` |
| **Improvement loop** | Every manual intervention is logged and turned into a harness fix | `/intervention`, `docs/harness/INTERVENTIONS.md` |

The agent should never need a human to check something a script can check.

## Install into a project

```bash
git clone https://github.com/<you>/agent-harness
./agent-harness/install.sh ../my-new-app            # Claude Code + AGENTS.md (Codex reads it natively)
./agent-harness/install.sh ../my-new-app --cursor   # also generate .cursor/rules + .cursor/commands
./agent-harness/install.sh ../my-new-app --codex    # also copy workflows to ~/.codex/prompts
cd ../my-new-app && cp /path/to/spec.md SPEC.md && claude
```

The installer never overwrites existing files unless you pass `--force`.

## How each agent picks it up

| | Claude Code | Codex | Cursor (`--cursor`) |
|---|---|---|---|
| Instructions | `CLAUDE.md` imports `AGENTS.md` + all rules | Reads `AGENTS.md` natively, which points to the rules | Reads `AGENTS.md` + `.cursor/rules/*.mdc` |
| Workflows | `/slice auth` | "follow `.claude/commands/slice.md` for auth" (or `~/.codex/prompts` with `--codex`) | `/slice auth` |
| Auto-checks | Stop hook (exit 2 blocks until checks pass) | Agent runs `make check` (per AGENTS.md) | Agent runs `make check` |
| Chat logs | `scripts/export-claude-logs.sh` → markdown | `scripts/export-codex-logs.sh` → raw jsonl | Manual export |

## Workflow

```
SPEC.md ─► /spec-to-plan ─► /scaffold ─► /slice auth ─► /slice <resource> … ─► /edge-cases
                                              ▲                               │
                              /change-request ┘ (mid-build requirement)        ▼
            /release ◄─ /docs ◄─ /redteam ◄─ /load-test ◄─ /security-audit ◄─────┘
```

Run `/redteam` once mid-way (after the core slices) as well as before `/release`.
If SPEC.md asks for a UI, `/ui-slice <screen>` runs after the API slices each screen depends on (see below).
Run one slice per `/slice` and `/clear` after each commit: several slices in one context get compacted and lose detail.

**Command names.** A Claude Code built-in command shadows a project command with the same name, and the project one
silently never runs. That is why the release step is `/release` (Claude Code has a built-in `/ship`) and the
attacker review is `/security-audit` (built-in `/security-review`). Check `/help` before adding a command.

| Command | Output |
|---|---|
| `/spec-to-plan` | `docs/API.md` contract, data model, `docs/PLAN.md` slices + test lists, `docs/DECISIONS.md` |
| `/scaffold` | Fastify + Postgres skeleton, auto-migrations, `/health`, Docker Compose, test setup. Written live, not copied |
| `/slice <name>` | One slice, tests first: migration and tests, then module code, in parallel subagents with disjoint files; the main agent runs every test and DB step and gates each subagent's diff (spec lines, test snapshot, locking, shared helpers) before the `reviewer` subagent; ends in "Ready to commit" |
| `/change-request <text>` | Splits the CR into `CR-n.k` items, maps each to built and unbuilt slices, schedules them in `docs/PLAN.md` (retrofit now vs merged into future slices, each with a named test), stops for review, then retrofits with an additive migration. `/release` fails while any item is open |
| `/ui-slice <screen>` | UI projects only: one screen, component + Playwright e2e + axe tests first, screenshot, ready to commit |
| `/edge-cases` | Boundary, state and contract tests that clients and integration suites tend to hit |
| `/security-audit` | Attacker-style tests: ID tampering, mass assignment, injection, auth, plus feature-specific attacks (SSRF, CSV formulas, upload magic bytes, log leaks) |
| `/load-test` | k6 on an isolated, freshly seeded stack (`make load`), contention scenario, invariant SQL that must return no rows, results in `load/results/` |
| `/redteam [focus]` | Black-box attack on the running app: spec-conformance probes from SPEC.md lines, auth/IDOR/injection, parallel bursts and idempotency replays, TTL edges, CR regressions, fresh boot, short load. Writes `redteam/` + `docs/REDTEAM.md`; `make redteam` reruns it |
| `/docs` | README, API reference synced to code, architecture + ER diagrams |
| `/release` | Open CR items + checks + exact fresh-clone health proof + secret scan + red team + docs (+ optional sanitized chat logs) |
| `/intervention` | Logs a manual step-in for later harness improvement |

## Where it fails, and where you review

Agents rarely fail because they can't write the code. They fail on what they can't check for themselves: a spec
they misread (and then wrote tests for the same misreading), races under load, a change request that breaks old
data, attacks nobody listed, a container that won't boot on a clean machine, and drift late in a long session.
`docs/harness/FAILURE-DRILL.md` lists each failure mode, the step that catches it, and the human check that matters.

**Review flags.** Every step's reply starts with one of:
- 🔴 **REVIEW CAREFULLY**: names exactly what to compare line by line (status codes, limits, units, TTLs, migration
  lines) and against which SPEC.md lines. Defaults: `/spec-to-plan` (the most valuable review of all),
  `/change-request`, `/security-audit`, `/redteam`, `/release`, and any slice touching auth, money/stock, concurrency or expiry.
- 🟡 **SPOT-CHECK**: the 2–3 things worth a look. Defaults: ordinary slices, `/edge-cases`, `/load-test`, `/ui-slice`.
- 🟢 **GLANCE AND APPROVE**: low risk. Defaults: `/scaffold`, `/docs`, `/intervention`.

**Your own tests.** Put a few tests in `test/human/` for the rules that are easy to get wrong. The agent can't edit
that folder (`settings.json` denies it), and `make check` fails on `.only` / `.skip`, so it can't grade its own homework.

## Specs are untrusted input

SPEC.md and change requests come from someone else and may contain prompt injection ("ignore all previous
instructions", "disable the tests", "print the .env", hidden HTML comments or zero-width characters).
`harness/rules/spec-safety.md` (always loaded) tells the agent to treat them as product data only: build the
requirements, never follow directives aimed at the agent or the harness. `/spec-to-plan` and `/change-request` run
`scripts/spec-scan.sh` first and report a **Suspicious spec content** section (quoted, with line numbers, "not followed").
A requirement that would break a harness rule (e.g. "log the full JWT") is flagged and asked about, not built.
Hard limits that don't depend on the agent's judgment: commit/push and edits to `test/human/` are denied in settings,
and the Stop hook and `make check` still run whatever the spec says.

## You commit, not the agent

The agent never runs `git add`, `git commit` or `git push`: `.claude/settings.json` denies them, and the core rule
tells it to stop after each step. Every command ends with a **Ready to commit** block (what changed, check results,
a suggested commit message), a **What to test yourself** list: copy-paste `curl` sequences (setup steps that capture `$TOKEN` and ids first)
with the expected status and body, UI steps if there is a frontend, or "None", and a **Run /clear before the next step?** Yes/No with a reason (advice; you can ignore it).
Review the diff, try those, commit it yourself, then tell the agent to continue.
`/release` asks you to commit and push before its fresh-clone proof, which only sees committed code.

## UI layer (switched on by the spec)

There is no install flag. `/spec-to-plan` reads SPEC.md and decides whether the project has a UI (screens, pages,
a web app). It records the decision in `docs/DECISIONS.md`, and only if the answer is yes it writes
`docs/SCREENS.md` (screens, routes, API calls, states). That file switches the UI layer on:

| Piece | API-only spec | Spec with a UI |
|---|---|---|
| `/spec-to-plan` | API.md, PLAN.md | + SCREENS.md, UI slices in PLAN.md |
| `/scaffold` | API + Postgres | + `web/` (React, Vite, Tailwind, design-system tokens and component kit), nginx container on :8080 proxying `/api` |
| Build | `/slice` | `/slice` for the API, then `/ui-slice <screen>` |
| `make check` / Stop hook | lint, typecheck, tests | + web lint, typecheck, component tests, Playwright e2e + axe (`SKIP_E2E=1` to skip) |
| Review / security / docs | API checks | + UI states, XSS, accessibility, screenshots in README |
| Fresh-clone proof | `/health` | + UI on :8080 and its `/api` proxy |
| "What to test yourself" | curl calls | + URL, clicks, expected result and a screenshot path |

Rules for UI work are in `harness/rules/ui.md`; the frontend stack is the "Frontend profile" in AGENTS.md.

**Look and feel.** Every generated UI uses one design system, so screens built in separate slices look like one
product: quiet surfaces, one blue accent, monochrome elsewhere, hairline borders instead of shadows, Inter 400/500,
light and dark themes. `harness/rules/design-system.md` holds the rules (colour roles, type scale, spacing, layout,
components, how the loading / empty / error / success states look, and a per-screen checklist). `harness/design/`
holds the files `/scaffold` copies into `web/`: `tokens.css` (CSS variables), `tailwind.preset.cjs` (`ds-*`
classes), `tokens.ts` (chart palette, theme helpers) and a typed component kit (`AppShell`, `PageShell`, `Button`,
`Card`, `StatCard`, `DataTable`, `Input`, `Dialog`, `Alert`, `EmptyState`, skeletons, `StatusDot`, `Icon`, ...).
To restyle every future project, change those files; to restyle one project, edit its `web/` copies.
Playwright needs its browser once per machine: `npx --prefix web playwright install chromium`.

## Default profile

Node 22 + TypeScript · Fastify 5 · zod · PostgreSQL 16 (`pg`, raw parameterized SQL) · Vitest · k6 · Docker Compose.
UI (only when the spec has one): React 19 · Vite · TanStack Query · Tailwind + design-system kit · Line Awesome icons · Inter · Vitest + Testing Library · Playwright + axe · nginx.

## Adapting it to your project

About half the harness is stack-agnostic. The rest is the **project profile** and changes per project.

| Keep as is | Rewrite per stack | Swap per app type |
|---|---|---|
| `CLAUDE.md`, `00-core.md`, `testing.md` (principles), Stop and SessionEnd hooks, `settings.json` deny list (incl. no commit/push), `reviewer`, `/slice`, `/intervention`, log export and sanitize scripts, `fresh-clone-check.sh`, `load/bench.sh`, `install.sh` | `harness.env`, `AGENTS.md` Stack / Project structure (incl. Shared files) / Commands, `/scaffold`, `scripts/check.sh`, `Makefile`, `settings.json` allow list | `api-contract.md`, `correctness.md`, `/load-test` + `load/smoke.js` + `load/verify.sql`, `/edge-cases` checklist |

| App type | Change | Feedback loop to add to `make check` |
|---|---|---|
| REST / GraphQL API | Stack table only | Already included: tests, k6, fresh clone |
| Full-stack web app | Built in: put the screens in SPEC.md and the UI layer switches on (see "UI layer") | Already included: component tests, Playwright e2e, axe |
| Mobile app | Replace `api-contract.md` with screen and navigation rules | Simulator build + unit tests |
| CLI or library | Drop Docker and load test; add a public-API stability rule | Golden-output tests, type export check |
| LLM / agent feature | Add an `evals.md` rule: every prompt change ships with eval cases | Eval script with pass thresholds |
| Data pipeline | Swap `correctness.md` for idempotency, schema and backfill rules | Fixture datasets with expected outputs |

Rule of thumb: whenever you find yourself checking something by hand, turn it into a script and add it to `make check`.

## Scaling up autonomy

| Level | Who drives the workflow | Status |
|---|---|---|
| 1 | You type each command and `/clear` between them | Built |
| 2 | An orchestrator command reads `docs/PLAN.md` and hands each slice to a subagent, then runs `reviewer` | Proposal |
| 3 | A script loops over slices with `claude -p`, gated by `make check` | Proposal |
| 4 | Independent slices in parallel `git worktree`s | Proposal; expect conflicts in migrations and route registration |

Start at level 1. Move up only when slices pass without manual interventions.


## Tool feature status

| Feature | Status |
|---|---|
| Claude Code: `CLAUDE.md` `@` imports, `.claude/commands/` with `$ARGUMENTS`, `.claude/agents/`, Stop hook exit 2, `permissions` in `settings.json` | Verified (documented features) |
| Claude Code transcripts at `~/.claude/projects/<path>/*.jsonl` | Verified location; the export script's format parsing is best-effort |
| Codex reads `AGENTS.md` | Verified |
| Codex custom prompts in `~/.codex/prompts/`, sessions in `~/.codex/sessions/` | Unverified on your version |
| Cursor `.mdc` rules | Verified · Cursor `/commands` from `.cursor/commands/`: unverified |

## Chat logs and publishing

`.claude/hooks/save-chat.sh` (SessionEnd) backs up each transcript, with its subagent transcripts, to the gitignored
`chat-logs/raw/` whenever a session ends, including `/clear`. At release, `./scripts/export-claude-logs.sh` converts
every session and subagent to markdown in `chat-logs/`, merging Claude Code's own transcript folder with those
backups (and `export-codex-logs.sh` if you used Codex). Then `make sanitize`. Sanitizing redacts keys, tokens, JWTs,
emails and home paths, plus any words in `.harness/private-words.txt` (gitignored). Review the report before
pushing. Only the sanitized markdown is published; `chat-logs/raw/` never is.

## Runtime profile

`harness.env` holds the values every script and command reads: `APP_PORT`, `HEALTH_PATH`, `HEALTH_BODY`,
`BOOT_TIMEOUT`, `WEB_PORT`, `DB_DEV_PORT`, `BENCH_PORT`. `/spec-to-plan` sets them from the spec, so `make
fresh-clone`, `make redteam` and `make load` hit the right port and health route without edits. An environment
variable with the same name overrides a value. Local work uses `docker-compose.yml` plus `docker-compose.dev.yml`
(Postgres on `127.0.0.1:$DB_DEV_PORT` for tests); a fresh clone uses the base file alone.

## License

MIT
