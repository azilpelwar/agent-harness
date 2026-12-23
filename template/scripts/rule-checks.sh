#!/usr/bin/env bash
# Harness rules that a script can verify, as checks instead of prose. Static (grep and config reads, about a second):
# runs in every `make check` (phase `rules`). Each check names the rule it enforces and skips itself when the
# capability or files it needs are absent, so a small app is never forced through it.
#   scripts/rule-checks.sh             every check
#   scripts/rule-checks.sh --release   also the release-only checks (/release step 1)
#   scripts/rule-checks.sh --list      names and the rule each one enforces
# Escape hatch for a deliberate exception: a trailing `// rule-ok: <check> <why>` comment on that line (or `-- rule-ok:`
# in SQL). The reviewer reads every one; an exception without a reason is a finding.
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
. ./scripts/harness-env.sh
release=0; [ "${1:-}" = "--release" ] && release=1
fails=0
report() { # report <check> <message> <hits...>
  local name="$1" msg="$2"; shift 2
  [ -n "$*" ] || return 0
  echo "❌ $name: $msg"; printf '%s\n' "$@" | head -15 | sed 's/^/   /'; fails=$((fails + 1))
}
code() { # code <grep -E pattern> <dirs...>: matches in source files, minus `rule-ok` lines, tests and kit copies
  local pat="$1"; shift
  local d; for d in "$@"; do [ -d "$d" ] || continue
    grep -rnE "$pat" "$d" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.mjs' 2>/dev/null
  done | grep -v 'rule-ok:'
}
tiers="$(printf '%s' "$MODEL_TIERS" | tr ' ' '\n')"
IFS=$'\n'   # every list below is one item per line

LIST="migrations-immutable   00-core.md / AGENTS.md: never edit an applied (committed) migration
sql-interpolation      AGENTS.md / security.md: parameterized SQL only, never \${} inside a query string
routes-no-sql          AGENTS.md layering: routes never contain SQL
repo-no-http           AGENTS.md layering: repos never know about HTTP
one-pool               correctness.md: one pg.Pool
no-db-mock             testing.md: don't mock the DB
workload-coverage      testing.md: every module with a write route has test/workload/actions/<module>.ts
web-fetch-in-client    ui.md: only web/src/api/client.ts calls fetch
web-no-raw-html        ui.md: no dangerouslySetInnerHTML
web-no-wait-timeout    ui.md: no fixed waitForTimeout in e2e
web-design-tokens      design-system.md: only ds-* colours, no raw hex, no shadows or gradients, icons only via Icon
env-example            security.md Deployment / scaffold: .env.example lists every variable src/config.ts reads
node-pinned            versions.md: .nvmrc, engines.node and Dockerfile FROM node: name the same major
no-prerelease          versions.md: no alpha, beta, rc, canary, next or nightly versions
deps-recorded          versions.md / 00-core.md: every direct dependency is in the PLAN.md Versions table or DECISIONS.md
llm-sdk-in-adapter     llm.md: only src/llm/ (and src/metering/) import a model or paid-vendor SDK
models-allowed         models.md: subagent models are families in MODEL_TIERS (or inherit)
media-fixtures-small   media.md: committed media fixtures are tiny (≤ 512 KB each)
ci-full-checks         ci.md: CI on a pull request runs make check in full scope, and the browser tests when web/ exists
ci-main-skip           ci.md: a workflow that runs on pull requests and on main skips main when the code already passed
ci-no-approval         ci.md: no workflow step waits for a person (known approval actions)
ci-image-inputs        ci.md: images build only when their inputs change
ci-macos-reason        ci.md: no macOS runner without a reason
pre-push-hook          ci.md: package.json "prepare" turns .githooks/pre-push on, and cannot break an image build
cr-in-changelog        docs.md (release only): every CR-n in docs/PLAN.md has a CHANGELOG.md entry"
if [ "${1:-}" = "--list" ]; then printf '%s\n' "$LIST"; exit 0; fi

# migrations-immutable: a migration file in HEAD is modified, deleted or renamed in the working tree.
if [ -d migrations ] && git rev-parse -q --verify HEAD >/dev/null; then
  report migrations-immutable "applied migrations are never edited: revert and add a new numbered file" \
    $(git diff --name-status HEAD -- migrations 2>/dev/null | awk '$1 ~ /^(M|D|R)/ {print $2}')
