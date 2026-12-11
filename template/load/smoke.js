// k6 load-test template. /load-test adapts the TODO parts to the actual API.
// Run: make load — load/bench.sh starts an isolated stack and passes BASE_URL (http://app:<APP_PORT>), VUS, DURATION_S
// and FIXTURE (ids and tokens written by load/seed.mjs, if the project has one).
// Capacity ladder (make load LADDER=1, /load-test step 6): bench.sh reruns this file with PATTERN (mixed|contention)
// and RATE (iterations per second = the spec's peak × 1, 2, 4, 8). One iteration of `mixed` or `contention` must then
// be ONE request, so RATE is requests per second; pause() does nothing in ladder runs.
import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE = __ENV.BASE_URL || 'http://localhost:3000';
// Seeded data, if load/seed.mjs exists: const fixture = __ENV.FIXTURE ? JSON.parse(open(__ENV.FIXTURE)) : null;
const JSON_HEADERS = { 'Content-Type': 'application/json' };
const LADDER = Boolean(__ENV.PATTERN && __ENV.RATE);
const pause = (s) => (LADDER ? undefined : sleep(s));

// Same thresholds for the target run and every ladder level: a level "holds" only if all of them pass.
const thresholds = {
  http_req_failed: ['rate<0.01'],
  http_req_duration: ['p(95)<500'],
  checks: ['rate>0.99'],
};

function ladderOptions() {
  const rate = Number(__ENV.RATE);
  const duration = Number(__ENV.DURATION_S || 30);
  return {
    scenarios: {
      [__ENV.PATTERN]: {
        executor: 'constant-arrival-rate',
        rate,
        timeUnit: '1s',
        duration: `${duration}s`,
        preAllocatedVUs: Math.max(10, rate),
        maxVUs: Math.max(50, rate * 4),
        exec: __ENV.PATTERN,
      },
    },
    // Iterations k6 could not start because every VU was waiting on the app: the app is not keeping up.
    thresholds: { ...thresholds, dropped_iterations: [`count<=${Math.ceil(rate * duration * 0.01)}`] },
  };
}

export const options = LADDER ? ladderOptions() : {
  scenarios: {
    // Normal mixed traffic, ramping up.
    mixed: {
      executor: 'ramping-vus',
      stages: [
        { duration: '15s', target: 20 },
        { duration: '30s', target: 50 },
        { duration: '15s', target: 0 },
      ],
      exec: 'mixed',
    },
    // Race detector: many VUs writing to the SAME record at once.
    contention: {
      executor: 'constant-vus',
      vus: 30,
      duration: '20s',
      startTime: '60s',
      exec: 'contention',
    },
  },
  thresholds,
};

// Runs once: create a user + shared resource, hand tokens to VUs.
export function setup() {
  const email = `load_${Date.now()}@example.test`;
  const password = 'LoadTest123!';
  // TODO: adjust paths/fields to the spec.
  http.post(`${BASE}/auth/register`, JSON.stringify({ email, password }), { headers: JSON_HEADERS });
  const res = http.post(`${BASE}/auth/login`, JSON.stringify({ email, password }), { headers: JSON_HEADERS });
  const token = res.json('token') || res.json('accessToken');
  const auth = { headers: { ...JSON_HEADERS, Authorization: `Bearer ${token}` } };
  // TODO: create the shared resource used by `contention`, return its id.
  return { auth, sharedId: null };
}

export function mixed(data) {
  // TODO: ~70% reads, ~30% writes on the main resources, one request per iteration (pick it at random).
  const r = http.get(`${BASE}/health`, data.auth);
  check(r, { 'health 200': (x) => x.status === 200 });
  pause(0.2);
}

export function contention(data) {
  // TODO: every client writes the SAME row: hit a write endpoint on data.sharedId (one request per iteration);
  // afterwards verify integrity with load/verify.sql. An expected refusal (sold out: 409/422) is a pass, a 429 is not.
  const r = http.get(`${BASE}/health`, data.auth);
  check(r, { 'no 5xx, no 429': (x) => x.status < 500 && x.status !== 429 });
}

// Prints the key numbers and writes them as JSON for load/bench.sh (load/results/latest.json). No remote imports.
export function handleSummary(data) {
  const m = data.metrics;
  const dur = m.http_req_duration?.values ?? {};
  const failedThresholds = Object.entries(m)
    .filter(([, x]) => x.thresholds && Object.values(x.thresholds).some((t) => !t.ok))
    .map(([name]) => name);
  const result = {
    finished_at: new Date().toISOString(),
    pattern: __ENV.PATTERN || 'target',
    rate: LADDER ? Number(__ENV.RATE) : null,
    requests: m.http_reqs?.values?.count ?? 0,
    p95_ms: dur['p(95)'],
    p99_ms: dur['p(99)'],
    error_rate: m.http_req_failed?.values?.rate ?? 0,
    checks: { passes: m.checks?.values?.passes ?? 0, fails: m.checks?.values?.fails ?? 0 },
    failed_thresholds: failedThresholds,
    pass: failedThresholds.length === 0,
  };
  const f = (v) => (v === undefined ? '-' : v.toFixed(1));
  const text = [
    '',
    `${LADDER ? `${result.pattern} @ ${result.rate}/s · ` : ''}requests ${result.requests} · p95 ${f(result.p95_ms)} ms · p99 ${f(result.p99_ms)} ms · errors ${(result.error_rate * 100).toFixed(2)}%`,
    `checks: ${result.checks.passes} passed, ${result.checks.fails} failed`,
    `result: ${result.pass ? 'PASS' : `FAIL (${failedThresholds.join(', ')})`}`,
    '',
  ].join('\n');
  return { stdout: text, [__ENV.SUMMARY || 'summary.json']: JSON.stringify(result, null, 2) };
}
