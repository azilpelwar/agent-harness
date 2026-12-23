#!/usr/bin/env bash
# Tests for the self-checking scripts: rule-checks.sh, ops-check.sh, lessons-check.sh, review-model.sh and the
# scope of mutation.sh. Each check must pass on a clean project and fail on a seeded violation.
# Run: ./tests/self-check-test.sh   (TEST_BASH=/bin/bash runs the scripts under macOS bash 3.2)
set -uo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/selfcheck-test.XXXXXX")" && pwd)"
trap 'rm -rf "$tmp"' EXIT
B="${TEST_BASH:-bash}"
pass=0; failures=0
ok()  { pass=$((pass + 1)); }
bad() { failures=$((failures + 1)); echo "  ✗ $*"; }
g() { git -c user.email=t@example.com -c user.name=t "$@"; }

# project <name>: a clean API project (CAP_DEPLOY=yes) that passes every check.
project() {
  local d="$tmp/$1"
  mkdir -p "$d/scripts" "$d/src/modules/events" "$d/src/db" "$d/test/workload/actions" "$d/migrations" "$d/docs/harness" "$d/docs/stories" "$d/.claude/agents"
  for s in harness-env.sh rule-checks.sh ops-check.sh lessons-check.sh review-model.sh mutation.sh; do cp "$repo/template/scripts/$s" "$d/scripts/"; done
  cp "$repo/template/harness.env" "$d/"; cp "$repo/template/docs/harness/LESSONS.md" "$d/docs/harness/"
  cp "$repo/template/.claude/agents/"*.md "$d/.claude/agents/"
  sed -i.bak 's/^CAP_DEPLOY=no/CAP_DEPLOY=yes/' "$d/harness.env" && rm -f "$d/harness.env.bak"
  printf '{ "name": "x", "engines": { "node": ">=24" }, "dependencies": { "fastify": "^5.0.0" } }\n' > "$d/package.json"
  echo 24 > "$d/.nvmrc"; echo 'FROM node:24-alpine' > "$d/Dockerfile"
  printf 'export const config = z.object({\n  PORT: z.coerce.number().default(3000),\n}).parse(process.env);\n' > "$d/src/config.ts"
  echo 'PORT=3000' > "$d/.env.example"
  echo 'export const pool = new pg.Pool();' > "$d/src/db/pool.ts"
  printf "export async function routes(app) {\n  app.get('/livez', async () => ({ ok: true }));\n  app.post('/events', h);\n}\n" > "$d/src/modules/events/routes.ts"
  printf 'export const get = (c, id) => c.query(`select * from events where id = $1`, [id]);\n' > "$d/src/modules/events/repo.ts"
  printf "// @covers events\nit('livez', () => inject('/livez'));\nit('migrates 002_events.sql over old rows', () => {});\n" > "$d/test/health.test.ts"
  echo 'export const actions = [];' > "$d/test/workload/actions/events.ts"
  printf "SET LOCAL lock_timeout = '5s';\nSET LOCAL statement_timeout = '60s';\nCREATE EXTENSION IF NOT EXISTS pgcrypto;\n" > "$d/migrations/001_init.sql"
  printf "SET LOCAL lock_timeout = '5s';\nSET LOCAL statement_timeout = '60s';\nCREATE TABLE events (id uuid primary key);\n" > "$d/migrations/002_events.sql"
  printf '## Versions\n| fastify | 5 |\n' > "$d/docs/PLAN.md"
  printf '# x\n## 16. Runtime\n- **Alerts:** errors to the error tracker, downtime by an uptime check, both to the on-call email\n## 17. Open\n' > "$d/SPEC.md"
  printf '# Operations\n## Backups\n## Migrations\n## Logs\n## Health\n## Alerts\n' > "$d/docs/OPERATIONS.md"
  printf '# ST-01 · events · slice\nRisk: 🔴 stock — seats\n## Files\n- Writes: src/modules/events/**, test/events.test.ts\n' > "$d/docs/stories/ST-01-events.md"
  (cd "$d" && git init -q && g add -A && g commit -qm init)
  echo "$d"
}
run() { (cd "$1" && shift && "$B" "$@") > "$tmp/out" 2>&1; }
expect_pass() { if run "$@"; then ok; else bad "expected pass: ${*:2}"; sed 's/^/      /' "$tmp/out" | head -8; fi; }
expect_fail() { local name="$1"; shift; if run "$@"; then bad "expected fail ($name): ${*:2}"; elif grep -qF -- "$name" "$tmp/out"; then ok; else bad "failed without naming $name"; sed 's/^/      /' "$tmp/out" | head -8; fi; }

