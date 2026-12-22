---
description: CI, pushes and pull requests — when the full checks run, what may never slow the flow down, who may push where
globs: .github/**,.githooks/**,scripts/ci-already-passed.sh
alwaysApply: false
---

# CI and pull requests

The flow is: commit, push a feature branch, open a pull request, CI, the human merges. Every check in it runs by itself.
(checked: `<name>`) = `scripts/rule-checks.sh <name>`, part of every `make check`. The rest is a written rule.

## Who pushes and merges
- Agents push feature branches and open pull requests. **Never push to `main`, never merge**: merging is the human's
  step. Auto mode pushes nothing (`auto-mode.md`). `git commit` and `git add` stay the human's (`00-core.md`).
- **Enforced:** `.githooks/pre-push` refuses an agent's push to `main`, `master` or the remote's default branch in every
  form (`git push origin HEAD:main`, a plain `git push` on `main`, `--all`), because git gives it the real target. It
  knows an agent by the environment variables agent tools set (`CLAUDECODE`, `CODEX_*`, `CURSOR_AGENT`, ...). In
  Claude Code, `.claude/hooks/guard-push.sh` also blocks `--no-verify`, turning the hook off, and `gh pr merge`.
- **Not enforced here, so a written rule:** an agent tool that sets none of those variables, a script that hides the
  command, writes through the GitHub API, and outside Claude Code `--no-verify`. Only GitHub itself can stop those: a
  ruleset on `main` that requires a pull request, set once by the human (Settings → Rules).

## Before a pull request
- **Run the full checks, browser tests included, before opening it:** `CHECK_SCOPE=full make check`, plus `make visual`
  when pixel baselines exist. The push is then instant, because the pre-push hook sees that this code already passed.
- The pre-push hook runs by itself on every push (checked: `pre-push-hook`): `SKIP_E2E=1 make check`, or only the
  checks that need no database when Docker cannot start. It is the safety net, not the full check: say in the pull
  request when something did not run locally.

## One full run
- **One full CI run per pull request.** Open it when it is ready and collect fixes into one push: each push is another
  full run. The pull request run is always complete, browser tests included (checked: `ci-full-checks`).
- **After a merge, checks repeat only if the code differs** from what the pull request tested
  (`scripts/ci-already-passed.sh`; checked: `ci-main-skip`). When that cannot be told, they run. A branch that is up
  to date with `main` when it merges is never tested twice.

## What a workflow may contain
- **No job under a minute.** Starting a runner costs more than the work, and each job is billed as a full minute: make
  it a step of another job. Exception: a job that decides whether the others run. Not checked, a script cannot see
  run times: look at a run's job times after changing a workflow.
- **No step that waits for a person** (checked: `ci-no-approval`, known approval actions only; a required reviewer on a
  GitHub environment is a repo setting no script here can see). Deploys that need a yes are a separate workflow the
  human starts.
- **Images build only when their inputs change** (checked: `ci-image-inputs`): `paths:` on the trigger, or a condition
  on the changed files. Exception: the weekly scan, which looks for new CVEs in an unchanged image.
- **No macOS runner without a reason** (checked: `ci-macos-reason`): it costs about ten times a Linux one. Write the
  reason on the line.

Exceptions: a trailing `# rule-ok: <check> <why>` on the line the check reports.
