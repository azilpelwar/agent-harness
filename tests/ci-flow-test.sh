#!/usr/bin/env bash
# Tests for the push and CI flow (harness/rules/ci.md): scripts/ci-already-passed.sh, .githooks/pre-push (real pushes to a
# local bare repo), .claude/hooks/guard-push.sh and the "prepare" script. gh, docker, open and systemctl are fakes.
# Run: ./tests/ci-flow-test.sh   (TEST_BASH=/bin/bash runs the scripts under macOS bash 3.2). Needs node and jq.
set -uo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ci-flow-test.XXXXXX")" && pwd)"
trap 'rm -rf "${tmp:?}"' EXIT
B="${TEST_BASH:-bash}"
pass=0; failures=0
ok()  { pass=$((pass + 1)); }
bad() { failures=$((failures + 1)); echo "  ✗ $*"; sed 's/^/      /' "$tmp/out" 2>/dev/null | tail -12; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
# This test may itself run inside an agent: start every case as a person.
unset CLAUDECODE CODEX_THREAD_ID CODEX_SANDBOX CODEX_SANDBOX_NETWORK_DISABLED CODEX_CI CURSOR_AGENT CURSOR_SANDBOX \
  GEMINI_CLI COPILOT_AGENT COPILOT_AGENT_SESSION_ID COPILOT_CLI OPENCODE AI_AGENT SKIP_E2E SKIP_DB CHECK_SCOPE FORCE
mkdir -p "$tmp/bin"; export PATH="$tmp/bin:$PATH"

echo "1. After a merge: skip only when the pull request passed on exactly this code"
cat > "$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
# fake `gh api <path> --jq <filter>`: answers from $FAKE/<name>.json, fails when the file is missing
case "$2" in */pulls) f=pulls ;; */git/commits/*) f=commit ;; */compare/*) f=compare ;; */runs\?*) f=runs ;; *) exit 1 ;; esac
[ -f "$FAKE/$f.json" ] || exit 1
jq -r "$4" "$FAKE/$f.json"
FAKE
chmod +x "$tmp/bin/gh"
g="$tmp/merge"; mkdir -p "$g" "$tmp/api"; export FAKE="$tmp/api"
(cd "$g" && git init -q && git symbolic-ref HEAD refs/heads/main && echo 1 > a && git add a && git commit -qm base \
  && git checkout -q -b feat && echo 2 > a && git commit -qam feat && git checkout -q main && git merge -q --no-ff -m merge feat)
sha="$(git -C "$g" rev-parse main)"; before="$(git -C "$g" rev-parse main^1)"; head="$(git -C "$g" rev-parse feat)"
tree="$(git -C "$g" rev-parse 'feat^{tree}')"
api() { # a merged pull request that passed; each case then breaks one thing
  echo "[{\"number\":7,\"merged_at\":\"2026-01-01\",\"merge_commit_sha\":\"$sha\",\"head\":{\"sha\":\"$head\"}}]" > "$FAKE/pulls.json"
  echo "{\"tree\":{\"sha\":\"$tree\"}}" > "$FAKE/commit.json"
  echo '{"behind_by":0}' > "$FAKE/compare.json"
  echo '{"workflow_runs":[{"conclusion":"success"}]}' > "$FAKE/runs.json"
}
gate() { # gate <expected skip> <what> [before sha]
  : > "$tmp/gh_out"
  (cd "$g" && GITHUB_REPOSITORY=o/r GITHUB_SHA="$sha" BEFORE_SHA="${3-$before}" GITHUB_OUTPUT="$tmp/gh_out" RETRY_WAITS=0 \
    GITHUB_WORKFLOW_REF="o/r/.github/workflows/ci.yml@refs/heads/main" "$B" "$repo/template/scripts/ci-already-passed.sh") > "$tmp/out" 2>&1
  if [ $? -eq 0 ] && [ "$(cat "$tmp/gh_out")" = "skip=$1" ]; then ok; else bad "expected skip=$1: $2"; fi
}
api; gate true "merged, passed, same tree"
api; echo '[]' > "$FAKE/pulls.json"; gate false "direct push, no pull request"
api; sed -i.bak 's/"2026-01-01"/null/' "$FAKE/pulls.json"; gate false "open pull request with the same commit"
api; sed -i.bak "s/$sha/$before/" "$FAKE/pulls.json"; gate false "pull request merged as another commit"
api; echo '{"tree":{"sha":"other"}}' > "$FAKE/commit.json"; gate false "different tree"
api; echo '{"behind_by":2}' > "$FAKE/compare.json"; gate false "branch did not contain main"
for c in '"failure"' '"cancelled"' null; do api; echo "{\"workflow_runs\":[{\"conclusion\":$c}]}" > "$FAKE/runs.json"; gate false "CI run: $c"; done
api; echo '{"workflow_runs":[]}' > "$FAKE/runs.json"; gate false "no CI run"
for f in pulls commit compare runs; do api; mv "$FAKE/$f.json" "$FAKE/$f.off"; gate false "API error on $f"; done
api; gate false "first push of the branch" 0000000000000000000000000000000000000000

