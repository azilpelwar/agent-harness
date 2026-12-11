---
description: Products that capture (camera, microphone, screen), upload, process, store, play or generate media, or run live media sessions (CAP_MEDIA≠none or CAP_REALTIME=media)
alwaysApply: false
---

# Media features (only when `CAP_MEDIA` in `harness.env` is not `none`, or `CAP_REALTIME=media`)

The Intake, Processing and Storage sections apply to uploaded or generated files; Documents to `document`; Device
capture and Real-time apply when the browser captures from a camera, microphone or screen; Media sessions to
`CAP_REALTIME=media`.

## Intake
- Limits from SPEC.md §9 enforced while streaming, before the file is fully read: max bytes, then max dimensions /
  duration / frame count after probing. Over a limit → 413 or 422 with the spec's message.
- Type by magic bytes and a real probe (`sharp` metadata for images, `ffprobe` for audio/video), never by extension
  or client `Content-Type`. Reject decompression bombs (huge pixel counts, absurd frame rates) and polyglots.
- Server-generated storage keys; the original file name is metadata only.

## Processing
- Anything slower than the request budget (transcode, transcribe, thumbnails of video) runs as a background job with
  a status the client can poll or receive (`queued | processing | ready | failed`), never in the request path.
- Tools run with timeouts and resource limits; their arguments are built from validated values, never from input
  strings. A failed job is retried with a bound, then marked `failed` with a reason.

## Documents (`CAP_MEDIA` includes `document`)
- Max bytes and max pages (spec values, else 20 MB and 100 pages), checked by probe before parsing. Parse in a job
  with a timeout and memory limit; never in the request path for large files.
- Encrypted, password-protected or scanned (image-only) files get the spec's behaviour or a clear message; no OCR
  unless the spec asks.
- Extracted text that reaches a prompt is untrusted retrieved content (`llm.md`); embedded scripts, macros, links
  and external references are never executed or fetched.

## Storage and delivery
- One storage interface (`put/get/delete/signedUrl`), a local-volume adapter for dev and tests, and the real one
  (object storage) switched by env. Access is checked per file (ownership), signed URLs expire.
- Serve with the detected `Content-Type`, `X-Content-Type-Options: nosniff`, and HTTP range support for audio/video.
- Retention and deletion as the spec says; deleting the record deletes the stored file.

## Tests
- Tiny committed fixtures (`test/fixtures/media/`: a few KB each; over 512 KB fails `rule-checks.sh media-fixtures-small`), plus generated ones for limits (an oversized
  header, a fake extension, a zero-length file). Never commit large media.
- Job tests use the local storage adapter and run the worker in-process. E2E covers upload → processing → ready.
- `/load-test` exercises uploads at the spec's size limit, and processing throughput if the spec sets one.

## Device capture (only when `CAP_MEDIA` includes `camera`, `microphone` or `screen`)
- **Ask on a user action**, never on page load: a button ("Start camera") calls `getUserMedia`; explain why before
  the browser prompt. Request only what the spec needs (resolution, frame rate, `audio: false` when unused).
- **One message per failure**, each with a next step: `NotAllowedError` (denied: how to re-enable in the browser),
  `NotFoundError` (no device), `NotReadableError` (in use by another app), `OverconstrainedError` (retry with looser
  constraints), `SecurityError` / no `navigator.mediaDevices` (not a secure context: HTTPS or localhost only).
  Check `window.isSecureContext` first.
- **Always release**: stop every track (`stream.getTracks().forEach(t => t.stop())`) when the screen unmounts, the
  user stops, the tab is hidden (`visibilitychange`), or an error occurs. A test asserts tracks end on unmount.
- **Screen sharing** (`screen`): `navigator.mediaDevices.getDisplayMedia` on a user action only; the browser picks
  the surface, the app cannot pre-select it or remember the choice. Cancelling the picker is `NotAllowedError` (its
  own message, not an error page). Listen for the video track's `ended` event: the user can stop sharing from the
  browser's own bar at any time. Request audio only when the spec needs tab audio. Mobile browsers mostly lack it:
  feature-detect and hide the control.
- `Permissions-Policy` allows only what is used (`camera=(self)`, `microphone=(self)`, `display-capture=(self)`);
  see the CSP presets in `harness/rules/security.md`.

## Real-time and per-frame code (capture, canvas, audio, animation)
- The per-frame logic (pose maths, audio levels, detection, smoothing) lives in a **framework-free core module**
  (`src/core/` or `web/src/core/`): plain functions or a class taking frames or samples in, results out. The UI
  only wires input → core → output.
- No framework state update per frame: keep frame data in refs or the core, render to canvas directly, and push to
  React state only on meaningful changes, throttled (a few per second).
- One `requestAnimationFrame` (or `requestVideoFrameCallback`) loop per view, cancelled on unmount; skip frames
  when processing is slower than input instead of queuing them; heavy work in a Web Worker.
- Core unit tests use **synthetic sequences** (generated frames or samples with known answers: still, moving,
  noise, dropouts) and assert results and timing budgets.

## Media sessions (`CAP_REALTIME=media`)
- Browser media goes to the **media server** over WebRTC, never through the app API. The API only creates the
  session, issues a short-lived join token scoped to it, and records its lifecycle (`abuse.md` "Live media
  sessions").
- The client handles: join failure, reconnect after a network drop (with a visible state), device change mid-call,
  the agent leaving, and the session ending for each reason in SPEC.md §9b (user, timeout, cap, error), each with
  its own message. Tracks are released on every exit path (Device capture above).
- The agent worker's turn logic is tested without a media server (scripted transcripts in, actions out). Each
  stage of the turn pipeline sits behind an adapter with a recorded or scripted fake, like `llm.md`, and every
  paid stage goes through the metering layer.
- Per-stage latency from SPEC.md §9b is logged per turn (timestamps per stage, no content). Real end-to-end
  latency, audio quality and interruption feel are `manual-pending` rows with a written procedure.
- What is stored (recordings, transcripts) follows SPEC.md §9b and §12b; nothing is recorded by default.

## Testing capture end to end
- Playwright launches Chromium with `--use-fake-ui-for-media-stream --use-fake-device-for-media-stream`, plus
  `--use-file-for-fake-video-capture=<fixture>.y4m` / `--use-file-for-fake-audio-capture=<fixture>.wav` for a
  recorded input (`test/fixtures/media/`, a few seconds, small). Grant permissions in the context
  (`permissions: ['camera', 'microphone']`) and test the denied path with a context that has none. Screen
  sharing: Chromium's `--auto-select-desktop-capture-source=<window title>` (or `--auto-accept-this-tab-capture`)
  answers the picker; check the flag on the pinned Chromium version, and fall back to a `manual-pending` row.
- E2E covers: permission granted → feature works on the recorded input; denied → its message; no device → its
  message; leaving the screen → tracks stopped.
- What headless runs cannot measure (real frame rate, latency, GPU behaviour) is a `manual-pending` audit row with a
  written procedure (`.claude/commands/spec-audit.md`), never silently `delivered`.
