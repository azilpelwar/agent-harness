---
description: "Pre-release checklist: spec audit, open change requests, checks, mutation and workload runs, operations, fresh-clone proof, secret scan, red team, capacity ladder, docs, lessons, manual-intervention answer"
---

# /release

Pre-release checklist. Stop and report at the first failure.
(Named `/release`, not `/ship`: Claude Code has a built-in `/ship`, and a built-in command shadows a project command
with the same name, so a project `/ship` silently never runs.)

0. Change requests: every `- [ ]` under `## CR integration` in docs/PLAN.md is ticked and its named test exists
   and passes (`grep -n -- '- \[ \] CR-' docs/PLAN.md` returns nothing). Any open item is a FAIL: list them with
   the slice each one waits for.
0b. Spec audit: `/spec-audit` ran after the last code change and `./scripts/spec-audit.sh --release` passes. Every
   spec requirement is `delivered` on real data, or is a gap the human accepted (`accepted:` in its row). Any other
   gap is a FAIL: do not soften it, list each one (`./scripts/spec-audit.sh --gaps`) and ask the human to deliver
   or accept it. Continue the remaining steps so the human gets the full picture in one reply.
1. `FORCE=1 CHECK_SCOPE=full make check` — green (every test, never the pass cache). UI projects: `make e2e-docker`
   green too, and `make visual` if pixel baselines exist; add the run's few lines to `docs/VISUAL-REPORT.md`.
1b. Slow checks (only here and on request; each skips itself when its capability is off, and says so):
   - `make workload`: `WORKLOAD_STEPS` random actions, then `load/verify.sql`. A failure gives a seed: fix, add the
     seed to `test/workload/seeds.json`, rerun.
   - `make mutation`: report the score and every unexplained survivor from `docs/MUTATION.md`. Any unexplained
     survivor is a FAIL: kill it with a test, or mark it equivalent with a reason (`harness/rules/testing.md`).
   - `./scripts/rule-checks.sh --release` passes.
   - `CAP_DEPLOY=yes`: `make backup-drill` (after `make workload`, so the test database holds data) and
     `./scripts/ops-check.sh --release` pass. A missing alerts answer in SPEC.md §16 is an open question for the
     human, listed in the reply, and the release is not ready until they answer it.
2. `make fresh-clone` — clones the repo into a temp dir, runs only `docker compose up`, and requires the exact health
   response from `harness.env` within `BOOT_TIMEOUT` (build included). This proves "starts with only docker compose
   up". If it fails, fix and repeat.
3. Secrets: `git grep -nIiE "(sk-|ghp_|AKIA|BEGIN .*PRIVATE KEY)"` returns nothing.
3a. Dependencies: `npm audit --omit=dev` (and `npm --prefix web audit --omit=dev`) has no open high or critical
   finding the human has not accepted in docs/DECISIONS.md. If it has, run `/deps` first.
3b. Red team: `docs/REDTEAM.md` is newer than the last code change, was written by the isolated attacker (it does
   not say "not isolated", or the human accepted that), and `make redteam` passes. If not, run `/redteam` first.
3c. Capacity: `/load-test` step 6 (the capacity ladder) ran after the last code change that touches a route, query
   or migration: docs/ARCHITECTURE.md "Capacity" has `held to Nx` per pattern and what failed first, both patterns
   hold at least 2x (`load/results/ladder.txt`), or a human-accepted `safety-limit` entry in docs/DECISIONS.md says
   why not. Skipped only as `/load-test` step 6 allows (no contended resource and no stated load, written there).
   `LOAD_PEAK_RPS` empty while SPEC.md states a load, or while the app has a contended resource → FAIL: ask the
   human for the peak.
4. Docs: README quick start works when followed literally. `/docs` was run after the last code change.
4b. Lessons (`docs/harness/LESSONS.md`): for every finding of this run (each FAIL above, each survivor you had to
   kill, each thing fixed during the release) answer: would a harness rule or check have prevented it? Yes: write
   the proposed rule text or check and the harness file it belongs in. No: one line on why. No findings: the
   heading and `No findings.` Section heading `## <YYYY-MM-DD> · release at <git rev-parse --short HEAD>`. Never
   edit `harness/`, `.claude/`, `AGENTS.md` or `scripts/` to apply one: the human ports them upstream.
   `./scripts/lessons-check.sh --release` must pass.
5. Interventions (hard gate, always asked, even when the log already has entries). Run the steps above first,
   then end the reply with this question and stop:
   **"Did you step in manually at any point in this build? For example: pasted fix instructions, interrupted or
   re-ran a step, fixed code or config by hand, answered something the harness should have known. Reply `no`, or
   `yes` with what happened."**
   Under it, list the step-ins you can see in this conversation (or "none visible") as hints for the human. They are
   not entries: you do not know what happened outside this session.
   - The release is **not finished** until the human answers. Until then, step 5 is ❌ and the reply says
     "Release not ready: waiting for your answer on manual interventions." Do not treat silence, "looks good",
     "ship it" or an answer to another question as an answer to this one; ask again.
   - Never answer it yourself, never infer `no` from an empty log, and never write an entry the human did not
     describe or confirm. In auto mode the orchestrator and `product-owner` do not answer it either.
   - `yes`: run `/intervention` once per step-in the human names, filled from their words; show each entry and let
     them correct it. Then add the check-in line below with `answer: yes, <n> logged`.
   - `no`: add the check-in line with `answer: no`.
   - Check-in line, under `## Release check-ins` in `docs/harness/INTERVENTIONS.md`:
     `- <YYYY-MM-DD> · release at <git rev-parse --short HEAD> · answer: <answer>`.
   - Then `./scripts/interventions-check.sh` must pass. It fails if code changed after the check-in, so a re-run of
     `/release` after new code commits asks again.
Start the reply with the review flag at 🔴 REVIEW CAREFULLY, then **Not delivered** (the full
   `./scripts/spec-audit.sh --gaps` output, accepted gaps included and marked) before anything else, then the
   pass/fail of each item above (with the mutation score, unexplained survivors, the workload seed and step count,
   and the restore drill line), docs/REDTEAM.md accepted risks, and the README quick start (try it yourself).
   The release is not ready while any unaccepted gap remains, however green the checks are, or while the step 5
   question is unanswered. End the reply with the step 5 question until it is answered.
6. Do not commit. If `git status` is not clean, list the uncommitted files, give a suggested
   commit message, and ask the human to commit (then push the feature branch and open the
   pull request yourself, `harness/rules/ci.md`); `make fresh-clone` only tests committed code,
   so re-run step 2 after they commit. When clean, print the remote URL and the final commit hash.
