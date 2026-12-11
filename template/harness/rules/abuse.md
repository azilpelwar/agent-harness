---
description: Functional abuse — valid requests that are harmful in bulk or in intent (cost, scraping, farming, quotas, amplification, queue fairness)
alwaysApply: false
---

# Functional abuse (apply each block whose capability or feature the product has)

`security.md` stops requests that break the rules. This file is about requests that follow the rules one at a time
and still hurt the product: running up its bill, copying its data, farming its free tier, or using a feature for
something it was not built for. A spec rarely states these limits, so the harness adds them by default.

**How it applies.** `/spec-to-plan` copies each block that applies into SPEC.md's Abuse cases (AB-n) when the spec
has none, puts its limits on the story cards (an "Abuse" criterion per card that touches the feature), and logs
every default it picked in docs/DECISIONS.md. `/security-audit` tests them from the code side, the attacker in
`/redteam` probes them from outside (area `abuse`). Every limit is an env var with the default below, read through
`src/config.ts`, so a human can tune it without code. Counters live in the database or another shared store, never
in process memory (`correctness.md`). A limit the spec rules out is not added: the spec wins, and the decision log
says so.

**Safety limits are the human's call.** Any decision that removes a limit, raises it, or turns it off (a cap, quota,
rate limit, timeout, size limit) is tagged `safety-limit` in docs/DECISIONS.md and flagged for human review: in
human mode the step's review flag is 🔴 and names it; in auto mode it goes in `docs/auto/REPORT.md` "Review these
first" (`harness/rules/auto-mode.md`). The product-owner may decide it to keep the run moving, never approve it.
Load benches raise limits only in `load/docker-compose.bench.yml`, never in the shipped defaults (`security.md`).

## Request amplification (any request whose work grows with its input)
One valid request can create or touch thousands of rows: an order with many lines and large quantities, a CSV
import, a bulk invite, a batch update, a send to a recipient list. Per-request rate limits don't see this.
- **Cap the total, not only the parts.** Every such request has a cap on its total work: lines × quantity per
  order, rows per import, recipients per send, ids per batch call. One env var per cap, read through
  `src/config.ts`, with a default high enough that normal use never hits it (the spec's value, else about 10× the
  largest realistic request the spec describes, logged in docs/DECISIONS.md).
- Checked before any row is written; over the cap → 422 (or the spec's code) with the error shape naming the cap.
  Large but legitimate work (a big import) runs as a job with its own cap, never inline.
- Tests per cap: exactly at the cap passes, one over is rejected and writes nothing.
 (`CAP_LLM=yes`)
- **Scope guard.** Every endpoint that calls a model serves only the product's task. Off-topic use (general chat,
  homework, code generation, translation of arbitrary text, role-play) is refused before the model is called where
  possible (a cheap classifier, a structured input with fixed fields instead of free text, length limits), and in
  the system prompt otherwise. A free-text box that forwards anything to the model is a free chatbot on your bill.
- **System prompt and tool extraction.** Requests to reveal, repeat, translate or summarise the instructions, tools
  or other users' context get the normal refusal shape. Probe it in several phrasings and languages.
- **Input stuffing.** Max input characters per field and per request (spec value, else 4,000 characters); the
  server counts, not the client. Files or URLs that expand into prompt text count after expansion.
- **Output amplification.** Max output tokens per call; refuse requests that ask for "as long as possible", many
  variants, or repeated generation in one call; no client-controlled `max_tokens`, `n`, temperature or model name.
- **Per-user quota.** Calls per user per day (default 50) and per minute (default 5), plus a per-IP limit for any
  model call reachable without login (default 10 per day). 429 with the error shape and a retry hint.
- **Multi-account spreading.** Quotas also per IP and per device or payment fingerprint where the product has one;
  new accounts get a lower quota until verified (email or what the spec uses).
- **Global cost cap.** `LLM_DAILY_BUDGET_USD` switches every model endpoint to the spec's fallback when reached
  (`llm.md`), and logs it. Tests: quota reached, budget reached, off-topic refused, extraction refused.

## Accounts and free tiers (`CAP_AUTH` is not `none`)
- **Signup farming.** Per-IP signup limit (default 5 per hour) and the same email normalised (case, `+tag`, dots
  for providers that ignore them) counts as one account. Disposable-email blocking only when the spec asks.