echo "1. Clean project passes"
p="$(project clean)"
expect_pass "$p" scripts/rule-checks.sh
expect_pass "$p" scripts/rule-checks.sh --release
expect_pass "$p" scripts/ops-check.sh
expect_pass "$p" scripts/ops-check.sh --release
expect_pass "$p" scripts/lessons-check.sh
[ "$(cd "$p" && "$B" scripts/rule-checks.sh --list | grep -c .)" -eq 25 ] && ok || bad "rule-checks --list should name 25 checks"

echo "2. rule-checks fails on each seeded violation"
p="$(project rules)"
echo '-- edited' >> "$p/migrations/001_init.sql";                                             expect_fail migrations-immutable "$p" scripts/rule-checks.sh; (cd "$p" && git checkout -q migrations)
printf 'export const f = (c, id) => c.query(\n  `select * from t\n   where id = ${id}`);\n' > "$p/src/modules/events/bad.ts"; expect_fail sql-interpolation "$p" scripts/rule-checks.sh
printf 'export const f = (c, col) => c.query(`select ${col} from t`); // rule-ok: sql-interpolation from COLUMNS map\n' > "$p/src/modules/events/bad.ts"; expect_pass "$p" scripts/rule-checks.sh; rm "$p/src/modules/events/bad.ts"
echo "app.get('/x', () => pool.query('select 1'));" >> "$p/src/modules/events/routes.ts";      expect_fail routes-no-sql "$p" scripts/rule-checks.sh; (cd "$p" && git checkout -q src)
echo 'export const x = (reply) => reply.code(404);' >> "$p/src/modules/events/repo.ts";         expect_fail repo-no-http "$p" scripts/rule-checks.sh; (cd "$p" && git checkout -q src)
echo 'export const p2 = new Pool();' >> "$p/src/db/pool.ts";                                    expect_fail one-pool "$p" scripts/rule-checks.sh; (cd "$p" && git checkout -q src)
echo "vi.mock('../src/db/pool.js');" > "$p/test/m.test.ts";                                     expect_fail no-db-mock "$p" scripts/rule-checks.sh; rm "$p/test/m.test.ts"
rm "$p/test/workload/actions/events.ts";                                                        expect_fail workload-coverage "$p" scripts/rule-checks.sh; (cd "$p" && git checkout -q test)
printf '  JWT_SECRET: z.string(),\n' >> "$p/src/config.ts";                                     expect_fail env-example "$p" scripts/rule-checks.sh; (cd "$p" && git checkout -q src)
echo 22 > "$p/.nvmrc";                                                                          expect_fail node-pinned "$p" scripts/rule-checks.sh; echo 24 > "$p/.nvmrc"
printf '{ "name": "x", "engines": { "node": ">=24" }, "dependencies": { "fastify": "^5.0.0", "zod": "4.1.0-beta.2" } }\n' > "$p/package.json"
expect_fail no-prerelease "$p" scripts/rule-checks.sh; expect_fail deps-recorded "$p" scripts/rule-checks.sh; (cd "$p" && git checkout -q package.json)
sed -i.bak 's/^CAP_LLM=no/CAP_LLM=yes/' "$p/harness.env"; echo "import OpenAI from 'openai';" > "$p/src/modules/events/ai.ts"
expect_fail llm-sdk-in-adapter "$p" scripts/rule-checks.sh; rm "$p/src/modules/events/ai.ts"; mv "$p/harness.env.bak" "$p/harness.env"
printf -- '---\nname: x\nmodel: haiku\n---\n' > "$p/.claude/agents/x.md";                         expect_fail models-allowed "$p" scripts/rule-checks.sh; rm "$p/.claude/agents/x.md"
mkdir -p "$p/test/fixtures/media"; dd if=/dev/zero of="$p/test/fixtures/media/big.wav" bs=1024 count=600 2>/dev/null
expect_fail media-fixtures-small "$p" scripts/rule-checks.sh; rm -r "$p/test/fixtures"
echo '- [x] CR-1 discount codes' >> "$p/docs/PLAN.md";                                         expect_pass "$p" scripts/rule-checks.sh; expect_fail cr-in-changelog "$p" scripts/rule-checks.sh --release
(cd "$p" && git checkout -q docs)
mkdir -p "$p/web/src/pages" "$p/web/e2e"; echo '{}' > "$p/web/package.json"
echo 'const r = fetch("/api/x");' > "$p/web/src/pages/A.tsx";                                   expect_fail web-fetch-in-client "$p" scripts/rule-checks.sh
echo '<div dangerouslySetInnerHTML={{ __html: x }} />' > "$p/web/src/pages/A.tsx";             expect_fail web-no-raw-html "$p" scripts/rule-checks.sh
echo '<div className="bg-blue-500" />' > "$p/web/src/pages/A.tsx";                              expect_fail web-design-tokens "$p" scripts/rule-checks.sh
echo '<div className="bg-ds-card text-ds-muted" />' > "$p/web/src/pages/A.tsx";                 expect_pass "$p" scripts/rule-checks.sh
echo 'await page.waitForTimeout(500);' > "$p/web/e2e/a.spec.ts";                               expect_fail web-no-wait-timeout "$p" scripts/rule-checks.sh

