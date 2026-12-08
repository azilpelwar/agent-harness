---
description: "Log a manual human intervention for later harness improvement"
argument-hint: "[what happened]"
---

# /intervention

Arguments: $ARGUMENTS

The human had to step in manually. Record it so the harness can be improved later.

**Wrong command?** If the arguments are a requirement rather than a description of a step-in (an addendum or spec
file, "add …", "must …", new endpoints or rules), do nothing else: say it looks like a change request and that
`/change-request` is the command for it. Do not read code or start building.

Append to the end of `docs/harness/INTERVENTIONS.md` (under `## Entries`):

```
## <date time> — <short title>
- What the agent did:
- What I had to do / say:
- Root cause: missing rule | unclear rule | missing command step | missing check | tool limit
- Proposed harness fix: <exact rule/command/file and the line to add>
```

Fill it from the recent conversation and the human's words, ask the human only for what you can't infer, keep it
under 8 lines. Log only a step-in the human made or confirmed; never invent or backfill one.
Do NOT change the harness files now — just log. Do not commit. Review flag: 🟢 GLANCE AND APPROVE. End with the "Ready to commit" block, suggested message `chore: log intervention`.
