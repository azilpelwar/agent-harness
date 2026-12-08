#!/usr/bin/env bash
# Background full verify: the whole suite on an exact snapshot of the code, while other work goes on.
# A step's gate runs only the tests its change can reach (CHECK_SCOPE=affected). At milestones (and after each
# wave or slice if FULL_VERIFY asks for it) the full suite runs on a frozen copy of exactly that code, and nothing
# new is committed on top until it is green.
#
#   verify-full.sh start [slice|wave|milestone]
#                           (default milestone) Starts only if FULL_VERIFY in harness.env covers that point:
#                           FULL_VERIFY=milestone runs it for `milestone` only, `wave` for wave and milestone,
#                           `slice` for all three. Otherwise it says so and exits 0: the change was gated by its
#                           affected tests, and the full suite runs at the next milestone or in CI.
#                           Then: snapshot the working tree (tracked + untracked, as a commit object; no branch or index
#                           is touched), then run `CHECK_SCOPE=full make check` on it in the background, in its own
#                           git worktree (.harness/verify/wt), test databases (app_verify, app_verify_e2e) and e2e
#                           ports (VERIFY_API_PORT, VERIFY_WEB_PORT), so it never collides with the next slice's work.
#                           If the code already has a full pass (same fingerprint), it is marked passed at once.
#                           Waits for a running verify first, and refuses while the last one failed.
#   verify-full.sh status   last verify: `running | pass | fail <id>` plus what it verified
#   verify-full.sh wait     block until the last verify finishes. Exit 0 pass (or none), 1 fail (prints the log tail)
#
# Only the coordinator runs this (subagents never run tests). Results: .harness/verify/<id>/{state,log,subject}
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
. ./scripts/harness-env.sh
root="$(pwd)"; vdir=.harness/verify; mkdir -p "$vdir"
last() { cat "$vdir/last" 2>/dev/null; }
state_of() { cat "$vdir/$1/state" 2>/dev/null || echo none; }

do_wait() {
  local id; id="$(last)"; [ -n "$id" ] || return 0
  local st; st="$(state_of "$id")"
  if [ "$st" = "running" ]; then
    echo "▶ waiting for the background full verify of $(cat "$vdir/$id/subject") ..."
    while [ "$(state_of "$id")" = "running" ]; do
      # a verify whose runner died (machine sleep, killed session) counts as failed, never as passed
      pid="$(cat "$vdir/$id/pid" 2>/dev/null)"; if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
        [ "$(state_of "$id")" = "running" ] && echo fail > "$vdir/$id/state" && echo "runner exited unexpectedly" >> "$vdir/$id/log"
        break
      fi
      sleep 5
    done
    st="$(state_of "$id")"
  fi
  case "$st" in
    pass) echo "✅ full verify passed: $(cat "$vdir/$id/subject")"; return 0 ;;
    fail) echo "❌ full verify FAILED: $(cat "$vdir/$id/subject") (log: $vdir/$id/log)"; tail -n 40 "$vdir/$id/log" | sed 's/^/    /'
          echo "Fix this first, on top of the current tree, then run CHECK_SCOPE=full make check (it clears the failure)."; return 1 ;;
    *) return 0 ;;
  esac
}

