#!/usr/bin/env bash
# Copied by /scaffold to docker/e2e-run.sh. Entry point of the `e2e` service in docker-compose.e2e.yml: install Linux
# dependencies inside the pinned Playwright image, then run Playwright with the given arguments, e.g.
# `--project=visual`, `--project=chromium --shard=1/3` or a spec path.
set -euo pipefail
cd /work
want="$(node -p "(require('./web/package-lock.json').packages['node_modules/@playwright/test']||{}).version||''")"
if [ -n "$want" ] && ! grep -q "v$want-" /work/docker-compose.e2e.yml; then
  echo "❌ docker-compose.e2e.yml pins another Playwright image than @playwright/test $want in web/package-lock.json."
  echo "   Set its image to mcr.microsoft.com/playwright:v$want-noble, then run 'make visual UPDATE=1' and review the diff."
  exit 1
fi
npm ci --no-audit --no-fund --loglevel=error
npm ci --prefix web --no-audit --no-fund --loglevel=error
cd web
exec npx playwright test "$@"
