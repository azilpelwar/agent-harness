---
description: Products that upload, process, store, play or generate image, audio or video (CAP_MEDIA≠none)
alwaysApply: false
---

# Media features (only when `CAP_MEDIA` in `harness.env` is not `none`)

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

## Storage and delivery
- One storage interface (`put/get/delete/signedUrl`), a local-volume adapter for dev and tests, and the real one
  (object storage) switched by env. Access is checked per file (ownership), signed URLs expire.
- Serve with the detected `Content-Type`, `X-Content-Type-Options: nosniff`, and HTTP range support for audio/video.
- Retention and deletion as the spec says; deleting the record deletes the stored file.

## Tests
- Tiny committed fixtures (`test/fixtures/media/`: a few KB each), plus generated ones for limits (an oversized
  header, a fake extension, a zero-length file). Never commit large media.
- Job tests use the local storage adapter and run the worker in-process. E2E covers upload → processing → ready.
- `/load-test` exercises uploads at the spec's size limit, and processing throughput if the spec sets one.
