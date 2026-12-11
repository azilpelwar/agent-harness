#!/usr/bin/env bash
# make mutation: mutation testing (StrykerJS) on the modules of high-risk steps. A passing test suite only proves
# the tests pass; a mutant that survives proves a test could not fail. Slow (roughly 10–40 minutes for a few
# modules; reruns are incremental): runs at /release and when the human asks, never in a step's gate.
#
#   scripts/mutation.sh            mutate, report to docs/MUTATION.md, exit 1 on any unexplained survivor
#   FORCE=1 scripts/mutation.sh    ignore the incremental cache (.harness/stryker-incremental.json)
#   scripts/mutation.sh --list     print the files in scope and exit
#
# Scope: the src/ paths on the `- Writes:` line of every story card whose `Risk:` is 🔴 (auth, money, stock, holds,
# ownership, concurrency, expiry; docs/stories/ST-*.md), plus MUTATION_PATHS (space-separated paths or dir/**) if set.
# Test files are never mutated. No high-risk card writing under src/, or CAP_API=no: nothing to do, exit 0.
#
# Every survivor (Survived or NoCoverage) is either killed by a new or stronger test, or marked equivalent on the
# line above it with `// Stryker disable next-line <Mutator>: <why the mutant behaves exactly like the original>`.
# Refused: a disable without `next-line`, a disable of `all`, or one without a reason. Ignored mutants that carry a
# reason count as explained and are listed in the report.
# Databases: Stryker runs MUTATION_CONCURRENCY workers, each with STRYKER_MUTATOR_WORKER=<n>; the vitest global setup
# (from /scaffold) then uses its own database app_test_w<n>, so workers never share rows.
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
. ./scripts/harness-env.sh
list_only=0; [ "${1:-}" = "--list" ] && list_only=1

if [ "$CAP_API" = "no" ]; then echo "mutation: CAP_API=no, no server modules to mutate (skipped)"; exit 0; fi

# Paths from 🔴 cards (prefixes: "src/x/" for "src/x/**", exact paths otherwise).
prefixes="$(
  for c in docs/stories/ST-*.md; do
    [ -f "$c" ] || continue
    grep -qE '^Risk: *🔴' "$c" || continue
    sed -n 's/^- Writes: *//p' "$c" | tr ',' '\n'
  done
  for p in ${MUTATION_PATHS:-}; do echo "$p"; done
)"
prefixes="$(printf '%s\n' "$prefixes" | sed 's/^ *//; s/ *$//; s/(.*//; s/ .*//; s/\*\*.*$//; s/\*.*$//' | grep '^src/' | sort -u)"
# (awk, not a here-doc inside $( ): macOS bash 3.2 cannot parse that)
files="$(git ls-files --cached --others --exclude-standard -- src | grep -E '\.(ts|tsx|js|mjs|cjs)$' \
  | grep -vE '(\.test\.|\.spec\.|/__tests__/|\.d\.ts$)' \
  | PREFIXES="$prefixes" awk 'BEGIN { n = split(ENVIRON["PREFIXES"], p, "\n") }
      { for (i = 1; i <= n; i++) if (p[i] != "" && ($0 == p[i] || index($0, p[i]) == 1)) { print; next } }' | sort -u)"
if [ -z "$files" ]; then
  echo "mutation: no high-risk modules (no 🔴 story card writes under src/, MUTATION_PATHS empty): nothing to mutate"
  exit 0
fi
if [ $list_only = 1 ]; then printf '%s\n' "$files"; exit 0; fi

# Equivalent-mutant markers must be narrow and explained.
bad="$(printf '%s\n' "$files" | while IFS= read -r f; do
  grep -nE 'Stryker +disable' "$f" | while IFS= read -r l; do
    body="${l#*Stryker}"
    if ! printf '%s' "$body" | grep -qE '^ +disable +next-line +[A-Za-z, ]+: *.{8,}'; then echo "$f:$l"
    elif printf '%s' "$body" | grep -qE 'next-line +([A-Za-z, ]*[ ,])?all([ ,:]|$)'; then echo "$f:$l"; fi
  done
done)"
if [ -n "$bad" ]; then
  echo "❌ Stryker disable comments must be '// Stryker disable next-line <Mutator>: <why it is equivalent>' (no 'all', no block disables):"
  printf '%s\n' "$bad" | sed 's/^/   /'; exit 1
