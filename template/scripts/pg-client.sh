#!/usr/bin/env bash
# Source me (scripts/backup.sh, restore.sh, backup-drill.sh). Runs Postgres client tools without a local install.
#   PG_CLIENT=compose (default)  inside the compose `db` container (same major as the server), URLs as seen from there
#   PG_CLIENT=host               the host's pg_dump / pg_restore / psql (must be the server's major or newer)
# pg <tool> [args...]  runs the tool; stdin and stdout pass through, so dumps stream to and from host files.
# pg_url <db>          URL of a database on the local server (PG_BASE_URL overrides the server part).
: "${PG_CLIENT:=compose}"
_pg_compose=(docker compose -f docker-compose.yml)
[ -f docker-compose.dev.yml ] && _pg_compose+=(-f docker-compose.dev.yml)
if [ "$PG_CLIENT" = "host" ]; then
  : "${PG_BASE_URL:=postgres://app:app@127.0.0.1:${DB_DEV_PORT:-55432}}"
  pg() { "$@"; }
else
  : "${PG_BASE_URL:=postgres://app:app@localhost:5432}"
  pg() { "${_pg_compose[@]}" exec -T db "$@"; }
fi
pg_url() { printf '%s/%s' "$PG_BASE_URL" "$1"; }
