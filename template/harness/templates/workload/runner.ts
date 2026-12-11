// Random-workload invariant runner. Copied to test/workload/runner.ts by /scaffold; harness file, do not edit.
// Runs a seeded random sequence of valid API actions (mixed users, some groups in parallel), then the invariant
// queries of load/verify.sql, and fails on any 5xx, any action's own assertion, or any violating row.
// Actions: test/workload/actions/<module>.ts, each exporting `actions: Action[]` (one file per module, written by the
// slice that adds the module's write endpoints). Replay: WORKLOAD_SEED=<seed> WORKLOAD_STEPS=<n> make workload.
import { readFileSync, readdirSync, existsSync } from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

export interface Rng {
  next(): number; // [0, 1)
  int(min: number, max: number): number; // inclusive
  pick<T>(items: readonly T[]): T;
  chance(p: number): boolean;
}

// mulberry32: small, fast, deterministic for a given 32-bit seed.
export function makeRng(seed: number): Rng {
  let a = seed >>> 0;
  const next = () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  return {
    next,
    int: (min, max) => min + Math.floor(next() * (max - min + 1)),
    pick: (items) => {
      if (items.length === 0) throw new Error('rng.pick on an empty list');
      return items[Math.floor(next() * items.length)];
    },
    chance: (p) => next() < p,
  };
}

export interface WorkloadUser {
  id: string;
  headers: Record<string, string>; // e.g. { authorization: 'Bearer …' }; {} when CAP_AUTH=none
}

export interface CallResult {
  status: number;
  body: any;
}

/** What an action can use. Pick everything random up front (in `prepare`), never after an await. */
export interface Ctx {
  rng: Rng;
  users: WorkloadUser[];
  /** Ids or objects an earlier action created, per kind ('event', 'hold', ...). */
  remember(kind: string, value: unknown): void;
  known<T = unknown>(kind: string): readonly T[];
  forget(kind: string, value: unknown): void;
  /** HTTP call through app.inject. Throws on any 5xx. */
  call(user: WorkloadUser | null, method: string, url: string, body?: unknown): Promise<CallResult>;
}

export interface Action {
  name: string;
  weight?: number; // default 1
  /** Can it run now (e.g. needs an existing event)? */
  ready?(ctx: Ctx): boolean;
  /**
   * Choose the user and inputs with ctx.rng synchronously and return the async part. Keeping every random choice
   * here makes a seed replay pick the same actions and inputs even when a parallel group interleaves differently.
   * The async part asserts the response is one the spec allows (e.g. 201, or 409/422 for a sold-out hold);
   * throw on anything else.
   */
  prepare(ctx: Ctx): () => Promise<void>;
}

export interface InjectLike {
  inject(opts: { method: string; url: string; headers?: Record<string, string>; payload?: unknown }): Promise<{
    statusCode: number;
    body: string;
  }>;
}

export interface QueryLike {
  query(sql: string): Promise<{ rows: Record<string, unknown>[] }>;
}

export interface RunOptions {
  app: InjectLike;
  db: QueryLike;
  users: WorkloadUser[];
  actions: Action[];
  seed: number;
  steps: number;
  parallelChance?: number; // chance that a tick runs a group in parallel (default 0.2)
  maxParallel?: number; // group size 2..maxParallel (default 8)
  verifyFile?: string; // default load/verify.sql
}

export function seedFromEnv(): number {
  const s = process.env.WORKLOAD_SEED;
  return s ? Number(s) >>> 0 : (Date.now() ^ (process.pid << 16)) >>> 0;
}

export async function loadActions(dir = path.resolve('test/workload/actions')): Promise<Action[]> {
  if (!existsSync(dir)) return [];
  const files = readdirSync(dir)
    .filter((f) => /\.(ts|js|mjs)$/.test(f) && !f.endsWith('.d.ts'))
    .sort();
  const all: Action[] = [];
  for (const f of files) {
    const mod = await import(pathToFileURL(path.join(dir, f)).href);
    if (!Array.isArray(mod.actions)) throw new Error(`${f} must export \`actions: Action[]\``);
    for (const a of mod.actions as Action[]) all.push({ ...a, name: `${f.replace(/\.\w+$/, '')}.${a.name}` });
  }
  return all;
}

/** load/verify.sql: `\echo == <check name>` before each query; each query returns only violating rows. */
export function readChecks(file = 'load/verify.sql'): { name: string; sql: string }[] {
  if (!existsSync(file)) return [];
  const checks: { name: string; sql: string }[] = [];
  let cur: { name: string; sql: string } | null = null;
  for (const line of readFileSync(file, 'utf8').split('\n')) {
    const m = line.match(/^\\echo\s+==\s*(.*)$/);
    if (m) {
      cur = { name: m[1].trim(), sql: '' };
      checks.push(cur);
    } else if (/^\s*\\/.test(line)) {
      continue; // other psql meta-commands
    } else if (cur) {
      cur.sql += line + '\n';
    } else if (line.trim() && !line.trim().startsWith('--')) {
      throw new Error(`${file}: SQL before the first "\\echo == <check name>" line`);
    }
  }
  return checks.filter((c) => c.sql.trim());
}

