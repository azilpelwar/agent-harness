#!/usr/bin/env bash
# Install the harness into an app repo, or upgrade an earlier install.
# Usage: ./install.sh <target-dir> [--dry-run] [--force] [--cursor] [--codex]
#   --dry-run  report what would happen and change nothing
#   --force    also overwrite harness files you changed locally (project-owned files are never overwritten)
#   --cursor   also generate .cursor/rules/*.mdc and .cursor/commands/ from the same sources
#   --codex    also copy the workflows to ~/.codex/prompts/ as Codex custom prompts (user-level)
# Claude Code support (CLAUDE.md, .claude/) and AGENTS.md (read by Codex/Cursor) are always installed.
#
# Every managed file is recorded in <target>/harness/manifest.tsv with the harness version and the checksum of the
# copy that was installed. On the next run each template file is one of:
#   new            not in the target                                  → copied
#   unchanged      identical to this version                          → nothing to do
#   updated        untouched since the last install, changed upstream → replaced (project-owned files too)
#   modified       edited locally                                     → kept (replaced only with --force)
#   project-owned  part of the project profile, edited locally        → always kept, even with --force
# Modified and project-owned files that changed upstream get the new copy in .harness/upgrade/<version>/ to merge
# by hand. Files the previous version installed and this one dropped are reported as obsolete and never deleted.
# Any copy that fails is listed and the exit code is 2.
# Bash 3.2 compatible (macOS default shell).
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
usage="Usage: $0 <target-dir> [--dry-run] [--force] [--cursor] [--codex]"
target="${1:-}"; shift || true
[ -n "$target" ] || { echo "$usage" >&2; exit 1; }
case "$target" in -*) echo "$usage" >&2; exit 1 ;; esac

dry=0; force=0; cursor=0; codex=0
for a in "$@"; do
  case "$a" in
    --dry-run) dry=1 ;; --force) force=1 ;; --cursor) cursor=1 ;; --codex) codex=1 ;;
    *) echo "Unknown option: $a" >&2; echo "$usage" >&2; exit 1 ;;
  esac
done

# Files that belong to the project once installed: the profile you rewrite per stack (README "Adapting it to your
# project") and logs the project writes to. Installed when missing, never overwritten, not even with --force.
# A project adds its own paths or globs, one per line, in <target>/.harness-keep.
PROJECT_OWNED="AGENTS.md
harness.env
Makefile
scripts/check.sh
.claude/settings.json
.claude/commands/scaffold.md
.gitignore
docs/harness/INTERVENTIONS.md
docs/harness/LESSONS.md"

MANIFEST_REL="harness/manifest.tsv"

die() { echo "install.sh: $*" >&2; exit 1; }

if command -v sha256sum >/dev/null 2>&1; then sum() { sha256sum "$1" | awk '{print $1}'; }
elif command -v shasum >/dev/null 2>&1; then sum() { shasum -a 256 "$1" | awk '{print $1}'; }
else die "need sha256sum or shasum"; fi

version="$(sed -n 's/^## \[\([0-9][^]]*\)\].*/\1/p' "$here/CHANGELOG.md" | head -1)"
[ -n "$version" ] || die "cannot read the harness version from CHANGELOG.md"
[ -d "$here/template" ] || die "template/ not found next to install.sh"

if [ -e "$target" ] && [ ! -d "$target" ]; then die "$target exists and is not a directory"; fi
if [ -d "$target" ]; then target="$(cd "$target" && pwd)"; fi

work="$(mktemp -d "${TMPDIR:-/tmp}/harness-install.XXXXXX")" || die "cannot create a temp dir"
trap 'rm -rf "$work"' EXIT

# Template file list (relative paths). .DS_Store and similar OS clutter are never managed.
( cd "$here/template" && find . -type f ! -name .DS_Store ! -name '*.swp' | sed 's|^\./||' | LC_ALL=C sort ) \
  > "$work/files" || die "cannot list template files"

# Previous install, if any.
old_manifest="$target/$MANIFEST_REL"
old_version="none"
if [ -f "$old_manifest" ]; then
  old_version="$(awk -F'\t' '$1=="version"{print $2; exit}' "$old_manifest")"
  [ -n "$old_version" ] || old_version="unknown"
  awk -F'\t' '$1!="version" && $1!~/^#/ && NF==2' "$old_manifest" > "$work/old"
elif [ -f "$target/CLAUDE.md" ] || [ -d "$target/harness" ]; then
  old_version="unknown (installed before manifests)"
  : > "$work/old"
