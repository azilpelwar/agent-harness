#!/usr/bin/env bash
# Reproducible load benchmark (`make load`). Every run:
#   1. starts an isolated stack: its own Compose project (<repo>-bench) and volume, app on 127.0.0.1:BENCH_PORT,
#      wiping that project's previous volume first, so the dev stack and its data are never touched;
#   2. seeds data through the API with load/seed.mjs, if it exists (writes load/.bench/fixture.json for k6);
#   3. runs load/smoke.js with a pinned k6 image on the stack's network (BASE_URL=http://app:APP_PORT);
#   4. runs the invariant queries in load/verify.sql, if it exists, inside the db container;
#   5. writes load/results/latest.json and load/results/latest-verify.txt, then removes the stack (KEEP=1 keeps it).
# Exit status is non-zero if a k6 threshold or check fails, or any invariant query returns a row.
#
# Capacity ladder (LADDER=1, e.g. `make load LADDER=1`; at /release and on request, not per slice): after the target
# run passes, reruns smoke.js at LOAD_PEAK_RPS (harness.env, the spec's expected peak) × 1, 2, 4, 8 on two patterns,
# `mixed` (realistic mix) and `contention` (every client writing the same row), stopping a pattern at its first
# failing level. Writes load/results/ladder.json and ladder.txt ("held to Nx" and what failed first, per pattern) and
# fails if either pattern holds less than 2x the peak. LOAD_PEAK_RPS empty → the ladder refuses to run: the peak
# comes from the spec or the human, never a guess. LADDER_DURATION_S (default 30) per level.
# load/verify.sql convention: one `\echo == <check name>` line before each query; each query returns ONLY violating rows.
set -euo pipefail

cd "$(dirname "$0")/.."
. scripts/harness-env.sh
PROJECT="$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n' '-')-bench"
K6_IMAGE="${K6_IMAGE:-grafana/k6:2.4.0}"
COMPOSE=(docker compose -p "$PROJECT" -f docker-compose.yml -f load/docker-compose.bench.yml)
WORK=load/.bench
RESULTS=load/results

cleanup() {
  if [[ "${KEEP:-0}" != 1 ]]; then "${COMPOSE[@]}" down -v --remove-orphans >/dev/null 2>&1 || true; fi
}
trap cleanup EXIT

rm -rf "$WORK" && mkdir -p "$WORK" "$RESULTS"
echo "== 1/4 fresh isolated stack ($PROJECT, http://127.0.0.1:$BENCH_PORT)"
"${COMPOSE[@]}" down -v --remove-orphans >/dev/null 2>&1 || true
"${COMPOSE[@]}" up -d --build --wait

echo "== 2/4 seed"
if [[ -f load/seed.mjs ]]; then
  SEED_URL="http://127.0.0.1:$BENCH_PORT" node load/seed.mjs "$WORK/fixture.json"
else
  echo "   no load/seed.mjs: smoke.js setup() creates its own data"
fi

echo "== 3/4 k6 ($K6_IMAGE)"
k6_status=0
docker run --rm --network "${PROJECT}_default" -v "$PWD/load:/bench" \
  -e BASE_URL="http://app:$APP_PORT" -e FIXTURE=/bench/.bench/fixture.json -e SUMMARY=/bench/.bench/summary.json \
  -e VUS="${VUS:-50}" -e DURATION_S="${DURATION_S:-30}" \
  "$K6_IMAGE" run --quiet /bench/smoke.js || k6_status=$?

