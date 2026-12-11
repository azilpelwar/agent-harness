# <Product name> — Product Specification

Version <n> · <date> · Owner: <name>

How to use this template: copy it to `SPEC.md` (or run `/spec-draft "<your idea>"`, which fills it in and asks only
what it cannot infer). Keep every section heading. A section that does not apply says `Not applicable.` Every
testable line carries an id from §0, so the harness can trace it to a story, a test and the release audit.
A line the author did not state but the spec needs (a limit, an error behaviour, a retention period) ends with the
tag `(assumed)`; `/spec-draft` writes it, the human confirms or changes it, and confirming removes the tag. Open
`(assumed)` lines are listed in `/spec-to-plan`'s reply.

## 0. Requirement ids

`FR-n` functional · `DM-n` data · `API-n` endpoints · `UI-n` screens · `LLM-n` model behaviour · `ML-n` own models ·
`MED-n` media · `RT-n` real-time sessions · `COST-n` metering and cost caps · `JOB-n` background work ·
`INT-n` integrations · `PRIV-n` data handling and privacy · `NFR-n` non-functional · `EC-n` edge cases ·
`AB-n` abuse cases · `AC-n` acceptance.
(Use your own prefixes if you prefer; list them here. `/spec-to-plan` copies this list into `SPEC_ID_PATTERN`.)

## 1. Capabilities

What this product needs. `/spec-to-plan` copies it into `harness.env` (`CAP_*`), which switches harness steps,
rules and checks on or off. Answer every line.

| Capability | Answer | Notes |
|---|---|---|
| UI | yes / no | web screens people use in a browser (§7) |
| API | yes / no | an HTTP API, for the UI or for other clients (§6). `no` = frontend-only app |
| Database | postgres / none | `none` = no persistent data, or data only in files the app ships with |
| Auth | none / password / oauth / magic-link / external (<provider>) | who signs in, and how (§3). `external` = a hosted identity provider issues the tokens; the API verifies them |
| Sign-up policy | open / invite-only / allowlist | who may create an account (§3); `open` when Auth = none |
| LLM | yes / no | the product itself calls a language model (§8) |
| Media | none / image / audio / video / document / camera / microphone / screen (any combination) | files (upload, processing, playback, generation; `document` = PDF, office files, text) and live capture in the browser (`screen` = screen or tab sharing) (§9) |
| ML | none / browser / server | the product runs its own non-LLM model (pose, detection, classification) (§8b) |
| Background jobs | yes / no | scheduled or queued work outside a request (§10) |
| Realtime | none / push / media | `push` = live updates pushed to clients (websocket, SSE); `media` = live audio or video sessions through a media server, usually with a server-side agent (§9b) |
| Metering | none / global / per-user | paid outside calls (model, speech, media minutes, APIs) counted against a cost cap: one cap for the product, or per user as well (§8c) |
| Integrations | none / list | outside services: payments, email, maps, storage, data feeds (§11) |
| Deployment | no / yes | `yes` when §16 names a host people will use (not "Local only"): backups, migrations on live data, logs, health and alerts (`harness/rules/operations.md`) |
| UI design | default / custom | `default` = the harness design system as is; `custom` = §7b overrides its tokens (UI = yes only) |

## 2. Summary

One paragraph: what it is, who it is for, the problem it solves. Then 3–5 goals, each measurable.

## 3. Users, roles and flows

- Roles and what each may do (a permission table if more than one role).
- Sign-up and account lifecycle (Auth ≠ none): how an account is created under the §1 sign-up policy (who invites,
  where the allowlist lives and who edits it), what a person who is not allowed sees, and what deleting an account
  removes (§12b). With `external` auth: the provider, which sign-in methods it offers, and which provider events
  (user deleted, user disabled) the product must act on.
- The main flows, step by step (Flow A, Flow B ...). Each flow ends with what the user sees.

## 4. Scope

- **In this build:** the features, by id range.
- **Out of scope:** what will not be built, so nobody builds it by guess.
- **Later phases:** what may come after this build, in plain sentences **without ids** (so no audit or story picks
  them up). They are not built; they only stop the design from closing a door the product will need (a second
  role, a paid tier, another language).

## 5. Functional requirements

One line per rule, each testable: `**FR-n** <actor> can <action> <object> <constraint>; <what happens on success>;
<what happens on failure, with the status or message>.` Group by feature.

## 6. API (if API = yes)

| Id | Method + path | Auth | Request (fields, types, limits) | Success (status + example) | Errors (status + code) |
|---|---|---|---|---|---|

Error shape, pagination style, id format, money and time formats, if they differ from the harness defaults.

## 7. Screens (if UI = yes)

| Id | Screen | Route | Who | Lead (what it opens with) | Primary action | Immersive? |
|---|---|---|---|---|---|---|

Immersive = fills the viewport (camera, canvas, map, video) instead of the standard page layout; it still has a
visible way back.