else
  : > "$work/old"
fi
old_sum() { awk -F'\t' -v p="$1" '$2==p{print $1; exit}' "$work/old"; }

keep_patterns="$PROJECT_OWNED"
if [ -f "$target/.harness-keep" ]; then
  keep_patterns="$keep_patterns
$(grep -v '^[[:space:]]*#' "$target/.harness-keep" | sed 's/[[:space:]]*$//' | grep -v '^$')"
fi
is_owned() {
  local p pat
  p="$1"
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    # shellcheck disable=SC2254
    case "$p" in $pat) return 0 ;; esac
  done <<EOF
$keep_patterns
EOF
  return 1
}

if [ $dry -eq 0 ] && [ ! -d "$target" ]; then
  mkdir -p "$target" 2>/dev/null || die "cannot create $target"
  target="$(cd "$target" && pwd)"
fi

: > "$work/report"; : > "$work/new_manifest"; : > "$work/failed"
n_new=0; n_unchanged=0; n_updated=0; n_modified=0; n_owned=0; n_forced=0; n_obsolete=0; n_failed=0
upgrade_dir=".harness/upgrade/$version"

note() { printf '  %-14s %s\n' "$1" "$2" >> "$work/report"; }
fail() { n_failed=$((n_failed + 1)); printf '  %s\n    %s\n' "$1" "$2" >> "$work/failed"; }