ladder_status=0
if [[ "${LADDER:-0}" == 1 ]]; then
  echo "== 3b capacity ladder"
  if [[ -z "${LOAD_PEAK_RPS:-}" ]]; then
    echo "   LOAD_PEAK_RPS is empty in harness.env: ask the human for the expected peak (SPEC.md §13). Not guessing one."
    ladder_status=1
  elif ! [[ "$LOAD_PEAK_RPS" =~ ^[1-9][0-9]*$ ]]; then
    echo "   LOAD_PEAK_RPS must be a whole number of requests per second (got '$LOAD_PEAK_RPS')"; ladder_status=1
  elif [[ "$k6_status" != 0 ]]; then
    echo "   the target run failed: fix it before the ladder"; ladder_status=1
  else
    echo "{" > "$WORK/ladder.json"; : > "$WORK/ladder.txt"; first=1
    for pattern in mixed contention; do
      held=0; failed_at=""; failed_what=""
      for mult in 1 2 4 8; do
        rate=$(( LOAD_PEAK_RPS * mult ))
        echo "   $pattern × $mult ($rate req/s, ${LADDER_DURATION_S:-30}s)"
        docker run --rm --network "${PROJECT}_default" -v "$PWD/load:/bench" \
          -e BASE_URL="http://app:$APP_PORT" -e FIXTURE=/bench/.bench/fixture.json \
          -e SUMMARY="/bench/.bench/ladder-$pattern-$mult.json" -e PATTERN="$pattern" -e RATE="$rate" \
          -e DURATION_S="${LADDER_DURATION_S:-30}" "$K6_IMAGE" run --quiet /bench/smoke.js > "$WORK/ladder-$pattern-$mult.log" 2>&1 || true
        summary="$WORK/ladder-$pattern-$mult.json"
        if [[ -f "$summary" ]] && grep -q '"pass": true' "$summary"; then held=$mult; continue; fi
        failed_at=$mult
        failed_what=$(tr -d '\n' < "$summary" 2>/dev/null | sed -n 's/.*"failed_thresholds": *\[\([^]]*\)\].*/\1/p' | tr -d ' "')
        failed_what=${failed_what:-k6 did not finish, see $WORK/ladder-$pattern-$mult.log}
        break
      done
      line="$pattern: held to ${held}x of $LOAD_PEAK_RPS req/s ($(( LOAD_PEAK_RPS * held )) req/s)"
      if [[ -n "$failed_at" ]]; then line="$line; failed first at ${failed_at}x: $failed_what"; else line="$line; no level failed"; fi
      echo "   $line" | tee -a "$WORK/ladder.txt"
      [[ $first == 1 ]] || echo "," >> "$WORK/ladder.json"; first=0
      printf '  "%s": { "peak_rps": %s, "held_x": %s, "failed_at_x": %s, "failed": "%s" }' \
        "$pattern" "$LOAD_PEAK_RPS" "$held" "${failed_at:-null}" "$failed_what" >> "$WORK/ladder.json"
      if (( held < 2 )); then
        echo "   ❌ $pattern holds under 2x the peak: fix the first bottleneck ($failed_what) and rerun" | tee -a "$WORK/ladder.txt"
        ladder_status=1
      fi
    done
    printf '\n}\n' >> "$WORK/ladder.json"
    cp "$WORK/ladder.json" "$RESULTS/ladder.json"; cp "$WORK/ladder.txt" "$RESULTS/ladder.txt"
  fi
fi

echo "== 4/4 invariants (load/verify.sql)"
violations=0
if [[ -f load/verify.sql ]]; then
  "${COMPOSE[@]}" exec -T db psql -U app -d app -v ON_ERROR_STOP=1 -At -F ' | ' < load/verify.sql > "$WORK/verify.txt"
  cat "$WORK/verify.txt"
  violations=$(awk '!/^==/ && NF { n++ } END { print n + 0 }' "$WORK/verify.txt")
  {
    echo "# load/verify.sql after the benchmark run of $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "# violating rows: $violations"
    cat "$WORK/verify.txt"
  } > "$RESULTS/latest-verify.txt"
else
  echo "   no load/verify.sql yet: /load-test writes it"
fi
[[ -f "$WORK/summary.json" ]] && cp "$WORK/summary.json" "$RESULTS/latest.json"

echo
echo "k6 exit: $k6_status · invariant violations: $violations$([[ "${LADDER:-0}" == 1 ]] && echo " · ladder: $([[ $ladder_status == 0 ]] && echo pass || echo fail)") · results: $RESULTS/"
[[ "$k6_status" == 0 && "$violations" == 0 && "$ladder_status" == 0 ]]
