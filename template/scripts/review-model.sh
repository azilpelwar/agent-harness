#!/usr/bin/env bash
# Which model family reviews or attacks work that <builder> built (harness/rules/models.md "Reviewer independence").
#   scripts/review-model.sh <builder model id or family>     e.g. claude-opus-5-5, opus
# Line 1: the family to launch the reviewer, the /security-audit test writer or the /redteam attacker on
#         (the Agent tool's `model`, or ATTACK_MODEL). Line 2: the line the review output starts with.
# REVIEW_MODEL=other-family (harness.env, default): the strongest family in MODEL_TIERS that is not the builder's.
# REVIEW_MODEL=same, or MODEL_TIERS lists one family: the builder's own family, and line 2 says so. Never fails on
# that: a same-family review is still a review, it is just not independent, and the human should know.
# Runs when a reviewer or test writer is launched (a few milliseconds).
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
. ./scripts/harness-env.sh
builder="${1:-}"
[ -n "$builder" ] || { echo "usage: $0 <builder model id or family>" >&2; exit 2; }
lc="$(printf '%s' "$builder" | tr '[:upper:]' '[:lower:]')"
own=""
for fam in $MODEL_TIERS; do case "$lc" in *"$fam"*) own="$fam"; break ;; esac; done
first="${MODEL_TIERS%% *}"
if [ -z "$own" ]; then
  echo "$first"
  echo "Built by: $builder (family not in MODEL_TIERS: $MODEL_TIERS) · Reviewed by: $first · Independence: unknown builder family"
  exit 0
fi
other=""
for fam in $MODEL_TIERS; do [ "$fam" = "$own" ] || { other="$fam"; break; }; done
if [ "$REVIEW_MODEL" = "same" ]; then
  echo "$own"; echo "Built by: $builder · Reviewed by: $own · Independence: same family (REVIEW_MODEL=same)"
elif [ -z "$other" ]; then
  echo "$own"; echo "Built by: $builder · Reviewed by: $own · Independence: same family (only one family in MODEL_TIERS)"
else
  echo "$other"; echo "Built by: $builder · Reviewed by: $other · Independence: different family"
fi
