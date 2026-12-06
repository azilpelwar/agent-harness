#!/usr/bin/env bash
# Export Claude Code sessions for THIS project to chat-logs/*.md (readable markdown), one file per session plus one
# per subagent (<stamp>-<session8>-<agent>.md). Sources, merged by session id (the larger, i.e. more complete, copy wins):
#   - Claude Code's transcript folder: ~/.claude/projects/<project-path-with-dashes>/<session-id>.jsonl
#     (subagents: <session-id>/subagents/*.jsonl next to it)
#   - chat-logs/raw/, the backups .claude/hooks/save-chat.sh writes at every session end and /clear
# Raw .jsonl is never copied into the published folder. Usage: scripts/export-claude-logs.sh   Then run: make sanitize
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
encoded="$(printf '%s' "$root" | sed 's/[^A-Za-z0-9]/-/g')"
src="$HOME/.claude/projects/$encoded"
if [ ! -d "$src" ]; then
  # Fallback: any project dir whose name ends with this folder's name.
  src="$(ls -d "$HOME"/.claude/projects/*-"$(basename "$root")" 2>/dev/null | head -1 || true)"
fi
raw="$root/chat-logs/raw"
dirs=()
[ -n "$src" ] && [ -d "$src" ] && dirs+=("$src")
[ -d "$raw" ] && dirs+=("$raw")
[ ${#dirs[@]} -gt 0 ] || { echo "No Claude Code transcripts found for $root (nor chat-logs/raw/)"; exit 1; }

size() { wc -c < "$1" | tr -d ' '; }
# pick <relative path>: the larger copy of it across the source dirs, or nothing.
pick() {
  local best="" b=0 d f s
  for d in "${dirs[@]}"; do
    f="$d/$1"; [ -f "$f" ] || continue
    s=$(size "$f"); if [ "$s" -gt "$b" ]; then best="$f"; b=$s; fi
  done
  printf '%s' "$best"
}

out="$root/chat-logs"
mkdir -p "$out"
n=0; ns=0
for sid in $(for d in "${dirs[@]}"; do for f in "$d"/*.jsonl; do [ -e "$f" ] && basename "$f" .jsonl; done; done | sort -u); do
  node "$root/scripts/claude-log-to-md.mjs" "$(pick "$sid.jsonl")" "$out"
  n=$((n+1))
  for rel in $(for d in "${dirs[@]}"; do [ -d "$d/$sid" ] && (cd "$d/$sid" && find . -name '*.jsonl' -type f | sed 's#^\./##'); done | sort -u); do
    agent="$(basename "$rel" .jsonl)"
    node "$root/scripts/claude-log-to-md.mjs" "$(pick "$sid/$rel")" "$out" "${sid:0:8}-${agent}"
    ns=$((ns+1))
  done
done
echo "✅ exported $n session(s) and $ns subagent transcript(s) from ${dirs[*]} to chat-logs/ — now run: make sanitize"
