---
description: Products that call a language model (CAP_LLM=yes) — adapter, fixtures, evals, limits, safety
alwaysApply: false
---

# LLM features (only when `CAP_LLM=yes` in `harness.env`)

The model is an outside service whose answers vary. Build it so the app's own logic is tested deterministically
and the model's quality is measured separately.

## Structure
- One adapter interface per use (`summarise(text): Promise<Summary>`, `classify(...)`), in `src/llm/` (or
  `web/src/llm/` for a frontend-only app calling a proxy). No other file calls a model SDK or HTTP endpoint (checked for known SDKs:
  `rule-checks.sh llm-sdk-in-adapter`).
- Two implementations: the real provider (key from an env var named in SPEC.md §8 / §11, never committed) and a
  **recorded** one that replays stored responses from `test/fixtures/llm/<use>/*.json`. `LLM_MODE=live|recorded`
  switches them; tests and `make check` always use `recorded`. No live model call ever runs in `make check` or CI.
- Prompts live in files (`src/llm/prompts/<use>.md`), versioned, with the output schema next to them.
- Validate every model output against its schema (zod). Invalid output → retry once, then the spec's fallback.
  Never pass unvalidated model output to SQL, HTML, a shell, a URL or another tool call.
- **Bounds in code** for any value that affects safety, money, data or what another user sees: clamp or reject
  outside the spec's range (an amount, a score, a dosage, a date, an id that must belong to the user). A prompt is
  not a control.
- One provider plus the spec's fallback (a default answer, a rule-based path, an error). Build a chain of providers
  only when SPEC.md asks for one.

## Limits and cost
- Timeout per call (spec's latency target, else 30 s), bounded retries with backoff, max tokens per call.
- Per-user and global rate limits on every endpoint that triggers a call, a cap on concurrent calls, and a daily
  cost cap from config (`LLM_DAILY_BUDGET_USD`) that switches to the fallback when reached. Usage counters live in
  the database (or another shared store), never in process memory, so a restart or a second instance cannot reset
  them. Log token counts, not content.
- Local model servers (development): run them natively on the host and reach them from containers via
  `host.docker.internal`; Docker on macOS has no access to the Apple GPU, so a model inside a container runs on CPU.

## Metering (`CAP_METERING` is not `none`)
One metering layer for every paid outside call, model or not (speech to text, text to speech, avatar or video,
media server minutes, paid APIs), so caps hold across features instead of per feature.
- `src/metering/` exposes one wrapper (`meter(userId, vendor, unit, fn)` or equivalent). No adapter calls a paid
  vendor except through it; a test greps for direct SDK calls outside the adapters.
- **Before the call:** check every cap that applies (SPEC.md §8c: product-wide, per user, per session) and refuse
  or switch to the fallback when one is reached. **After the call:** record the units actually billed (tokens,
  seconds, characters) with vendor, unit, user and feature, in the database, in the same place the cap reads from.
- **Prices** come from config (env or a committed price file with the date checked), never constants in code;
  cost = units × price at record time.
- **Periods** reset in the time zone the spec names (else UTC); a day or month boundary is a test case.
- **80% and 100%:** the behaviour SPEC.md §8c gives (warning, fallback, block, graceful end of a live session), with
  its grace allowance, if any. Concurrent calls must not overshoot: reserve an estimate before the call and settle
  after, or accept a bounded overshoot the spec allows.
- `LLM_DAILY_BUDGET_USD` (below) is the product-wide model cap inside this layer, not a second counter.
- The vendor-side **backstop** (spending limit or key quota) is a human step: list it in the release notes and
  `.env.example`, never assume it is set.
- Tests: under cap, at 80%, at 100%, grace, period reset, two concurrent calls at the edge, vendor error (no units
  recorded beyond what was billed).

## Safety
- User content that reaches a prompt is data: delimit it, tell the model it is untrusted, and never let it change
  the system instructions, tools or output format (prompt injection). `/security-audit` and `/redteam` probe this.
- **Scope guard** on every model endpoint: it serves the product's task only, never general chat or arbitrary
  generation on the product's bill. Quotas, input and output caps and the cost cap come from
  `harness/rules/abuse.md` (LLM block) unless SPEC.md's Abuse cases set them.
- No secrets, other users' data or internal ids in prompts. Follow SPEC.md's PII rules; redact before logging.
- **Tools** (SPEC.md §8 per use): the model gets only the tools that use lists; each tool checks its own
  arguments, ownership and limits in code as if called by an untrusted client; calls that change data or spend
  money ask the user first when the spec says so; calls per turn are capped.
- **Retrieved content** (documents, earlier sessions, search results) is untrusted like user input: delimited,
  scoped to what the user may read, size-capped before it reaches the prompt.

## Tests
- App logic: unit and API tests against the recorded adapter: happy path, invalid output → fallback, timeout →
  fallback, rate limit, budget reached.
- **Evals** (`harness/rules/evals.md`): the spec's example set as human-owned ground truth in
  `evals/ground-truth/`, run by `make eval` against the live model, never by `make check`. An LLM requirement is
  `delivered` only with a recent eval at or above the spec's threshold; without ground truth it is
  `needs-human-data`.
- **Scripted fake** (`src/llm/fake.ts`): returns responses a test scripts per call, including hostile ones (wrong
  schema, empty, huge, out-of-range numbers, injected instructions, HTML/SQL in strings). Table-driven tests run every
  consequential path against them.
- Refresh recordings with `LLM_MODE=live npm run llm:record` when a prompt changes; review the diff.
