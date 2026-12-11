// Example test/workload/actions/<module>.ts. The slice that adds a module's write endpoints writes one like it, and
// adds the module's invariants to load/verify.sql. Every action is a VALID request a real client could send; the
// async part accepts only the statuses SPEC.md allows for it and throws on anything else.
import type { Action } from '../runner.js';

export const actions: Action[] = [
  {
    name: 'create event',
    weight: 1,
    prepare(ctx) {
      const user = ctx.rng.pick(ctx.users); // every random choice happens here, before any await
      const capacity = ctx.rng.int(1, 20);
      return async () => {
        const res = await ctx.call(user, 'POST', '/events', { name: `w-${capacity}`, capacity });
        if (res.status !== 201) throw new Error(`create event → ${res.status}`);
        ctx.remember('event', res.body.id);
      };
    },
  },
  {
    name: 'hold seats',
    weight: 4,
    ready: (ctx) => ctx.known('event').length > 0,
    prepare(ctx) {
      const user = ctx.rng.pick(ctx.users);
      const eventId = ctx.rng.pick(ctx.known<string>('event'));
      const qty = ctx.rng.int(1, 4);
      return async () => {
        const res = await ctx.call(user, 'POST', `/events/${eventId}/holds`, { qty });
        if (res.status === 201) ctx.remember('hold', { id: res.body.id, user });
        else if (res.status !== 409 && res.status !== 422) throw new Error(`hold → ${res.status}`); // sold out is allowed
      };
    },
  },
];
