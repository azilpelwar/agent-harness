#!/usr/bin/env bash
# Restore a backup into an EMPTY database (harness/rules/operations.md "Backups").
#   scripts/restore.sh <backup.dump> <target database url>
# Refuses a target that already has tables: a restore never overwrites live data. To restore production, the human
# creates a new database, restores into it, checks it (make backup-drill does the same on a scratch copy), then
# switches the app's DATABASE_URL. The agent never runs this against anything but a local scratch database.
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
. ./scripts/harness-env.sh
. ./scripts/pg-client.sh
dump="${1:-}"; url="${2:-}"
[ -f "$dump" ] && [ -n "$url" ] || { echo "usage: $0 <backup.dump> <target database url>" >&2; exit 2; }
n="$(pg psql -X -At -v ON_ERROR_STOP=1 --dbname="$url" \
  -c "SELECT count(*) FROM pg_tables WHERE schemaname NOT IN ('pg_catalog','information_schema')")"
[ "$n" = "0" ] || { echo "❌ target has $n table(s): restore only into an empty database" >&2; exit 1; }
pg pg_restore --no-owner --no-privileges --exit-on-error --dbname="$url" < "$dump"
echo "restored $dump into ${url##*/}"