echo "2b. ci.md rule checks"
p="$(project ci)"
wfs="$repo/template/harness/templates/github/workflows"; W="$p/.github/workflows"
mkdir -p "$W" "$p/.githooks"; cp "$wfs/"*.yml "$W/"; cp -p "$repo/template/.githooks/pre-push" "$p/.githooks/"
hook_pkg() { printf '{ "name": "x", "engines": { "node": ">=24" }, "scripts": { "prepare": "%s" }, "dependencies": { "fastify": "^5.0.0" } }\n' "$1" > "$p/package.json"; }
hook_pkg 'git config core.hooksPath .githooks || true';                                         expect_pass "$p" scripts/rule-checks.sh
hook_pkg 'git config core.hooksPath .githooks';                                                 expect_fail pre-push-hook "$p" scripts/rule-checks.sh
hook_pkg 'git config core.hooksPath .githooks || true'
chmod -x "$p/.githooks/pre-push";                                                               expect_fail "not executable" "$p" scripts/rule-checks.sh; chmod +x "$p/.githooks/pre-push"
mkdir -p "$p/web"; echo '{}' > "$p/web/package.json";                                           expect_pass "$p" scripts/rule-checks.sh
sed '/^  e2e:/,$d' "$wfs/ci.yml" > "$W/ci.yml";                                                 expect_fail "browser tests" "$p" scripts/rule-checks.sh; mv "$p/web" "$p/.git/web-off"
sed 's/CHECK_SCOPE=full //' "$wfs/ci.yml" > "$W/ci.yml";                                        expect_fail ci-full-checks "$p" scripts/rule-checks.sh
sed '/ci-already-passed/d' "$wfs/ci.yml" > "$W/ci.yml";                                         expect_fail ci-main-skip "$p" scripts/rule-checks.sh
sed 's/^    runs-on: ubuntu-latest/    runs-on: macos-latest/' "$wfs/ci.yml" > "$W/ci.yml";      expect_fail ci-macos-reason "$p" scripts/rule-checks.sh
sed 's/^    runs-on: ubuntu-latest/    runs-on: macos-latest # rule-ok: ci-macos-reason iOS build/' "$wfs/ci.yml" > "$W/ci.yml"; expect_pass "$p" scripts/rule-checks.sh
cp "$wfs/ci.yml" "$W/ci.yml"
printf 'on:\n  push:\n    branches: [main]\njobs:\n  image:\n    steps:\n      - run: docker build -t x .\n' > "$W/image.yml"; expect_fail ci-image-inputs "$p" scripts/rule-checks.sh
printf 'on:\n  push:\n    paths: [Dockerfile, src/**]\njobs:\n  image:\n    steps:\n      - run: docker build -t x .\n' > "$W/image.yml"; expect_pass "$p" scripts/rule-checks.sh
printf 'on:\n  workflow_dispatch:\njobs:\n  a:\n    steps:\n      - uses: trstringer/manual-approval@v1\n' > "$W/image.yml"; expect_fail ci-no-approval "$p" scripts/rule-checks.sh

