// @covers workload
// Random-workload invariant test. Copied to test/workload/workload.test.ts by /scaffold; harness file, do not edit.
// Not part of `npm test` (vitest.config.ts excludes test/workload/** unless WORKLOAD=1). It runs:
//   - short (WORKLOAD_SHORT_STEPS, default 150) in every full-scope `make check` (milestones, full verify, CI);
//   - full (WORKLOAD_STEPS, default 1000) in `make workload`, at /release and when the human asks.
// A failure prints its seed. Replay it: WORKLOAD_SEED=<seed> WORKLOAD_STEPS=<n> make workload. Once fixed, add the
// seed to test/workload/seeds.json ({ "seed": n, "steps": n, "note": "what broke" }); those replay on every run.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { loadActions, regressionSeeds, runWorkload, seedFromEnv } from './runner.js';
import { closeWorkload, startWorkload, type WorkloadEnv } from './setup.js';

const steps = Number(process.env.WORKLOAD_STEPS ?? 1000);
const users = Number(process.env.WORKLOAD_USERS ?? 6);
let env: WorkloadEnv;

beforeAll(async () => {
  env = await startWorkload(users);
});
afterAll(async () => {
  await closeWorkload(env);
});

describe('random workload keeps every invariant in load/verify.sql', () => {
  for (const r of regressionSeeds()) {
    it(`regression seed ${r.seed} (${r.note})`, { timeout: 60_000 + r.steps * 500 }, async () => {
      await env.reset();
      const res = await runWorkload({ ...env.run, actions: await loadActions(), seed: r.seed, steps: r.steps });
      expect(res.executed).toBe(r.steps);
    });
  }

  it(`${steps} random actions`, { timeout: 60_000 + steps * 500 }, async () => {
    const seed = seedFromEnv();
    console.log(`workload seed ${seed} · ${steps} steps · replay: WORKLOAD_SEED=${seed} WORKLOAD_STEPS=${steps} make workload`);
    await env.reset();
    const res = await runWorkload({ ...env.run, actions: await loadActions(), seed, steps });
    expect(res.executed).toBe(steps);
  });
});
