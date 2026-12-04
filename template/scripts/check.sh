#!/usr/bin/env bash
# Definition-of-done checks. Exit non-zero on the first failure.
set -euo pipefail
echo "▶ lint";      npm run -s lint
echo "▶ typecheck"; npm run -s typecheck
echo "▶ tests";     npm test --silent
echo "✅ all checks passed"
