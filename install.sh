#!/usr/bin/env bash
# Install the harness into a (new or existing) app repo.
# Usage: ./install.sh <target-dir> [--force] [--cursor] [--codex]
#   --force   overwrite harness files that already exist in the target
#   --cursor  also generate .cursor/rules/*.mdc and .cursor/commands/ from the same sources
#   --codex   also copy the workflows to ~/.codex/prompts/ as Codex custom prompts (user-level)
# Claude Code support (CLAUDE.md, .claude/) and AGENTS.md (read by Codex/Cursor) are always installed.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
target="${1:-}"; shift || true
[ -n "$target" ] || { echo "Usage: $0 <target-dir> [--force] [--cursor] [--codex]"; exit 1; }

force=0; cursor=0; codex=0
for a in "$@"; do
  case "$a" in
    --force) force=1 ;; --cursor) cursor=1 ;; --codex) codex=1 ;;
    *) echo "Unknown option: $a"; exit 1 ;;
  esac
done

copy() { # copy <src> <dst>, respecting --force
  if [ $force -eq 1 ]; then cp -R "$1" "$2"; else cp -R -n "$1" "$2" 2>/dev/null || true; fi
}

mkdir -p "$target"
target="$(cd "$target" && pwd)"

copy "$here/template/." "$target/"
chmod +x "$target"/scripts/*.sh "$target"/.claude/hooks/*.sh "$target"/load/*.sh

if [ $cursor -eq 1 ]; then
  mkdir -p "$target/.cursor/rules" "$target/.cursor/commands"
  for f in "$here"/template/harness/rules/*.md; do copy "$f" "$target/.cursor/rules/$(basename "$f" .md).mdc"; done
  for f in "$here"/template/.claude/commands/*.md; do copy "$f" "$target/.cursor/commands/"; done
  echo "• Cursor files generated in .cursor/"
fi

if [ $codex -eq 1 ]; then
  mkdir -p "$HOME/.codex/prompts"
  for f in "$here"/template/.claude/commands/*.md; do copy "$f" "$HOME/.codex/prompts/$(basename "$f")"; done
  echo "• Codex prompts copied to ~/.codex/prompts/ (invoke as /prompts:<name> or /<name>, depending on version)"
fi

mkdir -p "$target/.harness"
[ -f "$target/.harness/private-words.txt" ] || printf '# one word or name per line; redacted from chat logs\n' > "$target/.harness/private-words.txt"

[ -d "$target/.git" ] || { git -C "$target" init -q; echo "• Initialized git repo"; }

cat <<EOF
✅ Harness installed in $target

Next:
  1. Put the spec in $target/SPEC.md
  2. cd $target && claude     then: /spec-to-plan → /scaffold → /slice <name> ...
     (Codex: "follow .claude/commands/spec-to-plan.md")
  3. Add private words to .harness/private-words.txt (used by make sanitize)
EOF
