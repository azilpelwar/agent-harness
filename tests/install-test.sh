#!/usr/bin/env bash
# Tests for install.sh: fresh install, dry run, upgrade with a modified AGENTS.md, overrides, --force,
# obsolete files, installs made before manifests, and copy failures. Run: ./tests/install-test.sh
set -uo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/harness-test.XXXXXX")" && pwd)"   # cd+pwd: macOS TMPDIR ends in / and would give a // path
trap 'rm -rf "$tmp"' EXIT
pass=0; failures=0
# TEST_BASH=/bin/bash runs the installer under the macOS system bash (3.2).
run_new() { "${TEST_BASH:-bash}" "$repo/install.sh" "$@"; }
run_old() { "${TEST_BASH:-bash}" "$old/install.sh" "$@"; }
ok()   { pass=$((pass + 1)); }
bad()  { failures=$((failures + 1)); echo "  ✗ $*"; }
check() { if eval "$2"; then ok; else bad "$1"; fi; }
has()  { grep -qF -- "$2" "$1"; }
if command -v sha256sum >/dev/null 2>&1; then sum() { sha256sum "$1" | awk '{print $1}'; }
else sum() { shasum -a 256 "$1" | awk '{print $1}'; }; fi
tree_sum() { (cd "$1" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s %s\n' "$(sum "$f")" "$f"; done); }
new_version="$(sed -n 's/^## \[\([0-9][^]]*\)\].*/\1/p' "$repo/CHANGELOG.md" | head -1)"
n_template="$(cd "$repo/template" && find . -type f ! -name .DS_Store ! -name '*.swp' | wc -l | tr -d ' ')"

# Build an "older" harness: different version, one file the new version drops, one it adds, and upstream
# changes to a pristine file, a locally edited file and AGENTS.md.
old="$tmp/old-harness"
mkdir -p "$old"; cp -R "$repo/install.sh" "$repo/CHANGELOG.md" "$repo/template" "$old/"
printf '## [0.0.1] — test\n\n' | cat - "$repo/CHANGELOG.md" > "$old/CHANGELOG.md"
echo "legacy rule" > "$old/template/harness/rules/legacy-rule.md"
rm "$old/template/SPEC.template.md"
echo "old wording" >> "$old/template/harness/rules/docs.md"
echo "old wording" >> "$old/template/harness/rules/testing.md"
echo "old profile line" >> "$old/template/AGENTS.md"

echo "1. Fresh install"
app="$tmp/fresh"
run_new "$app" > "$tmp/out" 2>&1; rc=$?
check "exit 0 (got $rc)" '[ $rc -eq 0 ]'
check "manifest written" '[ -f "$app/harness/manifest.tsv" ]'
check "manifest version is $new_version" 'grep -qx "version	$new_version" "$app/harness/manifest.tsv"'
check "manifest lists every template file" '[ "$(grep -c "^[0-9a-f]\{64\}	" "$app/harness/manifest.tsv")" -eq "$n_template" ]'
check "every file copied" '[ "$(cd "$app" && find . -path ./.git -prune -o -path ./harness/manifest.tsv -prune -o -type f -print | wc -l | tr -d " ")" -eq "$n_template" ]'
check "git repo initialized" '[ -d "$app/.git" ]'
check "scripts executable" '[ -x "$app/scripts/check.sh" ] && [ -x "$app/.claude/hooks/stop-check.sh" ]'
check "push hooks executable" '[ -x "$app/.githooks/pre-push" ] && [ -x "$app/.claude/hooks/guard-push.sh" ] && [ -x "$app/scripts/ci-already-passed.sh" ]'
check "push guard registered in settings.json" 'node -e "const h=require(process.argv[1]).hooks.PreToolUse; process.exit(h.some(x=>x.matcher===\"Bash\"&&x.hooks[0].command.includes(\"guard-push.sh\"))?0:1)" "$app/.claude/settings.json"'
check "ci.md listed in AGENTS.md" 'has "$app/AGENTS.md" "harness/rules/ci.md"'
check "summary counts all new" 'has "$tmp/out" "new $n_template ·"'

echo "2. Re-run is a no-op; dry run writes nothing"
before="$(tree_sum "$app")"
run_new "$app" --dry-run > "$tmp/out" 2>&1; rc=$?
check "dry run exit 0" '[ $rc -eq 0 ]'
check "dry run reports all unchanged" 'has "$tmp/out" "unchanged $n_template ·"'
check "dry run wrote nothing" '[ "$before" = "$(tree_sum "$app")" ]'
run_new "$tmp/does-not-exist" --dry-run > "$tmp/out" 2>&1; rc=$?
check "dry run on a missing dir exits 0 and creates nothing" '[ $rc -eq 0 ] && [ ! -e "$tmp/does-not-exist" ] && has "$tmp/out" "new $n_template ·"'

echo "3. Upgrade with a modified AGENTS.md"
app="$tmp/upgrade"
run_old "$app" > /dev/null 2>&1 || bad "old install failed"
check "old manifest version" 'grep -qx "version	0.0.1" "$app/harness/manifest.tsv"'
echo "## Local profile: our stack" >> "$app/AGENTS.md"              # project-owned, upstream changed
echo "local tweak" >> "$app/harness/rules/00-core.md"              # harness-owned, upstream unchanged
echo "local tweak" >> "$app/harness/rules/testing.md"              # harness-owned, upstream changed
echo "local edit" >> "$app/CLAUDE.md"; echo "CLAUDE.md" > "$app/.harness-keep"   # override declared by project
agents_local="$(sum "$app/AGENTS.md")"
before="$(tree_sum "$app")"

run_new "$app" --dry-run > "$tmp/out" 2>&1; rc=$?
check "dry run exit 0" '[ $rc -eq 0 ]'
check "dry run wrote nothing" '[ "$before" = "$(tree_sum "$app")" ]'
check "reports installed version" 'has "$tmp/out" "Installed before: 0.0.1"'
check "new: SPEC.template.md" 'grep -qE "^  new +SPEC.template.md" "$tmp/out"'
check "updated: docs.md" 'grep -qE "^  updated +harness/rules/docs.md" "$tmp/out"'
check "project-owned: AGENTS.md" 'grep -qE "^  project-owned +AGENTS.md .*new upstream copy" "$tmp/out"'
check "project-owned via .harness-keep: CLAUDE.md" 'grep -qE "^  project-owned +CLAUDE.md" "$tmp/out"'
check "modified: 00-core.md, no upstream change" 'grep -qE "^  modified +harness/rules/00-core.md .*no upstream change" "$tmp/out"'
check "modified: testing.md, upstream copy" 'grep -qE "^  modified +harness/rules/testing.md .*new upstream copy" "$tmp/out"'
check "obsolete: legacy-rule.md" 'grep -qE "^  obsolete +harness/rules/legacy-rule.md" "$tmp/out"'
check "summary line" 'has "$tmp/out" "new 1 · updated 1 ·" && has "$tmp/out" "modified 2 · project-owned 2 · obsolete 1"'

run_new "$app" > "$tmp/out" 2>&1; rc=$?
check "upgrade exit 0 (got $rc)" '[ $rc -eq 0 ]'
check "AGENTS.md kept byte for byte" '[ "$(sum "$app/AGENTS.md")" = "$agents_local" ]'
check "AGENTS.md upstream copy stashed" 'cmp -s "$app/.harness/upgrade/$new_version/AGENTS.md" "$repo/template/AGENTS.md"'
check "testing.md kept, upstream stashed" 'has "$app/harness/rules/testing.md" "local tweak" && cmp -s "$app/.harness/upgrade/$new_version/harness/rules/testing.md" "$repo/template/harness/rules/testing.md"'
check "00-core.md kept, nothing stashed" 'has "$app/harness/rules/00-core.md" "local tweak" && [ ! -e "$app/.harness/upgrade/$new_version/harness/rules/00-core.md" ]'
check "pristine docs.md updated" 'cmp -s "$app/harness/rules/docs.md" "$repo/template/harness/rules/docs.md"'
check "new SPEC.template.md copied" 'cmp -s "$app/SPEC.template.md" "$repo/template/SPEC.template.md"'
check "obsolete file not deleted" '[ -f "$app/harness/rules/legacy-rule.md" ]'
check "manifest now $new_version" 'grep -qx "version	$new_version" "$app/harness/manifest.tsv"'
check "obsolete file stays in manifest" 'grep -q "	harness/rules/legacy-rule.md$" "$app/harness/manifest.tsv"'

run_new "$app" > "$tmp/out" 2>&1
check "second upgrade: nothing new or updated, obsolete still reported" 'has "$tmp/out" "new 0 · updated 0 ·" && grep -qE "^  obsolete +harness/rules/legacy-rule.md" "$tmp/out"'
rm "$app/harness/rules/legacy-rule.md"
run_new "$app" > "$tmp/out" 2>&1
check "deleted obsolete file drops out" 'has "$tmp/out" "obsolete 0" && ! grep -q "legacy-rule" "$app/harness/manifest.tsv"'

echo "4. --force replaces local harness edits but never project-owned files"
run_new "$app" --force > "$tmp/out" 2>&1; rc=$?
check "force exit 0" '[ $rc -eq 0 ]'
check "00-core.md overwritten" 'cmp -s "$app/harness/rules/00-core.md" "$repo/template/harness/rules/00-core.md"'
check "AGENTS.md still kept" '[ "$(sum "$app/AGENTS.md")" = "$agents_local" ]'
check "CLAUDE.md (.harness-keep) still kept" 'has "$app/CLAUDE.md" "local edit"'

echo "5. Install made before manifests"
app="$tmp/legacy"
run_new "$app" > /dev/null 2>&1
rm "$app/harness/manifest.tsv"
echo "hand edit" >> "$app/harness/rules/security.md"
run_new "$app" > "$tmp/out" 2>&1; rc=$?
check "exit 0" '[ $rc -eq 0 ]'
check "reported as pre-manifest" 'has "$tmp/out" "installed before manifests"'
check "differing file kept as modified" 'grep -qE "^  modified +harness/rules/security.md" "$tmp/out" && has "$app/harness/rules/security.md" "hand edit"'
check "manifest recreated" '[ -f "$app/harness/manifest.tsv" ]'

echo "6. Copy failures are reported, not swallowed"
app="$tmp/broken"
mkdir -p "$app"; echo "not a directory" > "$app/harness"
run_new "$app" > "$tmp/out" 2> "$tmp/err"; rc=$?
check "exit 2 (got $rc)" '[ $rc -eq 2 ]'
check "failure listed with path" 'has "$tmp/err" "could not be written" && has "$tmp/err" "$app/harness/rules/00-core.md"'
check "error message from the OS shown" 'grep -qiE "not a directory|file exists" "$tmp/err"'
check "other files still installed" '[ -f "$app/AGENTS.md" ]'
run_new "$tmp/x" --bogus > /dev/null 2>&1; rc=$?
check "unknown option exits 1" '[ $rc -eq 1 ]'

echo
if [ $failures -eq 0 ]; then echo "✅ install tests: $pass passed"; exit 0; fi
echo "❌ install tests: $failures failed, $pass passed"; exit 1
