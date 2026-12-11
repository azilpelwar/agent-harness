#!/usr/bin/env bash
# Tests for template/scripts/limits-check.sh: shipped default limits that are effectively off must fail the check.
# Run: ./tests/limits-check-test.sh   (TEST_BASH=/bin/bash runs it under macOS bash 3.2)
set -uo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/limits-test.XXXXXX")" && pwd)"
trap 'rm -rf "$tmp"' EXIT
pass=0; failures=0

# project <name>: a minimal API project with the check, shipped defaults that are all on.
project() {
  local d="$tmp/$1"
  mkdir -p "$d/scripts" "$d/src" "$d/load" "$d/docs"
  cp "$repo/template/scripts/limits-check.sh" "$repo/template/scripts/harness-env.sh" "$d/scripts/"
  cp "$repo/template/harness.env" "$d/"
  (cd "$d" && git init -q)
  printf '{ "dependencies": { "@fastify/rate-limit": "^10.0.0" } }\n' > "$d/package.json"
  cat > "$d/src/config.ts" <<'EOF'
export const config = z.object({
  PORT: z.coerce.number().default(3000),
  DB_POOL_MAX: z.coerce.number().int().positive().default(20),
  RATE_LIMIT_MAX: z.coerce.number().int().positive().default(300),
  RATE_LIMIT_AUTH_MAX: z.coerce.number().int().positive().default(10),
  RATE_LIMIT_WINDOW_MS: z.coerce.number().default(60000),
  ORDER_MAX_TOTAL_QUANTITY: z.coerce.number().default(10000),
  TRUST_PROXY: z.coerce.boolean().default(false),
}).parse(process.env);
EOF
  printf 'RATE_LIMIT_MAX=300\nRATE_LIMIT_AUTH_MAX=10\nTRUST_PROXY=false\nMAX_UPLOAD_BYTES=10485760\n' > "$d/.env.example"
  cat > "$d/docker-compose.yml" <<'EOF'
services:
  app:
    environment:
      RATE_LIMIT_MAX: ${RATE_LIMIT_MAX:-300}
      JWT_SECRET: dev-only-change-me
EOF
  # The bench override may raise limits: never read by the check.
  printf 'services:\n  app:\n    environment:\n      RATE_LIMIT_MAX: 100000000\n' > "$d/load/docker-compose.bench.yml"
  echo "$d"
}
run() { (cd "$1" && "${TEST_BASH:-bash}" scripts/limits-check.sh) > "$tmp/out" 2>&1; }
expect() { # expect <pass|fail> <name> <dir> [text in output]
  run "$3"; local rc=$?
  if { [ "$1" = pass ] && [ $rc -eq 0 ]; } || { [ "$1" = fail ] && [ $rc -ne 0 ]; }; then
    if [ -n "${4:-}" ] && ! grep -qF -- "$4" "$tmp/out"; then failures=$((failures + 1)); echo "  ✗ $2: output lacks '$4'"; sed 's/^/      /' "$tmp/out"
    else pass=$((pass + 1)); fi
  else failures=$((failures + 1)); echo "  ✗ $2 (expected $1, exit $rc)"; sed 's/^/      /' "$tmp/out"; fi
}

d=$(project good);       expect pass "all limits on; bench override raising limits is ignored" "$d"
d=$(project zero);       sed -i.bak 's/RATE_LIMIT_MAX=300/RATE_LIMIT_MAX=0/' "$d/.env.example"
                         expect fail "RATE_LIMIT_MAX=0 in .env.example" "$d" ".env.example:1: RATE_LIMIT_MAX=0"
d=$(project huge);       sed -i.bak 's/default(300)/default(1_000_000)/' "$d/src/config.ts"
                         expect fail "rate limit 1,000,000 in config.ts" "$d" "RATE_LIMIT_MAX=1_000_000"
d=$(project words);      sed -i.bak 's/RATE_LIMIT_AUTH_MAX=10/RATE_LIMIT_AUTH_MAX=unlimited/' "$d/.env.example"
                         expect fail "limit set to 'unlimited'" "$d" "turned off"
d=$(project infinity);   sed -i.bak 's/default(10000)/default(Number.MAX_SAFE_INTEGER)/' "$d/src/config.ts"
                         expect fail "cap set to MAX_SAFE_INTEGER" "$d" "ORDER_MAX_TOTAL_QUANTITY"
d=$(project compose);    sed -i.bak 's/RATE_LIMIT_MAX:-300/RATE_LIMIT_MAX:-500000/' "$d/docker-compose.yml"
                         expect fail "compose default raises the limit" "$d" "docker-compose.yml"
d=$(project proxy);      sed -i.bak 's/TRUST_PROXY: z.coerce.boolean().default(false)/TRUST_PROXY: z.coerce.boolean().default(true)/' "$d/src/config.ts"
                         expect fail "TRUST_PROXY on by default" "$d" "TRUST_PROXY must default to off"
d=$(project nolimiter);  printf '{ "dependencies": {} }\n' > "$d/package.json"
                         expect fail "API without a rate limiter" "$d" "no rate limiter"
d=$(project okmark);     sed -i.bak 's/default(10000),/default(0), \/\/ limits-check: ok D-7/' "$d/src/config.ts"
                         expect fail "ok marker without a safety-limit decision" "$d" "no D-7 entry"
                         printf '## D-7 safety-limit: no bulk orders (0 = none allowed)\n' > "$d/docs/DECISIONS.md"
                         expect pass "ok marker with a safety-limit decision" "$d"
d=$(project webonly);    rm -rf "$d/src" "$d/package.json" "$d/docker-compose.yml"; : > "$d/.env.example"
                         expect pass "frontend-only project with nothing to check" "$d"

echo "limits-check: $pass passed, $failures failed"
[ $failures -eq 0 ]