echo "3. ops-check"
p="$(project ops)"
printf 'CREATE TABLE holds (id uuid);\n' > "$p/migrations/003_holds.sql";                        expect_fail "no SET LOCAL lock_timeout" "$p" scripts/ops-check.sh
printf "SET LOCAL lock_timeout = '5s';\nSET LOCAL statement_timeout = '60s';\nALTER TABLE events DROP COLUMN name;\n" > "$p/migrations/003_holds.sql"
echo "it('003_holds.sql keeps old rows', () => {});" >> "$p/test/health.test.ts";               expect_fail "without '-- contract:" "$p" scripts/ops-check.sh
(cd "$p" && g add -A && g commit -qm wip && g tag v1.0.0)
sed -i.bak '1i\
-- contract: v1.0.0
' "$p/migrations/003_holds.sql"; rm -f "$p/migrations/003_holds.sql.bak";                       expect_fail "already in release" "$p" scripts/ops-check.sh
(cd "$p" && git reset -q --hard v1.0.0~1 && git tag -d v1.0.0 >/dev/null && g tag v1.0.0 && echo x > n && g add -A && g commit -qm next)
printf -- "-- contract: v1.0.0\nSET LOCAL lock_timeout = '5s';\nSET LOCAL statement_timeout = '60s';\nALTER TABLE events DROP COLUMN name;\n" > "$p/migrations/003_holds.sql"
echo "it('003_holds.sql keeps old rows', () => {});" >> "$p/test/health.test.ts";               expect_pass "$p" scripts/ops-check.sh
echo 'console.log("hi")' >> "$p/src/modules/events/repo.ts";                                    expect_fail "console.*" "$p" scripts/ops-check.sh; (cd "$p" && git checkout -q src)
sed -i.bak "s|/livez|/alive|" "$p/src/modules/events/routes.ts"; rm -f "$p/src/modules/events/routes.ts.bak"; expect_fail "no liveness route" "$p" scripts/ops-check.sh; (cd "$p" && git checkout -q src)
printf '# x\n## 16. Runtime\n- **Alerts:** where errors and downtime are reported\n' > "$p/SPEC.md";  expect_pass "$p" scripts/ops-check.sh; expect_fail "open question" "$p" scripts/ops-check.sh --release
sed -i.bak 's/^CAP_DEPLOY=yes/CAP_DEPLOY=no/' "$p/harness.env"; expect_pass "$p" scripts/ops-check.sh --release

echo "4. lessons-check"
p="$(project lessons)"
expect_fail "no release section" "$p" scripts/lessons-check.sh --release
sha="$(cd "$p" && git rev-parse --short HEAD)"
printf '\n## 2026-12-11 · release at %s\n| Finding | Prevented by the harness? | Proposed rule text or check | Harness file |\n|---|---|---|---|\n| Oversell | yes: a check | workload action | |\n' "$sha" >> "$p/docs/harness/LESSONS.md"
expect_fail "empty cell" "$p" scripts/lessons-check.sh --release
sed -i.bak 's/| workload action | |/| workload action | harness\/rules\/testing.md |/' "$p/docs/harness/LESSONS.md"; rm -f "$p/docs/harness/LESSONS.md.bak"
expect_pass "$p" scripts/lessons-check.sh --release
echo 'export const y = 1;' >> "$p/src/db/pool.ts"; (cd "$p" && g commit -qam code)
expect_fail "code changed after" "$p" scripts/lessons-check.sh --release

echo "5. review-model and mutation scope"
p="$(project models)"
[ "$(cd "$p" && "$B" scripts/review-model.sh claude-opus-5-5 | head -1)" = "fable" ] && ok || bad "opus builder → fable reviewer"
[ "$(cd "$p" && "$B" scripts/review-model.sh fable | head -1)" = "opus" ] && ok || bad "fable builder → opus reviewer"
(cd "$p" && MODEL_TIERS=sonnet "$B" scripts/review-model.sh sonnet | tail -1 | grep -q 'same family (only one family') && ok || bad "one family is reported, not failed"
(cd "$p" && "$B" scripts/mutation.sh --list) > "$tmp/out" 2>&1
[ "$(cat "$tmp/out")" = "$(printf 'src/modules/events/repo.ts\nsrc/modules/events/routes.ts')" ] && ok || { bad "mutation scope from the 🔴 card"; cat "$tmp/out"; }
sed -i.bak 's/^Risk: 🔴.*/Risk: 🟢 routine/' "$p/docs/stories/ST-01-events.md"
(cd "$p" && "$B" scripts/mutation.sh) 2>&1 | grep -q 'nothing to mutate' && ok || bad "no 🔴 card: nothing to mutate, exit 0"
echo 'x // Stryker disable all' >> "$p/src/modules/events/repo.ts"
(cd "$p" && MUTATION_PATHS='src/modules/events/**' "$B" scripts/mutation.sh) > "$tmp/out" 2>&1 && bad "blanket Stryker disable must fail" || { grep -q 'Stryker disable comments' "$tmp/out" && ok || bad "blanket disable message"; }

echo
echo "$pass passed, $failures failed"
[ $failures -eq 0 ]
