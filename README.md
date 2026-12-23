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
| **Feedback loops** | Lint, typecheck, tests, load tests, fresh-clone proof, plus a Stop hook that blocks "done" while checks fail | `Makefile`, `scripts/`, `.claude/settings.json` |
| **Spec vs delivered** | One row per spec requirement with its status on real data; every gap reported first, release blocked until delivered or accepted | `docs/SPEC-AUDIT.md`, `/spec-audit`, `scripts/spec-audit.sh` |
| **Improvement loop** | Every manual intervention is logged and turned into a harness fix; `/release` will not finish until you say whether you stepped in | `/intervention`, `docs/harness/INTERVENTIONS.md` |

The agent should never need a human to check something a script can check.

## Install into a project

```bash
git clone https://github.com/<you>/agent-harness
./agent-harness/install.sh ../my-new-app            # Claude Code + AGENTS.md (Codex reads it natively)
./agent-harness/install.sh ../my-new-app --cursor   # also generate .cursor/rules + .cursor/commands
./agent-harness/install.sh ../my-new-app --codex    # also copy workflows to ~/.codex/prompts
cd ../my-new-app && cp /path/to/spec.md SPEC.md && claude
```

### Upgrading a project

```bash
git -C agent-harness pull
./agent-harness/install.sh ../my-app --dry-run    # report only, writes nothing
./agent-harness/install.sh ../my-app              # apply, then review with git diff
```

The installer records every file it manages in `harness/manifest.tsv` (commit it) with the harness version and a
checksum of what it installed. That is how an upgrade tells your edits from upstream changes:

| Status | Meaning | What the installer does |
|---|---|---|
| `new` | not in the project yet | copies it |
| `unchanged` | already identical to this version | nothing |
| `updated` | untouched since the last install, changed upstream | replaces it |
| `modified` | you edited it | keeps yours; `--force` replaces it |
| `project-owned` | profile file you edited (`AGENTS.md`, `harness.env`, `Makefile`, `scripts/check.sh`, `.claude/settings.json`, `/scaffold`, `.gitignore`, `docs/harness/INTERVENTIONS.md`, `docs/harness/LESSONS.md`, plus any path or glob listed in `.harness-keep`) | always keeps yours, even with `--force` |
| `obsolete` | installed by the previous version, dropped by this one | reports it; never deletes it |

When a kept file also changed upstream, the new copy goes to `.harness/upgrade/<version>/<path>` (gitignored) for
you to merge, e.g. `diff -u AGENTS.md .harness/upgrade/<version>/AGENTS.md`. Delete obsolete files by hand after
the checklist in `harness/rules/cleanup.md`. A project installed before manifests existed has no record of what was
pristine, so every file that differs is reported as `modified` and kept. Any file that cannot be written is listed
with the OS error and the installer exits 2; it never hides a failed copy. Installer tests: `./tests/install-test.sh`.

### Porting lessons into the template

`/redteam` and `/release` end by asking, for each finding, whether a harness rule or check would have prevented it,
and write the answers to the project's `docs/harness/LESSONS.md`. The project never edits its own `harness/` to
apply them. To port one: read the row, make the change here in `template/` (prefer a check in `scripts/` over a
prose rule), add a test or a run that shows it fails on the original finding, bump the version with a CHANGELOG
entry that names the lesson, and mark the row `[ported <version>]` (or `[declined: <why>]`) in the project. The next
`install.sh` upgrade brings it to every project.

## Writing the spec, and how it shapes the build

- **`SPEC.template.md`** is the spec format: numbered, testable requirements (`FR-n`, `API-n`, `UI-n`, `LLM-n`,
  `MED-n`, `RT-n`, `COST-n`, `PRIV-n`, ...), scope and out of scope, limits, edge cases, acceptance criteria and a runtime profile. No spec yet?
  `/spec-draft "<your idea>"` fills the template, tags every guess `(assumed)` and asks you only what it cannot infer.
  A free-form spec still works: `/spec-to-plan` lists the template sections it leaves empty as open questions.
