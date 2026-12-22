#!/usr/bin/env bash
# CI, push to main (job `merged` in .github/workflows/ci.yml): is this push a merged pull request whose checks already
# passed on exactly this code? Writes `skip=true` or `skip=false` to $GITHUB_OUTPUT and says why. Skips only when all
# of this holds; anything it cannot establish means the checks run:
#   1. the pushed commit is the merge (merge commit, squash or rebase) of exactly one pull request;
#   2. the pull request's head commit has the same git tree as the pushed commit;
#   3. main as it was before the push is contained in that head. A pull request run tests head merged with main, so
#      only then is what it tested certain to be this tree (main could have gained and reverted a change meanwhile);
#   4. the latest pull_request run of this workflow on that head succeeded.
# Needs GH_TOKEN (contents, pull-requests and actions: read) and BEFORE_SHA (github.event.before). Always exits 0.
set -u
repo="${GITHUB_REPOSITORY:-}"; sha="${GITHUB_SHA:-}"; before="${BEFORE_SHA:-}"
workflow="${GITHUB_WORKFLOW_REF:-}"; workflow="${workflow%%@*}"; workflow="${workflow##*/}"
answer() { echo "skip=$1" >> "${GITHUB_OUTPUT:-/dev/null}"; echo "skip=$1: $2"; exit 0; }
run() { answer false "$1, so the checks run"; }
is_sha() { printf '%s' "$1" | grep -qE '^[0-9a-f]{40}$'; }

[ -n "$repo" ] && [ -n "$workflow" ] && is_sha "$sha" || run "not in a GitHub Actions run"
is_sha "$before" && [ -n "$(printf '%s' "$before" | tr -d 0)" ] || run "no previous commit on this branch"
tree="$(git rev-parse -q --verify "$sha^{tree}" 2>/dev/null)" || run "cannot read the pushed tree"

# GitHub may take a few seconds to link a fresh merge to its pull request.
prs=""
for wait in ${RETRY_WAITS:-0 3 6}; do
  sleep "$wait"
  prs="$(gh api "repos/$repo/commits/$sha/pulls" \
    --jq ".[] | select(.merged_at != null and .merge_commit_sha == \"$sha\") | \"\(.number) \(.head.sha)\"" 2>/dev/null)" || prs=""
  [ -n "$prs" ] && break
done
[ -n "$prs" ] || run "no merged pull request found for $sha"
[ "$(printf '%s\n' "$prs" | wc -l | tr -d ' ')" = 1 ] || run "more than one pull request for $sha"
pr="${prs%% *}"; head="${prs#* }"
is_sha "$head" || run "cannot read the head of #$pr"

head_tree="$(gh api "repos/$repo/git/commits/$head" --jq .tree.sha 2>/dev/null)" || run "cannot read the tree of #$pr"
[ "$head_tree" = "$tree" ] || run "main differs from the head of #$pr (it was merged while behind main)"
behind="$(gh api "repos/$repo/compare/$before...$head?per_page=1" --jq .behind_by 2>/dev/null)" || run "cannot compare #$pr with main"
[ "$behind" = 0 ] || run "#$pr did not contain the latest main"
result="$(gh api "repos/$repo/actions/workflows/$workflow/runs?head_sha=$head&event=pull_request&per_page=1" \
  --jq '.workflow_runs[0].conclusion // "unfinished or missing"' 2>/dev/null)" || run "cannot read the CI run of #$pr"
[ "$result" = success ] || run "the last CI run of #$pr is: $result"
answer true "#$pr passed CI on exactly this code (tree $tree)"