Per screen: what the user can do; loading / empty / error / success states; form fields with limits. Viewports
it must support. Themes: light and dark following the system setting (light when there is none), with a toggle,
unless you say otherwise here. A prototype or mock, if any (path), and whether pixel baselines are wanted.

## 7b. Visual design (if UI = yes)

`default`: write "Harness design system" and nothing else; the screens use `harness/rules/design-system.md` as is.

`custom` (UI design = custom in §1): only what differs from the harness design system. Everything not listed here
keeps the default. The structure (kit components, layout, the four states, accessibility) never changes.

- **Colour tokens, light and dark:** a value per token you override (canvas, card, border, text, muted, accent,
  accent text, success, danger), both themes. Every pair must pass WCAG AA; the build re-checks.
- **Fonts:** family and weights for body and headings, and where the font files come from (self-hosted).
- **Density:** comfortable (default) or compact.
- **Radius:** sharper, default or rounder (or px values for small, medium, large).
- **Per-screen theme:** screens that always use one theme whatever the system setting (an immersive call screen
  that is always dark), by screen id.
- A brand reference (path to a mock or style sheet), if any.

## 8. LLM behaviour (if LLM = yes)

- **LLM-n** per use: what the model does (summarise, classify, extract, chat, generate), its input, the exact
  output shape (JSON schema or text rules), and what counts as a good answer (3–10 example inputs with expected
  outputs or grading rules: this becomes the eval set).
- **Tools** per use: each tool the model may call (name, arguments, what it reads or changes), which calls need the
  user's confirmation first, and the limit on calls per turn. "None" when the model only returns text or JSON.
- **Retrieved content** per use: what is put into the prompt besides the user's input (documents, earlier
  sessions, search results, uploaded files), where it comes from, whose data it may include (only the user's own
  unless stated), how much, and whether answers must cite it. All of it is untrusted data in the prompt.
- **Guardrails** per use: what the model must refuse or steer away from, what it must never say or claim (advice it
  is not qualified to give, promises on the product's behalf), and what happens when a guardrail fires (refusal
  text, a handoff, the turn ends).
- **Eval plan** per use: the ground-truth set (size, who writes it, format), the metric and pass threshold, and when
  it runs (before release, on prompt changes). Until the set exists, the requirement is `needs-human-data`.
- Model tier or family if it matters; latency target. Cost per call and the caps live in §8c.
- Fallback when the model fails, times out or returns invalid output (retry, default answer, error shown).
- Safety: user content that reaches the prompt (prompt injection), content the model must refuse, PII rules,
  what is logged.

## 8b. On-device or server ML (if ML ≠ none)

- **ML-n** per model: task, input (camera frames, audio, images, rows), output, where it runs (browser via WASM or
  WebGPU, or server), model file and size, and the latency or frame-rate target.
- **Accuracy:** the metric and threshold (`NFR-n`: "≥ 90% of reps counted correctly on the labelled set"), and the
  labelled examples you will provide (how many, which format, where). Until they exist, those requirements are
  reported as `needs-human-data`, never faked.

## 8c. Metering and cost caps (if Metering ≠ none)

- **COST-n** per paid call: the vendor, what is billed and its unit (input and output tokens, audio seconds,
  characters synthesised, session minutes, requests), and which feature makes the call.
- **Price table:** unit prices are config (an env var or a committed price file), never constants in code; the
  date they were checked.
- **Caps:** each cap's scope (product-wide, per user, per session), amount (in money or units), period (per
  session, day, month) and the time zone its period resets in.
- **At 80%:** what the user (and the operator) sees: a warning, a notice of time left.
- **At 100%:** what stops and what still works: the feature switches to its fallback or is blocked with a message;
  an in-progress session ends gracefully or finishes its current turn.
- **Grace:** any allowance past the cap (finish the current sentence, a few seconds, one more request), or none.
- **Backstop:** the hard limit set at each vendor (account spending limit, key quota) in case the product's own
  metering fails, and who sets it (always a person).

## 9. Media (if Media ≠ none)

- **MED-n** per use: upload, processing (resize, transcode, transcribe, thumbnail), playback, or generation.
- Accepted formats, max size, max duration or dimensions; what happens above a limit.
- Where files live (local volume, object storage), retention, who can access each file.
- Processing time target, and whether it may run in the background.
- **Documents** (`document`): accepted types, max pages, whether text is extracted and where it goes (search, a
  prompt), and what happens to scanned or password-protected files.
- **Live capture** (camera / microphone / screen): what is captured and why, when the user starts and stops it, what happens
  on each failure (denied, no device, device busy, insecure page), whether anything is recorded or uploaded (or
  everything stays on the device), and what can only be checked by hand on real hardware (frame rate, latency).

## 9b. Real-time sessions (if Realtime = media)

- **RT-n** per session type: who joins (the user, a server-side agent, other users), what flows each way (audio,
  video, screen, text, data messages), and what the user sees during the session.
- **Media server:** self-hosted or managed, how clients get a short-lived join token (from the API, scoped to one
  session), and where it runs in development (`docker compose`) and in production.