- **Capabilities** (spec §1 → `CAP_*` in `harness.env`): UI, API, database, auth (including an external identity
  provider) and sign-up policy, LLM, media (image, audio, video, documents, camera, microphone, screen), background
  jobs, realtime (push, or live media sessions with an agent worker), and metering with cost caps. They switch layers on or off everywhere: an API-only app gets no `web/`, a frontend-only
  app no server, `CAP_DB=none` no Postgres; LLM products get `harness/rules/llm.md` (adapter, recorded responses so
  checks never call a live model, `make eval`, cost limits, prompt-injection tests); media products get
  `harness/rules/media.md` (streamed limits, probes, background processing, a storage adapter).
- **Story cards** (`docs/stories/ST-nn-<name>.md`, format in `docs/stories/README.md`): `/spec-to-plan` writes one
  per slice and screen, with acceptance criteria as Given / When / Then rows, each tied to a SPEC line and a named
  test, plus interfaces, files, dependencies, risk and out of scope. `/slice` builds from the card, subagent briefs
  come from it, the gate checks each criterion's test, and `scripts/story-check.sh` (in `make check`) fails when a
  spec id is in no card, a criterion names no test, or a done card's test does not exist.

## How each agent picks it up

| | Claude Code | Codex | Cursor (`--cursor`) |
|---|---|---|---|
| Instructions | `CLAUDE.md` imports `AGENTS.md` + all rules | Reads `AGENTS.md` natively, which points to the rules | Reads `AGENTS.md` + `.cursor/rules/*.mdc` |
| Workflows | `/slice auth` | "follow `.claude/commands/slice.md` for auth" (or `~/.codex/prompts` with `--codex`) | `/slice auth` |
| Auto-checks | Stop hook (exit 2 blocks until checks pass) | Agent runs `make check` (per AGENTS.md) | Agent runs `make check` |
| Auto mode | `/autopilot` or `make auto` | "follow `.claude/commands/autopilot.md`" (steps run in sequence, no subagents) | Same as Codex |

## Two modes: human in the loop, or auto

| | Human in the loop (default) | Auto mode |
|---|---|---|
| Start | Type each command: `/spec-to-plan`, `/scaffold`, `/slice auth`, ... | `/autopilot` in Claude Code, or `make auto` (headless `claude -p`, one fresh session per step) |
| Who decides | You answer open questions and read every review flag | An orchestrator plays your part: the `product-owner` subagent answers product questions (spec gaps, UI choices, missing pieces, priorities), `reviewer` subagents do the 🔴 / 🟡 reviews |
| Commits | You review and commit each step | Local checkpoint commits on an `auto/<timestamp>` branch after `make check` passes. Never pushed; you merge |
| When it waits for you | After every step | Once at the start, and only if the preflight finds a required key, login or signup missing. Mid-run only for a true blocker |
| Record | Your commits, `docs/DECISIONS.md`, `/intervention` | Plus `docs/auto/`: `AUTO-DECISIONS.md` (every call, with options, reason, confidence), `BLOCKERS.md`, `RUN.md`, `REPORT.md` |

Human-in-the-loop mode is unchanged: none of the auto-mode files load unless you start auto mode.

**How auto mode runs** (`.claude/commands/autopilot.md`, rules in `harness/rules/auto-mode.md`):
1. **Preflight.** Reads SPEC.md and writes `docs/auto/PREFLIGHT.md`: every API key, login, signup, paid plan, OAuth
   app, domain or device the build could need, each marked `required` or `optional` with the local alternative it
   will build instead (console mailer, fake payment provider, local store). It stops only if a `required` item is
   missing from `.env`. Put the values in `.env` and run it again.
2. **Plan.** `/spec-to-plan`, then a `reviewer` pass of the contract against SPEC.md line by line and a
   `product-owner` answer per open question, in parallel. Writes the step queue to `docs/auto/STATE.md`.
3. **Build.** Every step in order: `/scaffold`, each `/slice` (with its own parallel waves), `/ui-slice` screens and
   test-only hardening steps in parallel groups when their files don't overlap, mid-way `/redteam`, `/edge-cases`,
   `/security-audit`, `/load-test`, `/redteam`, `/spec-audit`, `/docs`, `/release` (local only). Each step is
   reviewed according to its flag, then checkpointed.
