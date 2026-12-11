#!/usr/bin/env bash
# Fails when a shipped default limit is effectively off (harness/rules/security.md "Abuse", abuse.md).
# Part of `make check` (scripts/check.sh). Run alone: ./scripts/limits-check.sh
#
# Shipped defaults are read from src/config.ts (zod `.default(...)`), .env.example and docker-compose.yml.
# load/docker-compose.bench.yml is NOT read: it is the one place where a load run may raise limits.
#
# A limit is any variable whose name contains RATE_LIMIT, LIMIT, QUOTA, BUDGET, _CAP, MAX or PER_<unit>.
# It is effectively off when its default is:
#   - 0, negative, empty, or a word such as false / off / none / disabled / unlimited / Infinity / MAX_SAFE_INTEGER;
#   - for rate limits and quotas (RATE_LIMIT*, *QUOTA*, *_PER_SECOND|MINUTE|HOUR|DAY*): LIMITS_OFF_AT or more
#     (default 100000).
# Also fails when TRUST_PROXY defaults to anything but off, and when an API project ships no rate limiter.
#
# A default that is right for this product but looks off (e.g. a cap of 0 meaning "none allowed") passes only with
# `limits-check: ok D-<n>` on the same line, where D-<n> is a docs/DECISIONS.md entry tagged `safety-limit`.
# Bash 3.2 compatible.
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
[ -f scripts/harness-env.sh ] && . ./scripts/harness-env.sh
OFF_AT="${LIMITS_OFF_AT:-100000}"

files=""
for f in src/config.ts .env.example docker-compose.yml; do [ -f "$f" ] && files="$files $f"; done
fail=0

if [ -n "$files" ]; then
  # shellcheck disable=SC2086
  out="$(awk -v off_at="$OFF_AT" '
    function trim(s) { gsub(/^[ \t"'"'"'`]+|[ \t"'"'"'`,]+$/, "", s); return s }
    function report(name, val, why) {
      printf "%s:%d: %s=%s  %s\n", FILENAME, FNR, name, (val == "" ? "(empty)" : val), why
    }
    {
      line = $0; name = ""; val = ""; have = 0
      if (FILENAME ~ /config\.ts$/) {
        if (match(line, /[A-Z][A-Z0-9_]*[ \t]*:/)) {
          name = substr(line, RSTART, RLENGTH); sub(/[ \t]*:$/, "", name)
          if (match(line, /\.default\([^)]*\)/)) { val = substr(line, RSTART + 9, RLENGTH - 10); have = 1 }
        }
      } else if (FILENAME ~ /\.env\.example$/) {
        if (line ~ /^[ \t]*(export[ \t]+)?[A-Z][A-Z0-9_]*=/) {
          l = line; sub(/^[ \t]*(export[ \t]+)?/, "", l)
          name = l; sub(/=.*/, "", name); val = l; sub(/^[^=]*=/, "", val); sub(/[ \t]+#.*$/, "", val); have = 1
        }
      } else {
        if (line ~ /^[ \t]*-?[ \t]*[A-Z][A-Z0-9_]*[ \t]*(:|=)/ && line !~ /^[ \t]*#/) {
          l = line; sub(/^[ \t]*-?[ \t]*/, "", l)
          name = l; sub(/[ \t]*(:|=).*/, "", name); val = l; sub(/^[A-Z0-9_]*[ \t]*(:|=)[ \t]*/, "", val)
          sub(/[ \t]+#.*$/, "", val); have = 1
          # ${VAR:-default} → default; ${VAR} without a default is not a shipped value
          if (val ~ /\$\{/) {
            if (match(val, /:-[^}]*\}/)) val = substr(val, RSTART + 2, RLENGTH - 3); else have = 0
          }
        }
      }
      if (!have || name == "") next
      val = trim(val)
      if (name == "TRUST_PROXY") {
        v = tolower(val)
        if (v != "" && v != "false" && v != "0" && v != "off" && v != "no")
          report(name, val, "TRUST_PROXY must default to off: X-Forwarded-For would let any client choose its rate-limit bucket")
        next
      }
      if (name !~ /(RATE_LIMIT|LIMIT|QUOTA|BUDGET|_CAP|MAX|PER_(SECOND|MINUTE|HOUR|DAY|IP|USER|TENANT))/) next
      if (name ~ /(WINDOW|_MS$|_SECONDS$|_TTL|TIMEOUT)/) next
      if (line ~ /limits-check: ok D-[0-9]+/) {
        match(line, /limits-check: ok D-[0-9]+/); ok_ids = ok_ids " " substr(line, RSTART + 17, RLENGTH - 17); next
      }
      v = tolower(val)
      if (v == "") { report(name, val, "empty default: no limit is shipped"); next }
      if (v ~ /^(false|off|no|none|disabled|disable|unlimited|infinity|inf|null|undefined)$/ || v ~ /max_safe_integer|infinity|max_value/) {
        report(name, val, "limit is turned off by default"); next
      }
      if (v ~ /^-?[0-9][0-9_]*(\.[0-9]+)?(e[0-9]+)?$/) {
        n = v; gsub(/_/, "", n); n = n + 0
        if (n <= 0) { report(name, val, "0 or negative usually means no limit"); next }
        if (name ~ /(RATE_LIMIT|QUOTA|PER_(SECOND|MINUTE|HOUR|DAY))/ && n >= off_at + 0)
          report(name, val, "rate limit this high is effectively off (raise it only in load/docker-compose.bench.yml)")
      }
    }
    END { if (ok_ids != "") print "OK_IDS" ok_ids }
  ' $files)"
  ok_ids="$(printf '%s\n' "$out" | sed -n 's/^OK_IDS //p')"
  bad="$(printf '%s\n' "$out" | grep -v '^OK_IDS' | grep -v '^$' || true)"
  if [ -n "$bad" ]; then
    echo "❌ shipped default limit is effectively off:"; printf '%s\n' "$bad" | sed 's/^/  /'
    fail=1
  fi
  for id in $ok_ids; do
    if ! { [ -f docs/DECISIONS.md ] && grep -E "(^|[^0-9A-Za-z])$id([^0-9]|$)" docs/DECISIONS.md | grep -q 'safety-limit'; }; then
      echo "❌ 'limits-check: ok $id' but docs/DECISIONS.md has no $id entry tagged safety-limit"; fail=1
    fi
  done
fi

# An API project ships a rate limiter (Fastify stack: @fastify/rate-limit; other stacks: name yours in RATE_LIMITER).
if [ "${CAP_API:-yes}" = "yes" ] && [ -d src ] && [ -f package.json ]; then
  limiter="${RATE_LIMITER:-@fastify/rate-limit}"
  if ! grep -q "\"$limiter\"" package.json; then
    echo "❌ no rate limiter: $limiter is not a dependency in package.json (harness/rules/security.md \"Abuse\")"; fail=1
  elif [ -f src/config.ts ] && ! grep -q 'RATE_LIMIT' src/config.ts; then
    echo "❌ src/config.ts has no RATE_LIMIT_* setting: the shipped rate limits must be env vars with real defaults"; fail=1
  fi
fi

[ $fail -eq 0 ] && echo "✓ shipped limits are on (load runs raise them only in load/docker-compose.bench.yml)"
exit $fail
