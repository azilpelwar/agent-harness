#!/usr/bin/env bash
# Gate for the lessons loop (docs/harness/LESSONS.md): /redteam and /release answer, for each finding, whether a
# harness rule or check would have prevented it. Instant.
#   lessons-check.sh --release   passes when LESSONS.md has a "## <YYYY-MM-DD> · release at <commit>" section whose
#                                commit is HEAD or an ancestor with no later commit outside docs/, every table row in
#                                it fills all four columns, and (when docs/REDTEAM.md exists) a "redteam at" section
#                                exists too.
#   lessons-check.sh             format only: every section heading and row is well formed.
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
f=docs/harness/LESSONS.md
[ -f "$f" ] || { echo "❌ $f is missing (install.sh adds it)"; exit 1; }
err=0; bad() { echo "❌ $*"; err=1; }
body="$(awk '/^## Entries/{f=1;next} f' "$f" | sed '/<!--/,/-->/d')"
# rows: every table row inside a section has 4 non-empty cells
printf '%s\n' "$body" | awk -F'|' '
  /^## /{sec=$0; next}
  /^\|/ && !/^\|[- |]+\|$/ && !/^\| *Finding *\|/ {
    for (i = 2; i <= 5; i++) { c = $i; gsub(/^ +| +$/, "", c); if (c == "") { print sec ": row with an empty cell: " $0; break } }
  }' | while IFS= read -r l; do echo "❌ $l"; done | grep . && err=1
printf '%s\n' "$body" | grep -E '^## ' | grep -vE '^## [0-9]{4}-[0-9]{2}-[0-9]{2} · (redteam|release) at [0-9a-f]{7,40}$' \
  | while IFS= read -r l; do echo "❌ bad heading (want '## YYYY-MM-DD · redteam|release at <commit>'): $l"; done | grep . && err=1

if [ "${1:-}" = "--release" ]; then
  if [ -f docs/REDTEAM.md ] && ! printf '%s\n' "$body" | grep -qE '^## .* · redteam at '; then
    bad "docs/REDTEAM.md exists but $f has no redteam section: answer the lessons question for its findings (/redteam last step)"
  fi
  head="$(printf '%s\n' "$body" | grep -E '^## .* · release at [0-9a-f]+$' | tail -1)"
  if [ -z "$head" ]; then bad "no release section in $f (/release: lessons step)"
  else
    sha="${head##* }"
    if ! git cat-file -e "$sha^{commit}" 2>/dev/null; then bad "release section names unknown commit $sha"
    elif ! git merge-base --is-ancestor "$sha" HEAD; then bad "release section commit $sha is not in this branch's history"
    else
      later="$(git log --format='%h %s' "$sha..HEAD" -- . ':(exclude)docs' | head -5)"
      [ -z "$later" ] || { bad "code changed after the lessons section for $sha: rerun the lessons step"; printf '%s\n' "$later" | sed 's/^/   /'; }
    fi
    sec="$(printf '%s\n' "$body" | awk -v h="$head" '$0==h{f=1;next} /^## /{f=0} f')"
    printf '%s\n' "$sec" | grep -qE '^\| |^No findings\.' || bad "release section $sha has neither rows nor 'No findings.'"
  fi
fi
[ $err = 0 ] && echo "✅ lessons: $f is well formed$([ "${1:-}" = "--release" ] && echo ' and covers this release')"
exit $err
