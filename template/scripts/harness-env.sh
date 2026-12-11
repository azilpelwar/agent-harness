#!/usr/bin/env bash
# Source me: `. "$(dirname "$0")/harness-env.sh"`. Exports every KEY=value from harness.env that is not already set
# in the environment (so `APP_PORT=4000 make redteam` still wins). Values may be wrapped in single quotes.
_harness_env="${HARNESS_ENV_FILE:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)/harness.env}"
if [ -f "$_harness_env" ]; then
  while IFS= read -r _line || [ -n "$_line" ]; do
    case "$_line" in ''|\#*) continue ;; esac
    _k="${_line%%=*}"; _v="${_line#*=}"
    _v="${_v#\'}"; _v="${_v%\'}"
    [ -z "${!_k+x}" ] && export "$_k=$_v"
  done < "$_harness_env"
fi
: "${APP_PORT:=3000}" "${HEALTH_PATH:=/health}" "${HEALTH_BODY:={\"status\":\"ok\"\}}" "${BOOT_TIMEOUT:=180}"
: "${WEB_PORT:=8080}" "${DB_DEV_PORT:=55432}" "${BENCH_PORT:=18080}" "${LOAD_PEAK_RPS:=}"
: "${CAP_UI:=no}" "${CAP_API:=yes}" "${CAP_DB:=postgres}" "${CAP_AUTH:=password}" "${CAP_LLM:=no}"
: "${UI_THEMES:=both}" "${CAP_MEDIA:=none}" "${CAP_ML:=none}" "${CAP_JOBS:=no}" "${CAP_REALTIME:=none}"
: "${CAP_SIGNUP:=open}" "${CAP_METERING:=none}" "${UI_DESIGN:=default}"
: "${CAP_DEPLOY:=no}" "${LIVENESS_PATH:=/livez}" "${REVIEW_MODEL:=other-family}" "${WORKLOAD_STEPS:=1000}"
: "${WORKLOAD_SHORT_STEPS:=150}" "${MUTATION_CONCURRENCY:=4}" "${OPS_MIGRATIONS_FROM:=1}"
# Older installs wrote CAP_REALTIME=yes|no.
case "$CAP_REALTIME" in yes) CAP_REALTIME=push ;; no) CAP_REALTIME=none ;; esac
: "${VERIFY_API_PORT:=3200}" "${VERIFY_WEB_PORT:=5175}"
: "${CHECK_SCOPE:=affected}" "${FULL_EVERY:=0}" "${FULL_VERIFY:=milestone}" "${SCREENSHOTS:=0}" "${MODEL_TIERS:=fable opus sonnet}"
: "${E2E_API_PORT:=3100}" "${E2E_WEB_PORT:=5174}" "${E2E_WORKERS:=1}" "${CHECK_PARALLEL:=1}"
: "${SPEC_FILES:=SPEC.md}" "${SPEC_ID_PATTERN:=(US|FR|NFR|AC|REQ)-[0-9]+}" "${MAX_PARALLEL:=5}"
export CAP_DEPLOY OPS_MIGRATIONS_FROM LIVENESS_PATH REVIEW_MODEL WORKLOAD_STEPS WORKLOAD_SHORT_STEPS MUTATION_CONCURRENCY UI_THEMES UI_DESIGN CAP_SIGNUP CAP_METERING CAP_UI CAP_API CAP_DB CAP_AUTH CAP_LLM CAP_MEDIA CAP_ML CAP_JOBS CAP_REALTIME VERIFY_API_PORT VERIFY_WEB_PORT CHECK_SCOPE FULL_EVERY FULL_VERIFY SCREENSHOTS MODEL_TIERS E2E_API_PORT E2E_WEB_PORT E2E_WORKERS CHECK_PARALLEL APP_PORT HEALTH_PATH HEALTH_BODY BOOT_TIMEOUT WEB_PORT DB_DEV_PORT BENCH_PORT LOAD_PEAK_RPS SPEC_FILES SPEC_ID_PATTERN MAX_PARALLEL
unset _harness_env _line _k _v
