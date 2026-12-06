# Chat logs

Exported agent sessions used to build this app, one file per session, named `<start time>-<session id>.md`,
plus one per subagent (`<start time>-<session id>-<agent>.md`). Sorted by name, they read in build order.

They show how the harness (AGENTS.md, `harness/rules/`, `.claude/commands/`) was used.
Logs were sanitized with `scripts/sanitize-logs.sh` (secrets, emails, local paths redacted).
`raw/` (gitignored) holds the unsanitized transcript backups saved at each session end; it is never published.