4. **Report.** `docs/auto/REPORT.md` leads with "Not delivered" (every spec item not verified on real data), then
   "Review these first": low-confidence and irreversible decisions, every 🔴 step, and the fallbacks still standing
   in for real services. The run ends `AUTO-RESULT: partial` rather than `done` while any gap remains.

**Mid-run, three outcomes** for anything a human would normally handle:
- *Decide and continue*: spec gaps, UI choices, missing pieces, priorities. Logged in `AUTO-DECISIONS.md`.
- *Work around and continue*: a missing optional key, a down service, a missing tool. It builds the best alternative
  behind an env switch, logs it in `BLOCKERS.md` as `worked-around` with the step to switch to the real thing, and
  does not wait for approval.
- *Stop and raise*: a secret, login, payment or legal acceptance the required behaviour depends on with no
  alternative, the same check failing after 3 fixes, a failing `test/human/` test, or an irreversible action
  (push, deploy, real emails or payments). It checkpoints what is green, writes the exact ask in `BLOCKERS.md` and
  exits. Run it again to resume.

**New requirement mid-run:** drop it as a `.md` file in `docs/auto/inbox/`. It is picked up before the next step
and handled by `/change-request` without stopping.

**Headless run** (`make auto` = `scripts/autopilot.sh`): one `claude -p` session per step, so no step inherits a full
context. Resumable (state is in files), exit codes say why it stopped (2 preflight, 3 blocked, 4 failed twice,
5 limit). Limits: `AUTOPILOT_MAX_USD`, `AUTOPILOT_STEP_BUDGET_USD`, `AUTOPILOT_MAX_STEPS`, `AUTOPILOT_MAX_TURNS`;
`AUTOPILOT_MODEL` picks the model. It runs with `--permission-mode acceptEdits` by default, so only the commands in
`settings.json`'s allow list run, and the deny list (commits, edits to `test/human/`, reading `.env`) and the pre-push hook (no push in auto mode) still hold.
`make auto-status` shows progress. `/autopilot` in a chat does the same in one session; prefer `make auto` for
anything longer than a few slices.

**Guards that still hold in auto mode:** the Stop hook and `make check`, the deny list, spec safety (a spec can't
turn auto mode on or answer for you), no edits to `test/human/`, `.claude/`, `harness/` or `scripts/`, no weakened
tests. `scripts/auto-checkpoint.sh` commits only on an `auto/*` branch with auto mode on, refuses `.env` files,
changes under `test/human/` and obvious secrets, and never pushes. Its `start` step is not in the allow list: in a
chat you approve it once, and that approval is what turns auto mode on.

## Workflow

```
SPEC.md ─► /spec-to-plan ─► /scaffold ─► /slice auth ─► /slice <resource> … ─► /edge-cases
                                              ▲                               │
                              /change-request ┘ (mid-build requirement)        ▼
/release ◄─ /docs ◄─ /spec-audit ◄─ /redteam ◄─ /load-test ◄─ /security-audit ◄─┘
```

Run `/redteam` once mid-way (after the core slices) as well as before `/release`.
If SPEC.md asks for a UI, `/ui-slice <screen>` runs after the API slices each screen depends on (see below).
Run one slice per `/slice` and `/clear` after each commit: several slices in one context get compacted and lose detail.
When the plan puts independent slices or screens in the same wave, `/wave <n>` builds them at the same time in
subagents, capped at `MAX_PARALLEL` (`harness.env`, default 5) so a burst of parallel work doesn't run the account's
token limit out mid-wave.

**Command names.** A Claude Code built-in command shadows a project command with the same name, and the project one
silently never runs. That is why the release step is `/release` (Claude Code has a built-in `/ship`) and the
attacker review is `/security-audit` (built-in `/security-review`). Check `/help` before adding a command.

