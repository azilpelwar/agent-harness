---
description: "Pre-release checklist: open change requests, checks, fresh-clone proof, secret scan, red team, docs, chat logs"
---

# /release

Pre-release checklist. Stop and report at the first failure.
(Named `/release`, not `/ship`: Claude Code has a built-in `/ship`, and a built-in command shadows a project command
with the same name, so a project `/ship` silently never runs.)

0. Change requests: every `- [ ]` under `## CR integration` in docs/PLAN.md is ticked and its named test exists
   and passes (`grep -n -- '- \[ \] CR-' docs/PLAN.md` returns nothing). Any open item is a FAIL: list them with
   the slice each one waits for.
1. `make check` — green.
2. `make fresh-clone` — clones the repo into a temp dir, runs only `docker compose up`, and requires the exact health
   response from `harness.env` within `BOOT_TIMEOUT` (build included). This proves "starts with only docker compose
   up". If it fails, fix and repeat.
3. Secrets: `git grep -nIiE "(sk-|ghp_|AKIA|BEGIN .*PRIVATE KEY)"` returns nothing.
3b. Red team: `docs/REDTEAM.md` is newer than the last code change and `make redteam` passes. If not, run `/redteam` first.
4. Docs: README quick start works when followed literally. `/docs` was run after the last code change.
5. Chat logs (only if this project publishes them): run `./scripts/export-claude-logs.sh` (and/or
   `export-codex-logs.sh`). It converts every session to markdown in `chat-logs/`, subagent transcripts included,
   from Claude Code's transcript folder plus the `chat-logs/raw/` backups the SessionEnd hook saved at each `/clear`.
   Then `make sanitize` and review its report. Only the sanitized `.md` files are published; `chat-logs/raw/` stays
   gitignored (raw transcripts hold full tool output). The session running `/release` is exported too, up to now.
5b. Interventions: if `docs/harness/INTERVENTIONS.md` has no entries but the human stepped in during the build
   (pasted fix instructions, interrupted a run, fixed something by hand), list those moments from the chat logs and
   ask whether to log them with `/intervention`.
Start the reply with the review flag at 🔴 REVIEW CAREFULLY: the pass/fail of each item above, docs/REDTEAM.md
   accepted risks, and the README quick start (try it yourself).
6. Do not commit or push. If `git status` is not clean, list the uncommitted files, give a suggested
   commit message, and ask the human to commit and push; `make fresh-clone` only tests committed code,
   so re-run step 2 after they commit. When clean, print the remote URL and the final commit hash.
