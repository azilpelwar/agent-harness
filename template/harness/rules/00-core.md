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

  What to test yourself:
  API: <exact command, e.g. curl -s -X POST localhost:3000/... -H 'content-type: application/json' -d '{...}'>
       → expect <status> and <key fields of the body>
  UI:  open <http://localhost:8080/route>, <clicks to try> → expect <what appears>
       Screenshot: .harness/screenshots/<screen>.png   (only if docs/SCREENS.md exists)
  (or "None — covered by automated tests" if nothing changed that a person can see or call)

  Run /clear before the next step? <Yes|No> — <one-line reason>
  ```

  For "What to test yourself", list only what a person should try by hand: new or changed endpoints
  (one happy-path call and one error call each, runnable as written against `docker compose up`,
  including how to get a token if auth is needed), visible UI changes, and anything you could not
  verify automatically. Keep it short; don't repeat what the tests already prove.

  For "Run /clear before the next step?": say **Yes** when this step is finished and everything the next step
  needs is in files (code, docs/PLAN.md, docs/DECISIONS.md, SCREENS.md). A fresh context then starts the next
  step cleanly and costs fewer tokens. Say **No** when the next step depends on something that lives only in this
  chat (an unanswered question, a half-done fix, a decision not yet written down), and name it. Before you say
  Yes, write anything the next step needs into the right file. This is advice only: the human may not clear.
  If they continue without clearing, carry on normally and do not ask again.

  Do not start the next step until the human says it is committed or tells you to continue.
- Never declare a task done without running the checks and showing the result.
- If `.harness/last-check.log` (written by the stop hook) shows failures, fix them before new work.
- Do not add dependencies outside the stack table without writing the reason in docs/DECISIONS.md.
- Do not edit applied migrations. Add a new numbered file.
- Do not touch `.claude/`, `harness/`, `AGENTS.md`, `CLAUDE.md` or `scripts/` unless the human asks.
- When unsure about the spec, choose the conventional REST behaviour and log it in docs/DECISIONS.md.
- Keep responses short: what changed, check results, what's next.