| Command | Output |
|---|---|
| `/spec-to-plan` | `docs/API.md` contract, data model, `docs/PLAN.md` slices in risk-first order (auth, then the core path hardest under concurrency) + test lists + Parallel plan (waves of independent items, max `MAX_PARALLEL`), `docs/DECISIONS.md` with every ambiguity as an open question for you, `docs/SPEC-AUDIT.md` inventory |
| `/scaffold` | Fastify + Postgres skeleton, auto-migrations, `/health`, Docker Compose, test setup. Written live, not copied |
| `/slice <name>` | One slice, tests first: migration and tests, then module code, in parallel subagents with disjoint files; the main agent runs every test and DB step and gates each subagent's diff (spec lines, test snapshot, locking, shared helpers) before the `reviewer` subagent; ends in "Ready to commit" |
| `/wave <n>` | Every slice or screen in one wave of the plan's Parallel plan at once: one subagent per item, at most `MAX_PARALLEL` (default 5), shared files and migration numbers handled by the main agent first, then the same per-item gate and review as `/slice` |
| `/change-request <text>` | Splits the CR into `CR-n.k` items, maps each to built and unbuilt slices, schedules them in `docs/PLAN.md` (retrofit now vs merged into future slices, each with a named test), stops for review, then retrofits with an additive migration. `/release` fails while any item is open |
| `/ui-slice <screen>` | UI projects only: one screen, component + Playwright e2e + axe tests first, a local screenshot of that screen for the design checklist (never committed), ready to commit |
| `/edge-cases` | Boundary, state and contract tests that clients and integration suites tend to hit |
| `/security-audit` | Attacker-style tests written by a fresh-context subagent (not the builder): ID tampering, mass assignment, injection, auth, feature-specific attacks (SSRF, CSV formulas, upload magic bytes, log leaks) and functional abuse (`harness/rules/abuse.md`) |
| `/load-test` | k6 on an isolated, freshly seeded stack (`make load`), contention scenario, invariant SQL that must return no rows, results in `load/results/`; at release, a capacity ladder at 1x/2x/4x/8x of the spec's expected peak (`make load LADDER=1`) that fails under 2x headroom |
| `/redteam [focus]` | Black-box attack on the running app, written by an isolated attacker session that sees only the spec and the app (`scripts/attack-sandbox.sh`, `make attack`): spec-conformance probes from SPEC.md lines, auth/IDOR/injection, parallel bursts and idempotency replays, TTL edges, CR regressions, abuse (LLM cost and scope, scraping, farming, quotas), fresh boot, short load. Writes `redteam/` + `docs/REDTEAM.md`; `make redteam` reruns it |
| `/spec-audit` | Every spec requirement checked against the running app on real data: `delivered` with evidence, or `fixture-only` / `partial` / `worked-around` / `missing` / `deferred`. Reply opens with "Not delivered"; README known limitations list the same gaps |
| `/deps [package]` | Dependabot PRs, alerts and `npm audit`: security fixes and safe minors in one change behind a full check, majors as story cards, high or critical alerts never ignored without you |
| `/docs` | README, API reference synced to code, architecture + ER diagrams |
| `/release` | Spec audit gate + open CR items + checks + exact fresh-clone health proof + secret scan + red team + capacity ladder + docs + asks whether you stepped in manually and stays unfinished until you answer (`scripts/interventions-check.sh`) |
| `/intervention` | Logs a manual step-in for later harness improvement |
| `/autopilot [preflight\|status\|step <id>]` | Auto mode: preflight checklist, then the whole workflow above with an orchestrator standing in for you (see "Two modes") |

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

**Spec vs delivered.** Tests come from the agent's own reading and often run on fixtures, so a build can be all
green while a feature has no real data behind it. `/spec-to-plan` writes `docs/SPEC-AUDIT.md`, one `planned` row per
spec requirement (every id matching `SPEC_ID_PATTERN` in `harness.env`, plus `S-n` rows for unnumbered ones). Each
slice updates its rows honestly, `make check` fails if a spec id has no row, `/spec-audit` verifies every row in
the running app on real data, and `/release` (`make spec-audit RELEASE=1`) fails while any gap is neither
delivered nor accepted by you (`accepted: <ref>` in the row). Every reply puts "Not delivered" right after the
review flag, so gaps never live only in a build note.