- **Agent worker:** what the server-side participant does, the process that runs it (its own service), how it is
  dispatched to a session, and how many sessions one worker serves.
- **Turn pipeline:** the stages from the user speaking to the reply being heard or seen (voice activity and turn
  detection, speech to text, model, text to speech, avatar or video), and who may interrupt whom.
- **Latency budget per stage:** a target per stage and end to end (for example: end of speech to first audio of the
  reply), and how it is measured. What headless tests cannot measure is checked by hand.
- **Lifecycle:** how a session starts, the maximum length, idle and silence timeouts, what reconnects after a
  network drop (and for how long), and how it ends (user, timeout, cap reached, error).
- **Fallbacks:** what happens when each stage or vendor fails or is slow (retry, switch to text, end the session
  with a message), and when the media server is unreachable.
- **What is stored:** recordings, transcripts, summaries or nothing; where, for how long, and who can see them
  (§12b).

## 10. Background jobs (if Background jobs = yes)

- **JOB-n**: trigger (schedule, queue, event), what it does, how often, retries and backoff, what happens on failure,
  and how a user sees the result.

## 11. Integrations (if any)

- **INT-n** per service: what it is used for, the real endpoint or dataset (URL), credentials needed (env var
  names, never values), rate limits, and the behaviour when it is down.

## 12. Data model

- **DM-n** per entity: fields, types, required, unique, limits, relations, delete behaviour. Seed or reference data
  and where it comes from.

## 12b. Data handling and privacy

- **PRIV-n**: each kind of personal or sensitive data the product collects (account details, uploads, recordings,
  transcripts, model inputs and outputs, usage), why, where it is stored, how long it is kept, and who can see it.
- Which outside services receive it (model, speech, media, analytics vendors), and whether they may keep or train
  on it.
- What a user can see, export and delete themselves, and what account deletion removes (including copies at
  vendors and in backups, and the deadline).
- Consent the product asks for (recording, camera, microphone, screen) and when it asks.
- What is never logged. Write "No personal data beyond the account" if that is all.

## 13. Non-functional requirements

- **NFR-n**: performance (latency, throughput, page load), security, accessibility (WCAG level), privacy,
  browser and device support, availability.
- **Expected peak traffic (required):** requests per second at the busiest moment you expect (or concurrent users
  and what each does per minute), the share of writes, and the hottest shared thing under that peak (one event's
  seats, one product's stock, one account) with how many clients hit it at once. Example: `peak 200 req/s, 20%
  writes; on-sale: 2,000 buyers on one event within 60 s`. Write `No stated load` only if there is truly none;
  never leave it blank. The build checks headroom of at least 2x over this peak before release.

## 14. Edge cases

- **EC-n**: empty, zero, max, duplicate, concurrent, expired, malformed, unauthorised, offline, slow network.

## 14b. Abuse cases

- **AB-n**: valid use that would hurt the product in bulk or in intent, and the limit that stops it: who could
  abuse what (the AI feature used as a free general chatbot, scraping every record, farming free trials, filling
  storage, spamming invites, holding a live session open), the limit (per user, per IP, per day, a cost cap) and
  what the user sees when it hits (429 with a message, a fallback). Write "Use the harness defaults" to take the
  defaults in `harness/rules/abuse.md`; `/spec-to-plan` then writes them here and logs them.
- **Required line:** `Harness defaults that don't fit:` followed by each `harness/rules/abuse.md` default that is
  wrong for this product and its replacement (`LLM calls per user per day 50 → 200: a session makes ~40 calls`),
  or `none`. Defaults not named here apply.

## 15. Acceptance criteria

- **AC-n**: how a reviewer decides the build is done, each one checkable (a command, a click path, a test).

## 16. Runtime profile and deployment

API port, web port, health route and its exact body, boot deadline after `docker compose up`, required env vars.

**Additional services** beyond the API, web and database (a media server, an agent worker, a queue, a search
index), one row each:

| Service | What it does | Image or runtime | Port (local) | Health check (command or route, and what passes) | Needed at boot? |
|---|---|---|---|---|---|

Deployment, if any: where (host), who deploys (always a person: the agent prepares config and docs only), the
public URL (HTTPS), and the env vars per environment. Write "Local only" if there is no deployment.
If deployed, also:
- **Backups:** how often, kept where, for how long, and the longest acceptable data loss (e.g. "daily, 14 days, lose
  at most 24 h").
- **Alerts:** where errors and downtime are reported (error tracker, uptime check, email) and who receives them.
  Leave it empty only on purpose: the harness lists it as an open question.

## 17. Open questions

Anything undecided. `/spec-to-plan` lists these first and logs each answer in `docs/DECISIONS.md`.

## 18. Decisions already made (optional)

Choices the author has already settled (a vendor, a framework, a hosting provider, a trade-off), each with a short
reason, so the build does not reopen them. `/spec-to-plan` copies each into `docs/DECISIONS.md` as given. A choice
here that conflicts with the harness Stack is flagged in its reply, not silently applied.