fi

if ! npx --no-install stryker --version >/dev/null 2>&1; then
  echo "❌ StrykerJS is not installed. Add @stryker-mutator/core and @stryker-mutator/vitest-runner (versions from the"
  echo "   docs/PLAN.md Versions table, harness/rules/versions.md) as dev dependencies, then rerun make mutation."
  exit 1
fi

mkdir -p .harness docs
inc=(--incremental --incrementalFile .harness/stryker-incremental.json)
[ "${FORCE:-0}" = "1" ] && inc+=(--force)
mutate="$(printf '%s\n' "$files" | paste -sd, -)"
echo "▶ mutation testing: $(printf '%s\n' "$files" | wc -l | tr -d ' ') files, $MUTATION_CONCURRENCY workers"
start=$(date +%s)
npx --no-install stryker run --testRunner vitest --reporters json,clear-text,progress \
  --concurrency "$MUTATION_CONCURRENCY" --tempDirName .harness/stryker-tmp "${inc[@]}" --mutate "$mutate"
rc=$?
report=reports/mutation/mutation.json
[ $rc -eq 0 ] && [ -f "$report" ] || { echo "❌ Stryker failed (exit $rc) or wrote no $report"; exit 1; }

printf '%s · mutation · %s · done\n' "$(date -u +%FT%TZ)" "$(( $(date +%s) - start ))" >> .harness/timings.log
REPORT="$report" COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo none)" node -e '
const fs = require("fs");
const r = JSON.parse(fs.readFileSync(process.env.REPORT, "utf8"));
const DEFAULT = "Ignored using a comment";
let killed = 0, survived = [], explained = [], perFile = [];
for (const [file, f] of Object.entries(r.files)) {
  let k = 0, s = 0;
  for (const m of f.mutants) {
    const at = `${file}:${m.location.start.line}`;
    if (m.status === "Killed" || m.status === "Timeout") { k++; continue; }
    if (m.status === "Survived" || m.status === "NoCoverage") { s++; survived.push({ at, m }); continue; }
    if (m.status === "Ignored") {
      if (!m.statusReason || m.statusReason.trim() === DEFAULT) { s++; survived.push({ at, m }); }
      else explained.push({ at, m });
    }
  }
  killed += k; perFile.push([file, k, s]);
}
const total = killed + survived.length;
const pct = (k, n) => (n ? ((100 * k) / n).toFixed(1) : "100.0") + "%";
const cell = (t) => String(t ?? "").replace(/\|/g, "\\|").replace(/\s+/g, " ").slice(0, 120);
const out = [];
out.push("# Mutation report", "");
out.push(`Run: ${new Date().toISOString().slice(0, 10)} at ${process.env.COMMIT} · scope: modules of 🔴 story cards (scripts/mutation.sh)`);
out.push(`Score: ${pct(killed, total)} (${killed} killed of ${total}; ${explained.length} marked equivalent, not counted) · unexplained survivors: ${survived.length}`, "");
out.push("| File | Killed | Survived | Score |", "|---|---|---|---|");
for (const [f, k, s] of perFile) out.push(`| ${f} | ${k} | ${s} | ${pct(k, k + s)} |`);
out.push("", "## Unexplained survivors (each needs a test that kills it, or an equivalence comment)", "");
if (!survived.length) out.push("None.");
else { out.push("| Where | Mutator | Status | Replacement |", "|---|---|---|---|");
  for (const { at, m } of survived) out.push(`| ${at} | ${m.mutatorName} | ${m.status} | \`${cell(m.replacement)}\` |`); }
out.push("", "## Marked equivalent", "");
if (!explained.length) out.push("None.");
else { out.push("| Where | Mutator | Reason |", "|---|---|---|");
  for (const { at, m } of explained) out.push(`| ${at} | ${m.mutatorName} | ${cell(m.statusReason)} |`); }
fs.writeFileSync("docs/MUTATION.md", out.join("\n") + "\n");
console.log(out.slice(2, 4).join("\n"));
if (survived.length) {
  console.log("❌ unexplained survivors (docs/MUTATION.md):");
  for (const { at, m } of survived.slice(0, 40)) console.log(`   ${at}  ${m.mutatorName}  ${m.status}  ${cell(m.replacement)}`);
  process.exit(1);
}
console.log("✅ every mutant killed or explained (docs/MUTATION.md)");
'