fi
# sql-interpolation: ${...} inside a template literal passed to .query( (multi-line aware).
srcs="$(find src -name '*.ts' ! -name '*.test.ts' 2>/dev/null)"
if [ -n "$srcs" ]; then
  hits="$(perl -0ne '
    while (/\.query\(\s*`([^`]*)`/g) { my ($sql, $at) = ($1, $-[0]);
      next unless $sql =~ /\$\{/; my $pre = substr($_, 0, $at); my $line = ($pre =~ tr/\n//) + 1;
      my $len = length($&); my ($l) = (split /\n/, substr($_, $at))[0];
      next if substr($_, $at, $len + 120) =~ /rule-ok:\s*sql-interpolation/; print "$ARGV:$line: $l\n"; }' $srcs 2>/dev/null)"
  report sql-interpolation 'interpolated SQL: pass values as $1, $2; whitelisted identifiers get "// rule-ok: sql-interpolation <map name>"' $hits
fi
report routes-no-sql "SQL in a routes file: move it to repo.ts" $(code '\.query\(|withTransaction|from .*db/pool' src/modules 2>/dev/null | grep '/routes\.')
report repo-no-http "HTTP in a repo file: return data, let the route map it" $(code 'FastifyRequest|FastifyReply|\breply\.|\.statusCode|\.code\([0-9]' src/modules | grep '/repo\.')
pools="$(code 'new (pg\.)?Pool\(' src | grep -v '\.test\.')"
[ "$(printf '%s' "$pools" | grep -c .)" -le 1 ] || report one-pool "more than one pg.Pool: import the one in src/db/pool.ts" $pools
report no-db-mock "tests run against the real Postgres, not a mock" $(code "vi\.mock\(['\"][^'\"]*(\bpg\b|db/pool|/repo)" test)
# workload-coverage
if [ "$CAP_API" = "yes" ] && [ "$CAP_DB" != "none" ] && [ -d src/modules ]; then
  missing=""; for r in src/modules/*/routes.ts; do [ -f "$r" ] || continue
    grep -qiE "\.(post|put|patch|delete)\(|method: *['\"](post|put|patch|delete)" "$r" || continue
    grep -q 'rule-ok: *workload-coverage' "$r" && continue
    m="$(basename "$(dirname "$r")")"; [ -f "test/workload/actions/$m.ts" ] || missing="$missing\n$r → test/workload/actions/$m.ts"
  done
  report workload-coverage "write routes with no workload actions (testing.md \"Random workload\"; a module that needs none: '// rule-ok: workload-coverage <why>' in routes.ts)" $(printf '%b' "$missing")
fi
if [ -f web/package.json ]; then
  report web-fetch-in-client "fetch outside web/src/api/client.ts" $(code '(^|[^.a-zA-Z_])fetch\(' web/src | grep -vE 'src/api/client\.|\.test\.')
  report web-no-raw-html "dangerouslySetInnerHTML: render user content as text" $(code 'dangerouslySetInnerHTML' web/src)
  report web-no-wait-timeout "fixed waits: wait for a role, label or response instead" $(code 'waitForTimeout\(' web/e2e)
  palette='slate|gray|zinc|neutral|stone|red|orange|amber|yellow|lime|green|emerald|teal|cyan|sky|blue|indigo|violet|purple|fuchsia|pink|rose'
  report web-design-tokens "off-system styling (design-system.md): use ds-* colours, the kit and Icon" \
    $(code "\b(bg|text|border|ring|fill|stroke|from|to|via|outline|divide|placeholder|accent|caret|decoration)-($palette)-[0-9]{2,3}\b|-\[#[0-9a-fA-F]{3,8}\]|['\"\`]#[0-9a-fA-F]{3}([0-9a-fA-F]{3}([0-9a-fA-F]{2})?)?['\"\`]|\bshadow-(sm|md|lg|xl|2xl|inner)\b|\bbg-(gradient|linear|radial|conic)-" web/src \
      | grep -vE 'src/styles/|src/design/tokens\.ts|\.test\.') \
    $(code "from ['\"]react-icons" web/src | grep -v 'components/ui/Icon\.')
fi
# env-example: every UPPER_CASE key of the zod env schema in src/config.ts appears in .env.example.
if [ -f src/config.ts ]; then
  missing=""; for k in $(sed -nE 's/^[[:space:]]+([A-Z][A-Z0-9_]+)[[:space:]]*:.*/\1/p' src/config.ts | sort -u); do
    grep -qE "^#? *$k=" .env.example 2>/dev/null || missing="$missing
$k"; done
  report env-example ".env.example lacks (add each with a safe placeholder):" $(printf '%b' "$missing")
fi
# node-pinned: .nvmrc vs engines.node vs Dockerfile FROM node:<major>.
if [ -f .nvmrc ]; then
  nv="$(tr -dc '0-9.' < .nvmrc | cut -d. -f1)"
  en="$(node -e 'const e=(require("./package.json").engines||{}).node||"";process.stdout.write((e.match(/\d+/)||[""])[0])' 2>/dev/null)"
  bad=""; [ "$en" = "$nv" ] || bad="package.json engines.node major '$en' ≠ .nvmrc $nv"

  for d in Dockerfile web/Dockerfile; do [ -f "$d" ] || continue
    for m in $(sed -nE 's/^FROM +node:([0-9]+).*/\1/p' "$d"); do [ "$m" = "$nv" ] || bad="$bad
$d: FROM node:$m ≠ .nvmrc $nv"; done; done
  report node-pinned "Node majors disagree (versions.md):" $(printf '%b' "$bad")
fi
# no-prerelease: dependency specs naming a pre-release.
report no-prerelease "pre-release versions (versions.md: never alpha, beta, rc, canary, next, nightly)" \
  $(grep -noHE '"[^"]+": *"([^"]*-(alpha|beta|rc|canary|next|nightly|insiders)[^"]*|next|canary|beta|nightly)"' package.json web/package.json 2>/dev/null | grep -vE '"(name|version|description)"')
# deps-recorded: once docs/PLAN.md has a Versions table, every direct dependency is named there or in DECISIONS.md.
if grep -q 'Versions' docs/PLAN.md 2>/dev/null; then
  known="$(cat docs/PLAN.md docs/DECISIONS.md 2>/dev/null)"; missing=""
  for p in $(node -e 'for (const f of ["package.json","web/package.json"]) { try { const j=require("./"+f); for (const k of Object.keys({...j.dependencies,...j.devDependencies})) console.log(k) } catch {} }' 2>/dev/null | sort -u); do
    base="${p#@types/}"; scope="${p%%/*}"
    printf '%s' "$known" | grep -qF -- "$p" && continue
    [ "$base" != "$p" ] && printf '%s' "$known" | grep -qF -- "$base" && continue
    case "$p" in @*/*) printf '%s' "$known" | grep -qF -- "$scope/" && continue ;; esac
    missing="$missing
$p"
  done
  report deps-recorded "dependencies with no row in docs/PLAN.md Versions and no reason in docs/DECISIONS.md:" $(printf '%b' "$missing")
fi
# llm-sdk-in-adapter
if [ "$CAP_LLM" = "yes" ] || [ "$CAP_METERING" != "none" ]; then
  sdk="openai|@anthropic-ai/sdk|@google/genai|@google/generative-ai|@mistralai/mistralai|cohere-ai|groq-sdk|ollama|@ai-sdk/[a-z-]+|ai|elevenlabs|@elevenlabs/[a-z-]+|@deepgram/sdk|replicate"
  report llm-sdk-in-adapter "model or paid-vendor SDK imported outside the adapters (src/llm/, src/metering/)" \
    $(code "from ['\"]($sdk)['\"]|require\(['\"]($sdk)['\"]\)" src web/src | grep -vE '^(src|web/src)/(llm|metering)/')
fi
# models-allowed
bad=""; for a in .claude/agents/*.md; do [ -f "$a" ] || continue
  m="$(awk 'NR==1 && /^---$/ {f=1; next} f && /^---$/ {exit} f && /^model:/ {sub(/^model: */, ""); print; exit}' "$a")"
  [ -z "$m" ] || [ "$m" = "inherit" ] && continue
  ok=0; for fam in $tiers; do case "$m" in *"$fam"*) ok=1 ;; esac; done; [ $ok = 1 ] || bad="$bad
$a: model $m"; done
report models-allowed "models outside MODEL_TIERS ($MODEL_TIERS)" $(printf '%b' "$bad")
# media-fixtures-small
[ -d test/fixtures/media ] && report media-fixtures-small "media fixtures over 512 KB (keep a few KB; generate large ones in the test)" \
  $(find test/fixtures/media -type f -size +512k 2>/dev/null)
# ci-*: the project's GitHub workflows, comment lines and `# rule-ok: <check>` lines left out.
wf() { sed -E 's/^[[:space:]]*#.*//' "$1"; }                       # keeps line numbers
# `grep >/dev/null`, not `grep -q`: with pipefail, -q can end sed early and turn a match into a failure.
wf_hits() { wf "$1" | grep -nE -- "$2" | grep -v 'rule-ok:' | sed "s|^|$1:|"; }
wf_on() { wf "$1" | grep -E "^  $2:[[:space:]]*(\{.*|\[.*|#.*)?$|^on:.*[^a-z_]$2([^a-z_]|$)" >/dev/null; }
pr_runs=""; no_skip=""; images=""; macos=""; approvals=""; has_pr=0
for f in .github/workflows/*.yml .github/workflows/*.yaml; do [ -f "$f" ] || continue
  macos="$macos
$(wf_hits "$f" '(runs-on|os):.*macos|^[[:space:]]*- *macos')"
  approvals="$approvals
$(wf_hits "$f" 'uses:.*(manual-approval|wait-for-approval|approval-action)')"
  if wf_on "$f" pull_request; then has_pr=1; pr_runs="$pr_runs
$(wf "$f")"
    if wf_on "$f" push && ! wf "$f" | grep -E '^    tags:|ci-already-passed\.sh|rule-ok: ci-main-skip' >/dev/null; then no_skip="$no_skip
$f"; fi
  fi
  if { wf_on "$f" pull_request || wf_on "$f" push; } && ! wf "$f" | grep -E '^    paths:|paths-filter|changed-files' >/dev/null; then images="$images
$(wf_hits "$f" 'docker (buildx |image )?build([[:space:]]|$)|docker compose .*(build|--build)|docker/(build-push|bake)-action')"; fi
done
if [ $has_pr = 1 ]; then
  bad=""
  printf '%s\n' "$pr_runs" | grep -E 'CHECK_SCOPE=full.*make check|CHECK_SCOPE: *.?full' >/dev/null || bad="no pull_request workflow runs: CHECK_SCOPE=full make check"
  if [ -f web/package.json ]; then printf '%s\n' "$pr_runs" | grep -E 'docker-compose\.e2e\.yml|make e2e|playwright test' >/dev/null || bad="$bad
web/ exists, but no pull_request workflow runs the browser tests"; fi
  report ci-full-checks "a pull request must run everything (harness/templates/github/workflows/ci.yml):" $bad
fi
report ci-main-skip "runs again on main after every merge: use the 'merged' job of harness/templates/github/workflows/ci.yml" $no_skip
report ci-no-approval "a step that waits for a person: move it to a workflow the human starts" $approvals
report ci-image-inputs "image built on every push: add 'paths:' with the image's inputs, or '# rule-ok: ci-image-inputs <why>' on the line" $images
report ci-macos-reason "macOS runner: use ubuntu-latest, or say why with '# rule-ok: ci-macos-reason <why>' on the line" $macos
# pre-push-hook
if [ -f .githooks/pre-push ] && [ -f package.json ]; then
  want='"prepare": "git config core.hooksPath .githooks || true"'
  prep="$(node -e 'process.stdout.write(String((require("./package.json").scripts||{}).prepare||""))' 2>/dev/null)"; bad=""
  case "$prep" in *"core.hooksPath .githooks || true"*) ;; *) bad="package.json scripts need $want (without '|| true' npm ci fails in an image that has no git)" ;; esac
  [ -x .githooks/pre-push ] || bad="$bad
.githooks/pre-push is not executable, so git ignores it: chmod +x .githooks/pre-push"
  report pre-push-hook "the pre-push hook is not active for everyone:" $bad
fi
# cr-in-changelog (release only)
if [ $release = 1 ] && [ -f docs/PLAN.md ]; then
  missing=""; for c in $(grep -oE '\bCR-[0-9]+\b' docs/PLAN.md | sort -u); do grep -qE "\b$c\b" CHANGELOG.md 2>/dev/null || missing="$missing
$c"; done
  report cr-in-changelog "change requests without a CHANGELOG.md entry (docs.md):" $(printf '%b' "$missing")
fi

[ $fails -eq 0 ] && { echo "✅ rule checks passed ($(printf '%s\n' "$LIST" | grep -c .) rules; scripts/rule-checks.sh --list)"; exit 0; }
echo "❌ $fails rule check(s) failed (exceptions: a '// rule-ok: <check> <why>' comment on the line)"; exit 1
