#!/usr/bin/env bash
# Claude Code PreToolUse hook for Bash. The git pre-push hook (.githooks/pre-push) is what stops an agent from pushing to
# main; this one stops the commands that would go around it, and merging. Exit 2 blocks the command and tells Claude why.
# It reads the command text, so it is a second layer, not a sandbox: harness/rules/ci.md says what it cannot see.
set -u
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
input="$(cat)"
cmd="$(printf '%s' "$input" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>process.stdout.write(String(JSON.parse(s).tool_input.command||"").replace(/\\\n/g," ")))' 2>/dev/null)" || cmd="$input"
block() { echo "Blocked: $1 (harness/rules/ci.md)" >&2; exit 2; }
# One simple command per line; quotes dropped, so "main" and 'main' read as main.
parts="$(printf '%s\n' "$cmd" | tr -d "\"'" | tr ';&|()' '\n\n\n\n\n')"
has() { printf '%s\n' "$parts" | grep -qiE -- "$1"; }

git='(^|[^[:alnum:]_.-])git([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|-[^[:space:]]+))*[[:space:]]+'
has '(^|[[:space:]])gh[[:space:]]+pr[[:space:]]+merge|(^|[[:space:]])gh[[:space:]]+api.*(/merges?([[:space:]?]|$)|/auto_merge|mergePullRequest|enablePullRequestAutoMerge)' \
  && block "merging is the human's step"
has "-c[[:space:]]*core\.hookspath|${git}config.*--unset.*core\.hookspath|GIT_CONFIG_(COUNT|KEY|PARAMETERS|GLOBAL)" \
  && block "do not turn the git hooks off"
printf '%s\n' "$parts" | grep -iE "${git}config.*core\.hookspath[[:space:]]+[^[:space:]]" | grep -qivE 'core\.hookspath[[:space:]]+(\.githooks([[:space:]]|$)|[0-9]?>)' \
  && block "core.hooksPath stays .githooks"
has "${git}send-pack" && block "use git push, so the pre-push hook runs"
has "${git}push([[:space:]]|$)" || exit 0
has "${git}push.*[[:space:]]--no-v" && block "never skip the pre-push hook (--no-verify): fix what it reports"
has "${git}push.*([[:space:]:+]|refs/heads/)(main|master)([[:space:]]|$)" && block "agents never push to main: push a feature branch and open a pull request"
[ "$(git config core.hooksPath 2>/dev/null)" = .githooks ] && [ -x .githooks/pre-push ] \
  || block "the pre-push hook is not active. Run: git config core.hooksPath .githooks, and check that .githooks/pre-push is executable"
exit 0