case "${1:-}" in
  status)
    id="$(last)"; [ -n "$id" ] || { echo "none"; exit 0; }
    echo "$(state_of "$id") $id · $(cat "$vdir/$id/subject" 2>/dev/null)" ;;
  wait) do_wait; exit $? ;;
  clear-failure)   # called by check.sh after a full pass on the current tree: that pass supersedes a failed verify
    id="$(last)"; [ -n "$id" ] && [ "$(state_of "$id")" = "fail" ] && echo superseded > "$vdir/$id/state"; exit 0 ;;
  start)
    point="${2:-milestone}"
    rank() { case "$1" in slice) echo 1 ;; wave) echo 2 ;; milestone) echo 3 ;; *) echo 0 ;; esac; }
    [ "$(rank "$point")" -gt 0 ] || { echo "verify-full: start takes slice, wave or milestone (got: $point)"; exit 1; }
    if [ "$(rank "$point")" -lt "$(rank "${FULL_VERIFY:-milestone}")" ]; then
      echo "▶ no background full verify after a $point (FULL_VERIFY=${FULL_VERIFY:-milestone}): the full suite runs at the next milestone and in CI"
      exit 0
    fi
    do_wait || exit 1
    fp="$(./scripts/fingerprint.sh)" || { echo "verify-full: cannot fingerprint the tree"; exit 1; }
    id="$(date +%Y%m%d-%H%M%S)"; mkdir -p "$vdir/$id"; echo "$id" > "$vdir/last"
    subject="$(git log -1 --format='%h %s' 2>/dev/null || echo 'no commit')"
    [ -n "$(git status --porcelain)" ] && subject="$subject + uncommitted changes"
    echo "$subject" > "$vdir/$id/subject"
    if [ -f .harness/check-pass ] && [ "$(head -1 .harness/check-pass)" = "$fp" ]; then
      echo pass > "$vdir/$id/state"; echo "✅ already fully verified (same code as the last full pass)"; exit 0
    fi
    # Snapshot: tracked + untracked files as a commit object (temporary index; HEAD, branch and index untouched).
    tmp="$(mktemp)"; [ -f "$(git rev-parse --git-dir)/index" ] && cp "$(git rev-parse --git-dir)/index" "$tmp" || rm -f "$tmp"
    GIT_INDEX_FILE="$tmp" git add -A . && tree="$(GIT_INDEX_FILE="$tmp" git write-tree)"; rm -f "$tmp"
    parent="$(git rev-parse -q --verify HEAD || true)"
    snap="$(git -c user.name=harness -c user.email=harness@localhost commit-tree "$tree" ${parent:+-p "$parent"} -m "verify snapshot $id")"
    echo "$snap" > "$vdir/$id/commit"
    wt="$root/$vdir/wt"
    git worktree remove --force "$wt" >/dev/null 2>&1; rm -rf "$wt"; git worktree prune
    git worktree add -q --detach "$wt" "$snap" || { echo fail > "$vdir/$id/state"; echo "worktree failed"; exit 1; }
    # Same lockfiles → reuse installed deps (they are part of the fingerprint); different → install in the worktree.
    for d in . web; do
      [ -f "$d/package.json" ] || continue
      if [ -d "$d/node_modules" ] && cmp -s "$d/package-lock.json" "$wt/$d/package-lock.json" 2>/dev/null; then
        ln -s "$root/$d/node_modules" "$wt/$d/node_modules"
      else
        echo "installing deps in the verify worktree ($d)" >> "$vdir/$id/log"; (cd "$wt/$d" && npm ci --silent) >> "$vdir/$id/log" 2>&1
      fi
    done
    [ -f .env ] && cp .env "$wt/.env"
    echo running > "$vdir/$id/state"
    db="postgres://app:app@localhost:$DB_DEV_PORT"
    (
      cd "$wt" || exit 1
      # own databases, so the next slice's tests never share rows with this run
      if [ "$CAP_DB" != "none" ] && [ -f docker-compose.yml ]; then
        for name in app_verify app_verify_e2e; do
          docker compose -f "$root/docker-compose.yml" $( [ -f "$root/docker-compose.dev.yml" ] && echo -f "$root/docker-compose.dev.yml") \
            exec -T db psql -U app -d app -qc "CREATE DATABASE $name" >/dev/null 2>&1 || true
        done
      fi
      s=$(date +%s)
      TEST_DATABASE_URL="$db/app_verify" DATABASE_URL="$db/app_verify" E2E_DATABASE_URL="$db/app_verify_e2e" \
      E2E_API_PORT="$VERIFY_API_PORT" E2E_WEB_PORT="$VERIFY_WEB_PORT" FORCE=1 CHECK_SCOPE=full \
        ./scripts/check.sh >> "$root/$vdir/$id/log" 2>&1
      rc=$?
      printf '%s · verify (full, background) · %s · %s\n' "$(date -u +%FT%TZ)" "$(( $(date +%s) - s ))" "$([ $rc -eq 0 ] && echo pass || echo fail)" >> "$root/.harness/timings.log"
      if [ $rc -eq 0 ]; then
        echo pass > "$root/$vdir/$id/state"
        # the main tree gets the full pass too, if it still holds exactly this code
        [ "$(cd "$root" && ./scripts/fingerprint.sh)" = "$fp" ] && printf '%s\n%s\n' "$fp" "$(date -u +%FT%TZ)" > "$root/.harness/check-pass" \
          && echo "$parent" > "$root/.harness/full-pass-commit"
      else
        echo fail > "$root/$vdir/$id/state"
      fi
    ) </dev/null >/dev/null 2>&1 &
    echo $! > "$vdir/$id/pid"; disown 2>/dev/null || true
    echo "▶ full verify started in the background: $subject (id $id; ./scripts/verify-full.sh status | wait)" ;;
  *) sed -n '2,25p' "$0"; exit 1 ;;
esac
