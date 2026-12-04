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
                       /ship ◄─ /docs ◄─ /load-test ◄─ /security-review ◄─────┘
```

| Command | Output |
|---|---|
| `/spec-to-plan` | `docs/API.md` contract, data model, `docs/PLAN.md` slices + test lists, `docs/DECISIONS.md` |
| `/scaffold` | Fastify + Postgres skeleton, auto-migrations, `/health`, Docker Compose, test setup. Written live, not copied |
| `/slice <name>` | One slice, tests first, reviewed by the `reviewer` subagent, ending in "Ready to commit" |
| `/change-request <text>` | Impact analysis, additive migration, tests, docs and changelog as one change, ready to commit |
| `/edge-cases` | Boundary, state and contract tests that clients and integration suites tend to hit |
| `/security-review` | Attacker-style tests: ID tampering, mass assignment, injection, auth |
| `/load-test` | k6 run with a contention scenario plus a data-integrity SQL check |
| `/docs` | README, API reference synced to code, architecture + ER diagrams |
| `/ship` | Checks + fresh-clone proof + secret scan + docs check (+ optional sanitized chat logs) |
| `/intervention` | Logs a manual step-in for later harness improvement |

## You commit, not the agent

The agent never runs `git add`, `git commit` or `git push`: `.claude/settings.json` denies them, and the core rule
tells it to stop after each step. Every command ends with a **Ready to commit** block (what changed, check results,
a suggested commit message). Review the diff, commit it yourself, then tell the agent to continue.
`/ship` asks you to commit and push before its fresh-clone proof, which only sees committed code.

## Default profile

Node 22 + TypeScript · Fastify 5 · zod · PostgreSQL 16 (`pg`, raw parameterized SQL) · Vitest · k6 · Docker Compose.

## Adapting it to your project

About half the harness is stack-agnostic. The rest is the **project profile** and changes per project.

| Keep as is | Rewrite per stack | Swap per app type |
|---|---|---|
| `CLAUDE.md`, `00-core.md`, `testing.md` (principles), Stop hook, `settings.json` deny list (incl. no commit/push), `reviewer`, `/slice`, `/intervention`, log export and sanitize scripts, `install.sh` | `AGENTS.md` Stack / Project structure / Commands, `/scaffold`, `scripts/check.sh`, `Makefile`, `settings.json` allow list | `api-contract.md`, `correctness.md`, `/load-test` + `load/smoke.js`, `/edge-cases` checklist |

| App type | Change | Feedback loop to add to `make check` |
|---|---|---|
| REST / GraphQL API | Stack table only | Already included: tests, k6, fresh clone |
| Full-stack web app | Add a `ui.md` rule (components, accessibility, loading/error states); scaffold the frontend | Playwright end-to-end tests |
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

Run `./scripts/export-claude-logs.sh` (and `export-codex-logs.sh` if you used Codex), then `make sanitize`.
Sanitizing redacts keys, tokens, JWTs, emails and home paths, plus any words in `.harness/private-words.txt` (gitignored).
Review the report before pushing.

## License

MIT
