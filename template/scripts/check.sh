#!/usr/bin/env bash
# Definition-of-done checks. Exit non-zero on the first failure.
# The web block runs only when the project has a UI (web/ exists, created by /scaffold when docs/SCREENS.md exists).
set -euo pipefail
echo "▶ lint";      npm run -s lint
echo "▶ typecheck"; npm run -s typecheck
echo "▶ tests";     npm test --silent
if [ -f web/package.json ]; then
  echo "▶ web lint";      npm --prefix web run -s lint
  echo "▶ web typecheck"; npm --prefix web run -s typecheck
  echo "▶ web tests";     npm --prefix web test --silent
  if [ "${SKIP_E2E:-0}" = "1" ]; then
    echo "⚠️  web e2e skipped (SKIP_E2E=1)"
  else
    echo "▶ web e2e + axe"; npm --prefix web run -s e2e
  fi
fi
echo "✅ all checks passed"