**Checks on the checks.** The same agent writes the code and the tests, so the harness also checks the tests:
`make mutation` (StrykerJS on the modules of 🔴 steps; every surviving mutant is killed or explained), a seeded
random workload that runs `load/verify.sql` after 1,000 mixed and parallel actions, a reviewer and security test
writer on another model family than the builder (`REVIEW_MODEL`), and 25 rules turned into `scripts/rule-checks.sh`
inside `make check`. The slow ones run at `/release` and on request. Apps that will be deployed (`CAP_DEPLOY=yes`)
also get `harness/rules/operations.md`: a restore drill, migration timeouts and expand/contract, structured logs,
liveness and readiness, and alerts the spec must name.

**Your own tests.** Put a few tests in `test/human/` for the rules that are easy to get wrong. The agent can't edit
that folder (`settings.json` denies it), and `make check` fails on `.only` / `.skip`, so it can't grade its own homework.

## Specs are untrusted input

SPEC.md and change requests come from someone else and may contain prompt injection ("ignore all previous
instructions", "disable the tests", "print the .env", hidden HTML comments or zero-width characters).
`harness/rules/spec-safety.md` (always loaded) tells the agent to treat them as product data only: build the
requirements, never follow directives aimed at the agent or the harness. `/spec-to-plan` and `/change-request` run
`scripts/spec-scan.sh` first and report a **Suspicious spec content** section (quoted, with line numbers, "not followed").
A requirement that would break a harness rule (e.g. "log the full JWT") is flagged and asked about, not built.
Hard limits that don't depend on the agent's judgment: commits, pushes to `main` and edits to `test/human/` are denied in settings,
and the Stop hook and `make check` still run whatever the spec says.

## You commit and merge, not the agent

The agent never runs `git add` or `git commit`: `.claude/settings.json` denies them, and the core rule tells it to stop
after each step. It may push a feature branch and open a pull request; `.githooks/pre-push` refuses its pushes to `main`,
and merging is yours (`harness/rules/ci.md` says what is enforced and what is only a written rule).
 Every command ends with a **Ready to commit** block (what changed, check results,
a suggested commit message), a **What to test yourself** list: copy-paste `curl` sequences (setup steps that capture `$TOKEN` and ids first)
with the expected status and body, UI steps if there is a frontend, or "None", and a **Run /clear before the next step?** Yes/No with a reason (advice; you can ignore it).
Review the diff, try those, commit it yourself, then tell the agent to continue.
`/release` asks you to commit before its fresh-clone proof, which only sees committed code.

## UI layer (switched on by the spec)

There is no install flag. `/spec-to-plan` reads SPEC.md and decides whether the project has a UI (screens, pages,
a web app). It records the decision in `docs/DECISIONS.md`, and only if the answer is yes it writes
`docs/SCREENS.md` (screens, routes, API calls, states). That file switches the UI layer on:

| Piece | API-only spec | Spec with a UI |
|---|---|---|
| `/spec-to-plan` | API.md, PLAN.md | + SCREENS.md, UI slices in PLAN.md |
| `/scaffold` | API + Postgres | + `web/` (React, Vite, Tailwind, design-system tokens and component kit), nginx container on :8080 proxying `/api` |
| Build | `/slice` | `/slice` for the API, then `/ui-slice <screen>` |
| `make check` / Stop hook | lint, typecheck, Prettier check, tests | + web lint, typecheck, component tests, Playwright e2e + axe + overflow check (`SKIP_E2E=1` to skip) |
| Review / security / docs | API checks | + UI states, XSS, accessibility; no screenshots in git (a short visual report instead) |
| Fresh-clone proof | `/health` | + UI on :8080 and its `/api` proxy |
| "What to test yourself" | curl calls | + URL, clicks, expected result and a 2–4 line visual check of the changed screens |
| Pixel baselines (only when the spec asks) | — | made and checked only in the pinned Playwright image (`make visual`, the image CI uses); at milestones and in CI, not in each step's gate |

Rules for UI work are in `harness/rules/ui.md`; the frontend stack is the "Frontend profile" in AGENTS.md.

**Look and feel.** Every generated UI uses one design system, so screens built in separate slices look like one
product: quiet surfaces, one blue accent, monochrome elsewhere, hairline borders instead of shadows, Inter 400/500,
light and dark themes. `harness/rules/design-system.md` holds the rules (colour roles, type scale, spacing, layout,
components, how the loading / empty / error / success states look, and a per-screen checklist). `harness/design/`
holds the files `/scaffold` copies into `web/`: `tokens.css` (CSS variables), `tailwind.preset.cjs` (`ds-*`
classes), `tokens.ts` (chart palette, theme helpers) and a typed component kit (`AppShell`, `PageShell`, `Button`,
`Card`, `StatCard`, `DataTable`, `Input`, `Dialog`, `ChipGroup`, `Combobox`, `Popover`/`Menu`, toasts, `BarList`,
`DescriptionList`, `Alert`, `EmptyState`, skeletons, `StatusDot`, `Icon`, ...).
To restyle every future project, change those files; to restyle one project, edit its `web/` copies.
Playwright needs its browser once per machine: `npx --prefix web playwright install chromium`.

## Default profile

Node.js LTS + TypeScript · Fastify · zod · PostgreSQL (`pg`, raw parameterized SQL) · Vitest · k6 · Docker Compose.
Versions are not pinned in the harness: `/spec-to-plan` looks up the current LTS / stable release of each tool and
records it in the project's docs/PLAN.md Versions table (`harness/rules/versions.md`).
UI (only when the spec has one): React 19 · Vite · TanStack Query · Tailwind + design-system kit · Line Awesome icons · Inter · Vitest + Testing Library · Playwright + axe · nginx.

## Adapting it to your project

About half the harness is stack-agnostic. The rest is the **project profile** and changes per project.

| Keep as is | Rewrite per stack | Swap per app type |
|---|---|---|
| `CLAUDE.md`, `00-core.md`, `testing.md` (principles), Stop hook, `settings.json` deny list (incl. no commit, no merge), `reviewer`, `/slice`, `/intervention`, `fresh-clone-check.sh`, `load/bench.sh`, `install.sh` | `harness.env`, `AGENTS.md` Stack / Project structure (incl. Shared files) / Commands, `/scaffold`, `scripts/check.sh`, `Makefile`, `settings.json` allow list | `api-contract.md`, `correctness.md`, `/load-test` + `load/smoke.js` + `load/verify.sql`, `/edge-cases` checklist |

| App type | Change | Feedback loop to add to `make check` |
|---|---|---|
| REST / GraphQL API | Stack table only | Already included: tests, k6, fresh clone |
| Full-stack web app | Built in: put the screens in SPEC.md and the UI layer switches on (see "UI layer") | Already included: component tests, Playwright e2e, axe |
| Mobile app | Replace `api-contract.md` with screen and navigation rules | Simulator build + unit tests |
| CLI or library | Drop Docker and load test; add a public-API stability rule | Golden-output tests, type export check |
| LLM / agent feature | Add an `evals.md` rule: every prompt change ships with eval cases | Eval script with pass thresholds |
| Data pipeline | Swap `correctness.md` for idempotency, schema and backfill rules | Fixture datasets with expected outputs |

Rule of thumb: whenever you find yourself checking something by hand, turn it into a script and add it to `make check`.

**Speed.** `make check` runs independent checks in parallel, logs each phase's duration to `.harness/timings.log`, and
reuses its last full pass when nothing changed (fingerprint of the working tree, installed deps and env, from
`scripts/fingerprint.sh`), so the Stop hook and auto-mode checkpoints never re-run a green suite on the same code.
Checks are sized to the change: a step's gate runs only the tests its change can reach (`scripts/affected-tests.sh`);
the full suite, the full e2e run and pixel baselines run at milestones (before red team, spec audit and release), in
CI on every pull request (and before one is opened), and when you ask. A merge does not repeat them when `main` ends up
with exactly the code the pull request tested (`harness/rules/ci.md`). `FULL_VERIFY` and `FULL_EVERY` in `harness.env` bring back a background
full verify after each wave or slice, or a full run every N commits, if a project wants them. `FORCE=1
CHECK_SCOPE=full make check` runs everything; `/release` and CI always do. Review screenshots are local and opt-in
(`SCREENSHOTS=1`), never committed; replies carry a short report instead. Subagents use only the model families in `MODEL_TIERS`, at the
coordinator's tier or one below (`harness/rules/models.md`).

## Scaling up autonomy

| Level | Who drives the workflow | Status |
|---|---|---|
| 1 | You type each command and `/clear` between them (human in the loop) | Built |
| 2 | `/autopilot` runs every step in one session; `product-owner` and `reviewer` subagents stand in for you | Built |
| 3 | `make auto` loops over the steps with `claude -p`, one fresh session per step, gated by `make check` checkpoints | Built |
| 4 | Independent API slices in parallel `git worktree`s | Proposal; expect conflicts in migrations and route registration. Auto mode parallelises only steps with disjoint files |

Start at level 1 on a new kind of project. Move to auto mode when slices pass without manual interventions, then
read `docs/auto/REPORT.md` and the branch diff as carefully as you would have read each step.


## Tool feature status

| Feature | Status |
|---|---|
| Claude Code: `CLAUDE.md` `@` imports, `.claude/commands/` with `$ARGUMENTS`, `.claude/agents/`, Stop hook exit 2, `permissions` in `settings.json` | Verified (documented features) |
| Codex reads `AGENTS.md` | Verified |
| Codex custom prompts in `~/.codex/prompts/` | Unverified on your version |
| Cursor `.mdc` rules | Verified · Cursor `/commands` from `.cursor/commands/`: unverified |

## Runtime profile

`harness.env` holds the values every script and command reads: `APP_PORT`, `HEALTH_PATH`, `HEALTH_BODY`,
`BOOT_TIMEOUT`, `WEB_PORT`, `DB_DEV_PORT`, `BENCH_PORT`, plus `SPEC_FILES` and `SPEC_ID_PATTERN` for the spec audit and `MAX_PARALLEL` (default 5) for parallel subagents. `/spec-to-plan` sets them from the spec, so `make
fresh-clone`, `make redteam` and `make load` hit the right port and health route without edits. An environment
variable with the same name overrides a value. Local work uses `docker-compose.yml` plus `docker-compose.dev.yml`
(Postgres on `127.0.0.1:$DB_DEV_PORT` for tests); a fresh clone uses the base file alone.

Project-specific `make` targets (a data pipeline, an approval step, a data-coverage checker) go in `Makefile.local`,
which the harness Makefile includes. It is the project's file: agents may edit it and harness updates never touch it.
`/scaffold` also copies CI from `harness/templates/github/` (`make check` plus a gitleaks secret scan on every PR,
a weekly `npm audit` and image scan, monthly Dependabot), and `/redteam` starts from `harness/templates/redteam/run.mjs`.

## Built with this

Apps built with this harness. Each project carries its own copy of the template as it was when that project
started (and whatever it changed locally), so the copies differ from each other and from this repo.

- [TicketDrop](https://github.com/azilpelwar/ticketdrop): event-ticketing backend API with seat holds, idempotent
  orders and no overselling under concurrent load.
- [Gatehouse](https://github.com/azilpelwar/gatehouse): ticketing API for event organizers: teams, inventory,
  orders, waitlists, check-in, refunds and signed webhooks.
- [GTA Atlas](https://github.com/azilpelwar/gta-atlas): bilingual map for comparing neighbourhoods across the
  Greater Toronto Area on public data.
- [Stepwise](https://github.com/azilpelwar/stepwise): animated, step-by-step explanations of classic
  coding-interview problems.
- [Pulsewise](https://github.com/azilpelwar/pulsewise): health app whose first module, FormCoach, coaches exercise
  form (in progress).

## License

MIT
