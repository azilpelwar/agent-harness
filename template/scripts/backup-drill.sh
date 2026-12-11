#!/usr/bin/env bash
# make backup-drill: prove a backup restores (harness/rules/operations.md "Backups"). A backup that was never
# restored does not count. Runs at /release and on request (CAP_DEPLOY=yes and CAP_DB=postgres; skipped otherwise).
#   1. back up DRILL_SOURCE (default app_test, which holds the data of the last `make workload` run) with backup.sh
#   2. restore it into a fresh scratch database app_restore_drill with restore.sh
#   3. compare the exact row count of every table, source vs restored
#   4. run every check in load/verify.sql against the restored copy (each returns only violating rows)
# Fails on an empty source, any count mismatch or any violating row. Appends one line to docs/OPERATIONS.md under
# "## Restore drills". Under a minute for a test-sized database.
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
. ./scripts/harness-env.sh
if [ "$CAP_DB" = "none" ] || [ "$CAP_DEPLOY" != "yes" ]; then
  echo "backup drill: skipped (needs CAP_DB=postgres and CAP_DEPLOY=yes; now CAP_DB=$CAP_DB CAP_DEPLOY=$CAP_DEPLOY)"; exit 0
fi
. ./scripts/pg-client.sh
src="${DRILL_SOURCE:-app_test}"; scratch=app_restore_drill
fail() { echo "❌ backup drill: $*"; exit 1; }
q() { pg psql -X -At -v ON_ERROR_STOP=1 --dbname="$1" -c "$2"; }

tables="$(q "$(pg_url "$src")" "SELECT format('%I.%I', schemaname, tablename) FROM pg_tables
  WHERE schemaname NOT IN ('pg_catalog','information_schema') ORDER BY 1")" || fail "cannot read $src (make db first)"
[ -n "$tables" ] || fail "$src has no tables (run make workload first, or set DRILL_SOURCE)"
counts() { local db="$1" t; for t in $tables; do printf '%s %s\n' "$t" "$(q "$(pg_url "$db")" "SELECT count(*) FROM $t")"; done; }
before="$(counts "$src")"
total="$(printf '%s\n' "$before" | awk '{s+=$2} END {print s+0}')"
[ "$total" -gt 0 ] || fail "$src has no rows: nothing to prove (run make workload first, or set DRILL_SOURCE)"

dump="$(./scripts/backup.sh "$(pg_url "$src")")" || fail "backup failed"
q "$(pg_url postgres)" "DROP DATABASE IF EXISTS $scratch" >/dev/null 2>&1 && q "$(pg_url postgres)" "CREATE DATABASE $scratch" >/dev/null \
  || fail "cannot create $scratch"
./scripts/restore.sh "$dump" "$(pg_url "$scratch")" >/dev/null || fail "restore of $dump failed"
after="$(counts "$scratch")"
[ "$before" = "$after" ] || { diff <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed 's/^/   /'; fail "row counts differ after restore"; }

checks=0; broken=""
if [ -f load/verify.sql ]; then
  checks="$(grep -c '^\\echo == ' load/verify.sql)"
  out="$(pg psql -X -At -F ' | ' -v ON_ERROR_STOP=1 --dbname="$(pg_url "$scratch")" < load/verify.sql)" || fail "load/verify.sql errored on the restored copy"
  broken="$(printf '%s\n' "$out" | awk '/^== /{name=$0; next} NF{print name": "$0}')"
fi
q "$(pg_url postgres)" "DROP DATABASE IF EXISTS $scratch" >/dev/null 2>&1
[ -z "$broken" ] || { printf '%s\n' "$broken" | head -20 | sed 's/^/   /'; fail "invariants broken on the restored copy"; }

mkdir -p docs
[ -f docs/OPERATIONS.md ] || printf '# Operations\n' > docs/OPERATIONS.md
grep -q '^## Restore drills' docs/OPERATIONS.md || printf '\n## Restore drills\n' >> docs/OPERATIONS.md
line="- $(date -u +%F) · $(git rev-parse --short HEAD 2>/dev/null || echo none) · $src → $scratch · $(printf '%s\n' "$tables" | wc -l | tr -d ' ') tables, $total rows match · load/verify.sql: $checks checks, 0 rows · pass"
echo "$line" >> docs/OPERATIONS.md
rm -f "$dump"
echo "✅ backup drill passed: $line"
