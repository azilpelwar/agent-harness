#!/usr/bin/env bash
# Back up one database (harness/rules/operations.md "Backups"; CAP_DEPLOY=yes and CAP_DB=postgres).
#   scripts/backup.sh [<database url>]       default: the local `app` database
# Writes backups/<db>-<UTC time>.dump (pg_dump custom format; backups/ is gitignored) and prints its path.
# Production: the human runs it against the production URL from a machine that can reach it, or uses the host's own
# backup feature; either way a backup counts only after `make backup-drill` has restored one (operations.md).
# Client tools come from scripts/pg-client.sh (PG_CLIENT=compose|host). A few seconds for small databases.
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
. ./scripts/harness-env.sh
. ./scripts/pg-client.sh
url="${1:-$(pg_url app)}"
db="$(printf '%s' "$url" | sed -E 's|.*/([^/?]+)(\?.*)?$|\1|')"
mkdir -p backups
out="backups/${db}-$(date -u +%Y%m%dT%H%M%SZ).dump"
pg pg_dump --format=custom --no-owner --no-privileges --dbname="$url" > "$out.part"
[ -s "$out.part" ] || { rm -f "$out.part"; echo "❌ pg_dump wrote nothing for $db" >&2; exit 1; }
mv "$out.part" "$out"
echo "$out"
