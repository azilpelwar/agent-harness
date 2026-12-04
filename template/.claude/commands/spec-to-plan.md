---
description: "Turn SPEC.md into API contract, data model and slice plan (no code)"
---

# /spec-to-plan

Turn SPEC.md into a contract and a build plan. **Write no application code in this step.**

1. Read SPEC.md completely. Read AGENTS.md and `harness/rules/api-contract.md`.
2. Write `docs/API.md`: every endpoint with method, path, auth, request fields (type, required, constraints),
   success response (status + example JSON), error responses. Use the spec's exact names.
3. Write the data model at the top of `docs/ARCHITECTURE.md` as a Mermaid `erDiagram`
   (tables, columns, types, FKs, unique/check constraints).
4. Write `docs/DECISIONS.md` entries for every ambiguity, with the choice you made.
5. Write `docs/PLAN.md`:
   - Slices in build order (auth first, then resources by dependency). Each slice = endpoints + tables + tests.
   - For each slice, the test list (happy path, validation, auth, ownership, not-found, concurrency where relevant).
   - Risks: anything likely to be attacked or to break under load.
6. Reply with: number of endpoints, slice list, open questions (max 5), and the riskiest part.
7. Do not commit. End with the "Ready to commit" block, suggested message `docs: API contract, data model and build plan`.