- **Trial and credit resets.** Anything granted once per user (trial, credits, coupon) is keyed to something a new
  account cannot reset alone (verified email, payment fingerprint, device) and is checked in the same transaction
  that grants it.
- **Referral and invite loops.** Rewards only after the referred account does the qualifying action; self-referral
  (same email root, IP, payment fingerprint) earns nothing; a cap per referrer.

## Data scraping (any list, search or public detail endpoint)
- **Enumeration.** Public ids are unguessable (UUIDs, not sequential) unless the spec shows integers; then rate
  limit detail reads and make 404s for missing and forbidden look the same.
- **Bulk reads.** `limit` capped (`api-contract.md`), deep offsets capped or cursor-only, per-user and per-IP read
  limits on search and list endpoints (default 120 per minute).
- **Bulk export.** Export endpoints are authenticated, rate limited (default 5 per hour) and scoped to the caller's
  own data; large exports run as jobs with a size cap.

## Storage and media (`CAP_MEDIA` is not `none`, or any upload)
- **Quotas.** Per-user storage quota and file count (spec values, else 100 MB and 500 files); checked before the
  upload is accepted, not after.
- **Processing amplification.** Small input that costs a lot to process (long durations, huge dimensions, many
  pages, nested archives) is rejected by probe before any job runs (`media.md`); jobs per user are capped.
- **Free hosting.** Uploaded files are served only where the product needs it, with `Content-Disposition` and no
  hotlinking from other origins where the spec allows; public links expire.

## Jobs and queues (`CAP_JOBS=yes`, or any outbound webhooks, emails or deliveries)
- Jobs per user in flight (default 5) and per day; a duplicate request for the same work returns the existing job.
  One user cannot fill the queue for everyone.
- **Fair claiming across tenants.** Outbound work for many tenants (webhooks, emails, jobs) is claimed per tenant
  in turn (round robin over tenants with ready work, e.g. one `DISTINCT ON (tenant_id)` batch per pass), not
  oldest-first across everyone, with a cap on in-flight work per tenant (default 5, env var). A tenant at its cap
  is skipped until a slot frees. Delivery timeouts are short (default 10 s) so a slow receiver holds its slot, not
  the worker.
- Test: tenant A has a receiver that never answers in time and a backlog of 100 deliveries; tenant B enqueues one
  delivery and it arrives within one claim cycle plus its own delivery time, not after A's backlog.

## Messaging (any feature that sends email, SMS, push or invites to an address the user types)
- Per-user and per-recipient limits (default 10 per hour, 3 per recipient per day), no free-text in the subject or
  sender name, and an unsubscribe or block path where the spec has one. The product must not be a free spam relay.

## Realtime (`CAP_REALTIME` is not `none`)
- Connections per user (default 5) and per IP, message rate per connection, max message size, idle timeout, and
  subscriptions only to channels the user can read.

## Live media sessions (`CAP_REALTIME=media`)
A live session with a server-side agent runs paid speech, model and media calls every second it is open, so an
open tab is a running bill.
- **One live session per user** at a time (default 1); a second join ends or refuses the first, as the spec says.
- **Session length:** max minutes per session (spec value, else 30), with a warning before the end.
- **Minutes per user per day** (default 60) and sessions per user per day (default 10), counted by the metering
  layer (`llm.md` "Metering"), plus a lower allowance for unverified accounts.
- **Silence and idle timeout:** no speech from the user for 2 minutes (default) ends the session; a hidden tab or
  lost connection that does not come back within the reconnect window (default 30 s) ends it too.
- **Join tokens:** issued by the API only, for one session the caller owns, short-lived (default 10 minutes to
  join), and never reusable for another session; the media server rejects joins it did not get from the API.
- **Agent dispatch:** an agent joins only sessions the API created; sessions that end free their agent at once
  (no orphaned agents billing in empty rooms).
- Tests: second session, length cap, daily minutes cap, silence timeout, expired and foreign join tokens.

## Reporting
- Abuse findings with a limit the spec states are FAIL. Missing limits the spec does not state are RISK: fixed
  with the defaults above unless the human or the spec rules them out. Both go in docs/REDTEAM.md.
