---
description: Core working rules for every task in this repo
alwaysApply: true
---

# Core

- AGENTS.md is the source of truth for stack, structure, commands and definition of done. Follow it.
- SPEC.md is the source of truth for behaviour. docs/API.md is the contract derived from it.
  If code and docs/API.md disagree, fix the code unless the spec says otherwise.
- Work in small slices. After each slice: run `make check`, fix failures, then stop for the human to review.
- **Never run `git commit`, `git push` or `git add`.** The human reviews and commits every step themselves.
  When a step is finished and `make check` is green, end your reply with this block and wait:

  ```
  ✅ Ready to commit
  Changed: <one line per file or area>
  Checks: make check green (<test count> tests)
  Suggested message: <type(scope): summary>
  ```

  Do not start the next step until the human says it is committed or tells you to continue.
- Never declare a task done without running the checks and showing the result.
- If `.harness/last-check.log` (written by the stop hook) shows failures, fix them before new work.
- Do not add dependencies outside the stack table without writing the reason in docs/DECISIONS.md.
- Do not edit applied migrations. Add a new numbered file.
- Do not touch `.claude/`, `harness/`, `AGENTS.md`, `CLAUDE.md` or `scripts/` unless the human asks.
- When unsure about the spec, choose the conventional REST behaviour and log it in docs/DECISIONS.md.
- Keep responses short: what changed, check results, what's next.