# put <src> <dst>: copy one file, creating parent dirs; records a failure with the real error message.
put() {
  local err
  [ $dry -eq 1 ] && return 0
  if ! err="$(mkdir -p "$(dirname "$2")" 2>&1)"; then fail "$2" "$err"; return 1; fi
  if ! err="$(cp -p "$1" "$2" 2>&1)"; then fail "$2" "$err"; return 1; fi
  case "$2" in *.sh|*/.githooks/*) chmod +x "$2" 2>/dev/null || true ;; esac
  return 0
}
stash_upstream() { # stash_upstream <src> <rel>: keep the new upstream copy beside the kept file for a manual merge
  put "$1" "$target/$upgrade_dir/$2" || true
}
record() { printf '%s\t%s\n' "$1" "$2" >> "$work/new_manifest"; }

while IFS= read -r rel; do
  src="$here/template/$rel"; dst="$target/$rel"
  new="$(sum "$src")"; old="$(old_sum "$rel")"
  if [ -L "$dst" ] || { [ -e "$dst" ] && [ ! -f "$dst" ]; }; then
    fail "$dst" "exists but is not a regular file; left alone"
    [ -n "$old" ] && record "$old" "$rel"
    continue
  fi
  if [ ! -e "$dst" ]; then
    if put "$src" "$dst"; then n_new=$((n_new + 1)); note new "$rel"; record "$new" "$rel"
    else [ -n "$old" ] && record "$old" "$rel"; fi
    continue
  fi
  cur="$(sum "$dst")"
  if [ "$cur" = "$new" ]; then
    n_unchanged=$((n_unchanged + 1)); record "$new" "$rel"; continue
  fi
  upstream_changed=1; [ -n "$old" ] && [ "$old" = "$new" ] && upstream_changed=0
  if [ -n "$old" ] && [ "$cur" = "$old" ]; then
    # Untouched since the last install (project-owned files included): safe to take the new version.
    if put "$src" "$dst"; then n_updated=$((n_updated + 1)); note updated "$rel"; record "$new" "$rel"
    else record "$old" "$rel"; fi
  elif is_owned "$rel"; then
    n_owned=$((n_owned + 1))
    if [ $upstream_changed -eq 1 ]; then
      stash_upstream "$src" "$rel"; note project-owned "$rel  (kept; new upstream copy: $upgrade_dir/$rel)"
    else
      note project-owned "$rel  (kept; no upstream change)"
    fi
    record "$new" "$rel"
  elif [ $force -eq 1 ]; then
    if put "$src" "$dst"; then n_forced=$((n_forced + 1)); note overwritten "$rel  (local edits replaced: --force)"; record "$new" "$rel"
    else [ -n "$old" ] && record "$old" "$rel"; fi
  else
    n_modified=$((n_modified + 1))
    if [ $upstream_changed -eq 1 ]; then
      stash_upstream "$src" "$rel"; note modified "$rel  (kept; new upstream copy: $upgrade_dir/$rel)"
    else
      note modified "$rel  (kept; no upstream change)"
    fi
    record "$new" "$rel"
  fi
done < "$work/files"

# Obsolete: installed by the previous version, not in this one. Never deleted; stays in the manifest until removed.
while IFS="$(printf '\t')" read -r osum rel; do
  [ -n "$rel" ] || continue
  grep -qxF "$rel" "$work/files" && continue
  [ -e "$target/$rel" ] || continue
  n_obsolete=$((n_obsolete + 1))
  if [ "$(sum "$target/$rel")" = "$osum" ]; then note obsolete "$rel  (delete by hand once nothing uses it)"
  else note obsolete "$rel  (edited locally; delete or keep by hand)"; fi
  record "$osum" "$rel"
done < "$work/old"

write_manifest() {
  local tmp="$target/$MANIFEST_REL.tmp" err
  if ! err="$(mkdir -p "$target/harness" 2>&1)"; then fail "$target/$MANIFEST_REL" "$err"; return; fi
  if ! err="$( { printf '# Managed by agent-harness install.sh. Do not edit: it is how upgrades tell your edits from ours.\n'
                 printf 'version\t%s\n' "$version"
                 LC_ALL=C sort -t "$(printf '\t')" -k2 "$work/new_manifest"; } > "$tmp" 2>&1 && mv "$tmp" "$target/$MANIFEST_REL" 2>&1)"; then
    fail "$target/$MANIFEST_REL" "$err"
  fi
}

if [ $dry -eq 0 ]; then
  write_manifest
  mkdir -p "$target/.harness" 2>/dev/null || fail "$target/.harness" "cannot create directory"
fi

# Cursor and Codex copies are generated, not tracked in the manifest: written when missing or with --force.
extra() { # extra <src> <dst>
  if [ -e "$2" ] && [ $force -eq 0 ]; then return; fi
  if put "$1" "$2"; then note generated "$2"; fi
}
if [ $cursor -eq 1 ]; then
  for f in "$here"/template/harness/rules/*.md; do extra "$f" "$target/.cursor/rules/$(basename "$f" .md).mdc"; done
  for f in "$here"/template/.claude/commands/*.md; do extra "$f" "$target/.cursor/commands/$(basename "$f")"; done
fi
if [ $codex -eq 1 ]; then
  for f in "$here"/template/.claude/commands/*.md; do extra "$f" "$HOME/.codex/prompts/$(basename "$f")"; done
fi

if [ $dry -eq 0 ] && [ ! -d "$target/.git" ]; then
  if git -C "$target" init -q 2>"$work/git.err"; then note git "initialized a git repo"
  else fail "$target/.git" "git init failed: $(cat "$work/git.err")"; fi
fi

# Report.
mode="Install"; [ $dry -eq 1 ] && mode="Dry run (nothing written)"
echo "$mode: agent-harness $version → $target"
echo "Installed before: $old_version"
printf '  new %d · updated %d · unchanged %d · modified %d · project-owned %d · obsolete %d' \
  "$n_new" "$n_updated" "$n_unchanged" "$n_modified" "$n_owned" "$n_obsolete"
[ $n_forced -gt 0 ] && printf ' · overwritten %d' "$n_forced"
printf '\n'
if [ -s "$work/report" ]; then echo; cat "$work/report"; fi
if [ $n_modified -gt 0 ] || [ $n_owned -gt 0 ]; then
  echo
  echo "Kept files are yours. Where upstream changed, merge from $upgrade_dir/ (e.g. diff -u AGENTS.md $upgrade_dir/AGENTS.md)."
fi
if [ $n_obsolete -gt 0 ]; then
  echo
  echo "Obsolete files are never deleted for you. Before removing one, run harness/rules/cleanup.md."
fi
if [ $n_failed -gt 0 ]; then
  echo
  echo "❌ $n_failed file(s) could not be written:" >&2
  cat "$work/failed" >&2
  echo "Fix the cause and re-run; files that failed keep their previous manifest entry." >&2
  exit 2
fi

[ $dry -eq 1 ] && exit 0
if [ "$old_version" = "none" ]; then
  cat <<EOF

✅ Harness installed in $target

Next:
  1. Put the spec in $target/SPEC.md
  2. cd $target && claude     then: /spec-to-plan → /scaffold → /slice <name> ...
     (Codex: "follow .claude/commands/spec-to-plan.md")
     Auto mode instead: /autopilot in Claude Code, or \`make auto\` from a terminal (headless)
EOF
else
  echo
  echo "✅ Harness upgraded to $version in $target. Review with: git -C \"$target\" diff"
fi
