# Changelog (harness)

## [0.4.0] — 2026-12-04
### Changed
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
