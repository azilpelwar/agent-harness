---
description: Products that call a language model (CAP_LLM=yes) — adapter, fixtures, evals, limits, safety
alwaysApply: false
---

# LLM features (only when `CAP_LLM=yes` in `harness.env`)

The model is an outside service whose answers vary. Build it so the app's own logic is tested deterministically
and the model's quality is measured separately.

## Structure
- One adapter interface per use (`summarise(text): Promise<Summary>`, `classify(...)`), in `src/llm/` (or
  `web/src/llm/` for a frontend-only app calling a proxy). No other file calls a model SDK or HTTP endpoint.
- Two implementations: the real provider (key from an env var named in SPEC.md §8 / §11, never committed) and a
  **recorded** one that replays stored responses from `test/fixtures/llm/<use>/*.json`. `LLM_MODE=live|recorded`
  switches them; tests and `make check` always use `recorded`. No live model call ever runs in `make check` or CI.
- Prompts live in files (`src/llm/prompts/<use>.md`), versioned, with the output schema next to them.
- Validate every model output against its schema (zod). Invalid output → retry once, then the spec's fallback.
  Never pass unvalidated model output to SQL, HTML, a shell, a URL or another tool call.

## Limits and cost
- Timeout per call (spec's latency target, else 30 s), bounded retries with backoff, max tokens per call.
- Per-user and global rate limits on every endpoint that triggers a call; a daily cost cap from config
  (`LLM_DAILY_BUDGET_USD`) that switches to the fallback when reached. Log token counts, not content.

## Safety
- User content that reaches a prompt is data: delimit it, tell the model it is untrusted, and never let it change
  the system instructions, tools or output format (prompt injection). `/security-audit` and `/redteam` probe this.
- No secrets, other users' data or internal ids in prompts. Follow SPEC.md's PII rules; redact before logging.

## Tests
- App logic: unit and API tests against the recorded adapter: happy path, invalid output → fallback, timeout →
  fallback, rate limit, budget reached.
- **Evals** (`test/evals/<use>.eval.ts`, run by `make eval`, not by `make check`): the spec's example set (§8) against
  the live model, graded by exact match, schema, or rules; prints a pass rate. `/spec-audit` uses it as evidence:
  an LLM requirement is `delivered` only with a recent live eval at or above the spec's bar, else `fixture-only`.
- Refresh recordings with `LLM_MODE=live npm run llm:record` when a prompt changes; review the diff.
