#!/usr/bin/env bash
# SessionEnd hook: back up the Claude Code transcript to chat-logs/raw/ when a session ends, including `/clear`.
# Saved as raw/<session-id>.jsonl, plus raw/<session-id>/ with the session's subagent transcripts if it has any,
# so a later save of the same session overwrites the earlier one and nothing is duplicated.
# chat-logs/raw/ is gitignored for good: scripts/export-claude-logs.sh turns it into sanitized markdown at /release.
# Never blocks or fails the session.
input="$(cat)"
root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
out="$root/chat-logs/raw"
src="$(printf '%s' "$input" | node -e '
  let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
    try { process.stdout.write(JSON.parse(s).transcript_path || ""); } catch {}
  });' 2>/dev/null)"
[ -n "$src" ] && [ -f "$src" ] || exit 0
mkdir -p "$out" || exit 0
sid="$(basename "$src" .jsonl)"
cp "$src" "$out/$sid.jsonl" 2>/dev/null || true
side="$(dirname "$src")/$sid"
if [ -d "$side" ]; then
  find "$side" -name '*.jsonl' -type f 2>/dev/null | while IFS= read -r f; do
    rel="${f#"$side"/}"
    mkdir -p "$out/$sid/$(dirname "$rel")" && cp "$f" "$out/$sid/$rel"
  done
fi
exit 0
