#!/usr/bin/env bash
# Operations checks (harness/rules/operations.md). Only when CAP_DEPLOY=yes; otherwise exits 0 at once.
#   scripts/ops-check.sh            static, in every `make check` (well under a second):
#     migrations  every migration numbered OPS_MIGRATIONS_FROM or later sets lock_timeout and statement_timeout;
#                 a DROP TABLE / DROP COLUMN / RENAME / column TYPE change carries `-- contract: <release tag>`,
#                 naming a release tag that is in this branch's history and does not contain the migration
#                 (the code stopped using the old shape in an earlier release); every such migration after the
#                 first is named in a test under test/ (the test that loads data from before it, then applies it)
#     logs        no console.* in src/ (structured logs through the request's logger only)
#     health      LIVENESS_PATH appears in src/ and test/
#   scripts/ops-check.sh --release  also: SPEC.md names where errors and downtime are reported ("Alerts:" in §16)
#                 and docs/OPERATIONS.md has the Backups, Migrations, Logs, Health and Alerts sections
# OPS_MIGRATIONS_FROM (harness.env, default 1): set it once to the next free number when an existing project turns
# CAP_DEPLOY on, so migrations that were already applied (and may never be edited) are not held to these rules.
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
. ./scripts/harness-env.sh
[ "$CAP_DEPLOY" = "yes" ] || exit 0
release=0; [ "${1:-}" = "--release" ] && release=1
err=0; bad() { echo "❌ $*"; err=1; }
from="${OPS_MIGRATIONS_FROM:-1}"; from=$((10#$from))

if [ "$CAP_DB" != "none" ] && [ -d migrations ]; then
  for f in migrations/*.sql; do
    [ -f "$f" ] || continue
    b="$(basename "$f")"; n="$(printf '%s' "$b" | sed -n 's/^\([0-9][0-9]*\).*/\1/p')"
    [ -n "$n" ] && [ $((10#$n)) -ge "$from" ] || continue
    body="$(sed 's/--.*$//' "$f")"
    printf '%s' "$body" | grep -qiE 'set( local)? +lock_timeout' || bad "$f: no SET LOCAL lock_timeout (e.g. '5s'): a blocked migration would queue every query behind it"
    printf '%s' "$body" | grep -qiE 'set( local)? +statement_timeout' || bad "$f: no SET LOCAL statement_timeout"
    if printf '%s' "$body" | grep -qiE 'drop +table|drop +column|rename +(column|to|constraint)|alter +column +[a-z_0-9"]+ +(set +data +)?type'; then
      tag="$(sed -n 's/^-- *contract: *\([^ ]*\).*/\1/p' "$f" | head -1)"
      if [ -z "$tag" ]; then bad "$f: destructive change without '-- contract: <release tag>' (ship the code that stops using the old shape in an earlier release first)"
      elif ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then bad "$f: contract tag '$tag' is not a release tag in this repo"
      elif ! git merge-base --is-ancestor "$tag" HEAD 2>/dev/null; then bad "$f: contract tag '$tag' is not in this branch's history"
      elif git cat-file -e "$tag:$f" 2>/dev/null; then bad "$f: already in release '$tag': the destructive change must ship in a later release"; fi
    fi
    if [ $((10#$n)) -gt 1 ] && ! grep -rqF "$b" test 2>/dev/null; then
      bad "$f: no test names it (load data from before it, apply it, check the old rows: test/helpers/migrate.ts)"
    fi
  done
fi

if [ "$CAP_API" = "yes" ] && [ -d src ]; then
  hits="$(grep -rnE '\bconsole\.(log|info|warn|error|debug|trace)\(' src --include='*.ts' --include='*.js' 2>/dev/null | grep -vE '\.(test|spec)\.' | head -10)"
  [ -z "$hits" ] || { bad "console.* in src/ (log through request.log / app.log so every line is JSON with the request id):"; printf '%s\n' "$hits" | sed 's/^/   /'; }
  grep -rqF "$LIVENESS_PATH" src 2>/dev/null || bad "no liveness route $LIVENESS_PATH in src/ (operations.md \"Health\")"
  grep -rqF "$LIVENESS_PATH" test 2>/dev/null || bad "no test calls the liveness route $LIVENESS_PATH"
fi

if [ $release = 1 ]; then
  alerts="$(awk '/^## 16\./{f=1;next} /^## /{f=0} f' SPEC.md 2>/dev/null | sed -n 's/^[-* ]*\**Alerts:\**[[:space:]]*//p' | head -1)"
  case "$alerts" in ""|"<"*|"?"*|TBD*|tbd*|"where errors and downtime"*) bad "SPEC.md §16 does not say where errors and downtime are reported (\"Alerts: ...\"): open question for the human" ;; esac
  for s in Backups Migrations Logs Health Alerts; do
    grep -q "^## $s" docs/OPERATIONS.md 2>/dev/null || bad "docs/OPERATIONS.md has no '## $s' section"
  done
fi
[ $err = 0 ] && echo "✅ ops checks passed$([ $release = 1 ] && echo ' (release)')"
exit $err