echo "2. pre-push: what runs"
cat > "$tmp/bin/docker" <<FAKE
#!/bin/sh
[ -f "$tmp/docker-on" ]
FAKE
for c in open systemctl; do
  printf '#!/bin/sh\necho start >> "%s/start-log"\n[ -f "%s/can-start" ] && touch "%s/docker-on"\nexit 0\n' "$tmp" "$tmp" "$tmp" > "$tmp/bin/$c"
done
chmod +x "$tmp/bin/"*
export PRE_PUSH_DOCKER_WAIT=2
app="$tmp/app"; git init -q --bare "$tmp/remote.git"
"$B" "$repo/install.sh" "$app" > "$tmp/out" 2>&1 || bad "install failed"
cd "$app" || exit 1
git symbolic-ref HEAD refs/heads/main; git remote add origin "$tmp/remote.git"
cat > package.json <<'JSON'
{ "name": "x", "version": "1.0.0", "scripts": {
  "prepare": "git config core.hooksPath .githooks || true",
  "lint": "test ! -f broken-lint", "typecheck": "true", "format:check": "true", "test": "echo ran >> .harness/api-tests; test ! -f broken-test" } }
JSON
echo 'services: { db: { image: postgres } }' > docker-compose.yml
if [ "$B" != bash ]; then # run the hook and the scripts it calls under the bash being tested
  for s in .githooks/pre-push scripts/*.sh; do sed "1s|.*|#!$B|" "$s" > "$tmp/s" && cat "$tmp/s" > "$s"; done
fi
npm install --silent --no-audit --no-fund > "$tmp/out" 2>&1
[ "$(git config core.hooksPath)" = .githooks ] && ok || bad "npm install turns the hook on"
git add -A && git commit -qm init
push() { git push "$@" > "$tmp/out" 2>&1; }
says() { if grep -qF -- "$1" "$tmp/out"; then ok; else bad "output should say: $1"; fi; }
reset() { rm -f "$tmp/docker-on" "$tmp/can-start" "$tmp/start-log" .harness/api-tests; }
# .env.example is a shared file, so the affected scope selects every test
change() { echo "N=$RANDOM$RANDOM" > .env.example; git add -A; git commit -qm change; }

reset; touch "$tmp/docker-on"
push -u origin main && ok || bad "a person may push main"
[ -f .harness/api-tests ] && ok || bad "Docker on: API tests ran"
[ ! -f "$tmp/start-log" ] && ok || bad "Docker on: not started again"
reset; push origin main:copy && ok || bad "same code, second push"
says "already passed the full checks"; [ ! -f "$tmp/start-log" ] && ok || bad "a known pass needs no Docker"
echo x > untracked; push origin main:copy2; says "differs from your working tree"; rm -f untracked
reset; change; touch "$tmp/can-start"
push origin main && ok || bad "Docker started by the hook"
[ -f "$tmp/start-log" ] && [ -f .harness/api-tests ] && ok || bad "Docker off: started, then API tests ran"
reset; change; cp .harness/check-pass "$tmp/pass-before"
push origin main && ok || bad "Docker cannot start: does not block"
says "Docker or the database did not start"; says "NOT run: API tests"
[ ! -f .harness/api-tests ] && cmp -s .harness/check-pass "$tmp/pass-before" && ok || bad "without a database: no API tests, no pass recorded"
reset; touch broken-lint; git add -A; git commit -qm lint
push origin main && bad "without Docker a failing static check still blocks" || ok
says "nothing was pushed"
git rm -q broken-lint; touch broken-test; change
reset; touch "$tmp/docker-on"; push origin main && bad "a failing test blocks" || ok
git rm -q broken-test; git commit -qm fixed
reset; push origin --delete copy && ok || bad "deleting a remote branch runs nothing"
# From a linked worktree git sets GIT_DIR for the hook.
reset; touch "$tmp/docker-on"
(git worktree add -q -b wt "$tmp/wt" && cd "$tmp/wt" && echo w > w && git add w && git commit -qm wt && git push origin wt) > "$tmp/out" 2>&1 \
  && ok || bad "push from a linked worktree"
# A pass without the browser tests is no base for affected tests when the project has them.
mkdir -p web; echo '{ "name": "w", "version": "1.0.0", "scripts": { "lint": "true", "typecheck": "true", "test": "true" } }' > web/package.json
git add -A; git commit -qm web; rm -f .harness/full-pass-commit
SKIP_E2E=1 CHECK_SCOPE=full FORCE=1 "$B" scripts/check.sh > "$tmp/out" 2>&1 && [ ! -f .harness/full-pass-commit ] && ok || bad "SKIP_E2E pass must not become the affected-tests base"
git rm -qr web; git commit -qm noweb

echo "3. pre-push: agents never push to main"
touch "$tmp/docker-on"; CHECK_SCOPE=full make check > "$tmp/out" 2>&1 || bad "make check"
refused() { if CLAUDECODE=1 git push "$@" > "$tmp/out" 2>&1; then bad "agent push must be refused: git push $*"; else says "agents never push to"; fi; }
git config push.default current
refused; refused origin main; refused origin HEAD:main; refused origin HEAD:refs/heads/main; refused origin +main
refused --all origin; refused --mirror origin; refused origin --delete main; refused "$tmp/remote.git" HEAD:main; refused origin HEAD:master
git checkout -q -b feat/x
CLAUDECODE=1 push -u origin feat/x && ok || bad "agent pushes a feature branch"
echo y > y; git add y; git commit -qm y   # something new, so every push below has a ref to send
refused origin feat/x:main
git config push.default upstream; git branch -q -u origin/main; refused; git config --unset push.default
git update-ref refs/remotes/origin/trunk HEAD; git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
refused origin HEAD:trunk
for v in CODEX_THREAD_ID CURSOR_AGENT GEMINI_CLI AI_AGENT; do
  if env "$v=1" git push origin HEAD:main > "$tmp/out" 2>&1; then bad "$v is an agent"; else says "agents never push to"; fi
done
echo auto > .harness/mode
if CLAUDECODE=1 push origin feat/x:feat/y; then bad "auto mode must not push"; else says "auto mode never pushes"; fi
rm -f .harness/mode

echo "4. Claude Code guard: no way around the hook, no merge"
guard() { node -e 'process.stdout.write(JSON.stringify({tool_name:"Bash",tool_input:{command:process.argv[1]}}))' "$1" \
  | CLAUDE_PROJECT_DIR="$app" "$B" .claude/hooks/guard-push.sh > "$tmp/out" 2>&1; }
while IFS= read -r c; do guard "$c"; [ $? -eq 2 ] && ok || bad "guard must block: $c"; done <<'CASES'
git push --no-verify
git push origin feat/x --no-verify
git -C . push --no-verif origin feat/x
cd web && git push "--no-verify"
git -c core.hooksPath=/dev/null push origin feat/x
git config core.hooksPath /dev/null
git config --unset core.hooksPath
GIT_CONFIG_COUNT=1 git push
git push origin HEAD:main
git push origin 'main'
git push origin HEAD:refs/heads/main
git send-pack origin feat/x
gh pr merge 12 --squash
gh api -X PUT repos/o/r/pulls/12/merge
CASES
guard "$(printf 'git push \\\n  --no-verify')"; [ $? -eq 2 ] && ok || bad "guard must see through a line continuation"
while IFS= read -r c; do guard "$c"; [ $? -eq 0 ] && ok || bad "guard must allow: $c"; done <<'CASES'
git push -u origin feat/x
git push origin feature/main
git push
git config core.hooksPath .githooks
git config core.hooksPath
git status && npm test
gh pr create --title "Add x" --body "Closes 1"
gh pr view 12
git log --oneline main
CASES
git config --unset core.hooksPath; guard "git push origin feat/x"; [ $? -eq 2 ] && ok || bad "guard needs an active pre-push hook"

echo "5. prepare does not break an image without git"
(cd "$tmp" && PATH=/nonexistent /bin/sh -c 'git config core.hooksPath .githooks || true') > "$tmp/out" 2>&1 && ok || bad "prepare without git"

echo
echo "$pass passed, $failures failed"
[ $failures -eq 0 ]