export async function runWorkload(o: RunOptions): Promise<{ executed: number; trace: string[] }> {
  const rng = makeRng(o.seed);
  const store = new Map<string, unknown[]>();
  const trace: string[] = [];
  const replay = `WORKLOAD_SEED=${o.seed} WORKLOAD_STEPS=${o.steps} make workload`;
  const fail = (msg: string): never => {
    throw new Error(`${msg}\n  seed ${o.seed}, ${o.steps} steps. Replay: ${replay}\n  last actions:\n    ${trace.slice(-25).join('\n    ')}`);
  };
  if (o.actions.length === 0) fail('no workload actions: each slice with a write endpoint adds test/workload/actions/<module>.ts');
  const ctx: Ctx = {
    rng,
    users: o.users,
    remember: (k, v) => void (store.get(k) ?? store.set(k, []).get(k)!).push(v),
    known: <T,>(k: string) => (store.get(k) ?? []) as readonly T[],
    forget: (k, v) => {
      const list = store.get(k);
      const i = list ? list.indexOf(v) : -1;
      if (list && i >= 0) list.splice(i, 1);
    },
    call: async (user, method, url, body) => {
      const res = await o.app.inject({ method, url, headers: user?.headers ?? {}, payload: body as any });
      let parsed: unknown = res.body;
      try { parsed = res.body ? JSON.parse(res.body) : null; } catch { /* not JSON */ }
      if (res.statusCode >= 500) throw new Error(`${method} ${url} → ${res.statusCode} ${res.body.slice(0, 300)}`);
      return { status: res.statusCode, body: parsed };
    },
  };
  const pickAction = (): Action | null => {
    const ready = o.actions.filter((a) => !a.ready || a.ready(ctx));
    if (!ready.length) return null;
    const total = ready.reduce((s, a) => s + (a.weight ?? 1), 0);
    let r = rng.next() * total;
    for (const a of ready) if ((r -= a.weight ?? 1) < 0) return a;
    return ready[ready.length - 1];
  };
  const pc = o.parallelChance ?? 0.2;
  const maxP = Math.max(2, o.maxParallel ?? 8);
  let done = 0;
  while (done < o.steps) {
    const size = rng.chance(pc) ? Math.min(rng.int(2, maxP), o.steps - done) : 1;
    // Each action's remember/forget is buffered and applied in group order after the group, so the store (and every
    // later pick) is the same on replay however the parallel calls interleave.
    const group: { name: string; run: () => Promise<void>; ops: [0 | 1, string, unknown][] }[] = [];
    for (let i = 0; i < size; i++) {
      const a = pickAction();
      if (!a) fail('no action is ready: add an action without `ready` (e.g. one that creates the first resource)');
      const ops: [0 | 1, string, unknown][] = [];
      const actx: Ctx = { ...ctx, remember: (k, v) => void ops.push([0, k, v]), forget: (k, v) => void ops.push([1, k, v]) };
      group.push({ name: a!.name, run: a!.prepare(actx), ops });
    }
    const label = `#${done + 1}${size > 1 ? `..${done + size} (parallel)` : ''} ${group.map((g) => g.name).join(', ')}`;
    trace.push(label);
    const results = await Promise.allSettled(group.map((g) => g.run()));
    const bad = results.findIndex((r) => r.status === 'rejected');
    if (bad >= 0) fail(`action ${group[bad].name} failed at ${label}: ${(results[bad] as PromiseRejectedResult).reason?.message ?? results[bad]}`);
    for (const g of group) for (const [op, k, v] of g.ops) (op === 0 ? ctx.remember : ctx.forget)(k, v);
    done += size;
  }
  const checks = readChecks(o.verifyFile);
  if (checks.length === 0) fail('load/verify.sql has no checks: each slice with a write endpoint adds its invariants');
  const broken: string[] = [];
  for (const c of checks) {
    const { rows } = await o.db.query(c.sql);
    if (rows.length) broken.push(`${c.name}: ${rows.length} row(s), e.g. ${JSON.stringify(rows.slice(0, 3))}`);
  }
  if (broken.length) fail(`invariants broken after ${done} actions:\n  ${broken.join('\n  ')}`);
  return { executed: done, trace };
}

/** test/workload/seeds.json: seeds that once failed, replayed on every run (a failing seed is never removed). */
export function regressionSeeds(file = 'test/workload/seeds.json'): { seed: number; steps: number; note: string }[] {
  if (!existsSync(file)) return [];
  return JSON.parse(readFileSync(file, 'utf8'));
}
