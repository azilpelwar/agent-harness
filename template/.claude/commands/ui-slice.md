---
description: "Build one screen from docs/SCREENS.md, tests first, then stop for the human to commit (UI projects only)"
argument-hint: "<screen-name>"
---

# /ui-slice

Arguments: $ARGUMENTS

Build ONE screen from docs/SCREENS.md, following `harness/rules/ui.md`.
If `docs/SCREENS.md` does not exist, this project has no UI: say so and stop.

1. Re-read the screen in docs/SCREENS.md: route, API calls, states, user actions. Check that every API call it
   needs is already built and tested (its `/slice` is done in docs/PLAN.md). If not, stop and say which slice is missing.
2. Add the request/response types to `web/src/api/types.ts` exactly as in docs/API.md, and a TanStack Query hook
   per call in `web/src/hooks/`.
3. Write the tests first:
   - Component test `web/src/pages/<Screen>.test.tsx`: loading, empty, error (API error message shown, 401 → login)
     and success states, with `client.ts` mocked.
   - E2E spec `web/e2e/<screen>.spec.ts`: the main user flow against the real API, one failure path, an axe scan
     with no serious/critical violations, and a screenshot of the main state to `.harness/screenshots/<screen>.png`.
   Run them: they should fail.
4. Build `web/src/pages/<Screen>.tsx` and any shared components. Add the route to `web/src/router.tsx`.
5. Run `make check` (it runs the web lint, typecheck, component tests and e2e when `web/` exists) until green.
   Do not weaken tests to pass.
6. Run the `reviewer` subagent on this diff. Fix what it finds and add a test for each fix.
7. Mark the screen done in docs/SCREENS.md (and docs/PLAN.md).
8. Do not commit. Start the reply with the review flag: 🟡 SPOT-CHECK (the screenshot, one error state, the axe result), or 🔴 if the screen handles payment, auth or anything irreversible. Then reply: screen done, test counts (component + e2e), axe result, anything deferred, then the
   "Ready to commit" block with suggested message `feat(web): <screen> screen`. Its UI section gives the URL
   (`http://localhost:8080/<route>` after `docker compose up`), the clicks to try, what should appear, and the
   screenshot path.
