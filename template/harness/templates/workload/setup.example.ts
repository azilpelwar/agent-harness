// Example test/workload/setup.ts. /scaffold writes the real one from this, using the project's own helpers
// (buildApp, the pool, the db reset and createUser helpers in test/helpers/). Project file: adapt freely.
import type { FastifyInstance } from 'fastify';
import { buildApp } from '../../src/app.js';
import { pool } from '../../src/db/pool.js';
import { resetDb } from '../helpers/db.js';
import { createUser, authHeader } from '../helpers/auth.js';
import type { InjectLike, QueryLike, WorkloadUser } from './runner.js';

export interface WorkloadEnv {
  app: FastifyInstance;
  reset(): Promise<void>; // empty tables and recreate the users before each run
  run: { app: InjectLike; db: QueryLike; users: WorkloadUser[] };
}

export async function startWorkload(n: number): Promise<WorkloadEnv> {
  const app = await buildApp();
  await app.ready();
  const users: WorkloadUser[] = [];
  const env: WorkloadEnv = {
    app,
    reset: async () => {
      await resetDb();
      users.length = 0;
      for (let i = 0; i < n; i++) {
        const { user, token } = await createUser(app); // CAP_AUTH=none: { id: `anon-${i}`, headers: {} }
        users.push({ id: user.id, headers: authHeader(token) });
      }
    },
    run: { app, db: pool, users },
  };
  return env;
}

export async function closeWorkload(env: WorkloadEnv | undefined): Promise<void> {
  await env?.app.close();
}
