#!/usr/bin/env bash
# Gate for /release: the human has said whether they stepped in manually during this build.
#   interventions-check.sh   passes only when docs/harness/INTERVENTIONS.md has a release check-in line
#                            ("- <YYYY-MM-DD> · release at <commit> · answer: ...") whose <commit> is HEAD or an
#                            ancestor of HEAD, with no commit after it touching anything outside docs/.
# The line is written only after the human answers the question in /release step 5. Never write it on their behalf.
# Exit 1 with the reason otherwise.
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
f=docs/harness/INTERVENTIONS.md
ask="Ask the human: \"Did you step in manually at any point in this build?\" and record their answer (/release step 5)."
[ -f "$f" ] || { echo "❌ $f is missing. $ask"; exit 1; }
line="$(grep -E '^- [0-9]{4}-[0-9]{2}-[0-9]{2} · release at [0-9a-f]{7,40} · answer: ' "$f" | tail -1)"
[ -n "$line" ] || { echo "❌ No release check-in in $f. $ask"; exit 1; }
sha="$(printf '%s' "$line" | sed -E 's/.* release at ([0-9a-f]+) .*/\1/')"
git cat-file -e "$sha^{commit}" 2>/dev/null || { echo "❌ Check-in names unknown commit $sha. $ask"; exit 1; }
git merge-base --is-ancestor "$sha" HEAD || { echo "❌ Check-in commit $sha is not in this branch's history. $ask"; exit 1; }
later="$(git log --format='%h %s' "$sha..HEAD" -- . ':(exclude)docs' | head -5)"
if [ -n "$later" ]; then
  echo "❌ Code changed after the last check-in ($sha). $ask"
  printf '%s\n' "$later" | sed 's/^/   /'
  exit 1
fi
echo "✅ Interventions answered for this release: $line"
