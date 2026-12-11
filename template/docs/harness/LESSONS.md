# Lessons for the harness

Proposals for the harness template, written by `/redteam` and `/release`. For every finding of that run, the agent
answers one question: **would a harness rule or check have prevented this?** If yes, it writes the rule text or the
check here, with the harness file it belongs in. If no (a one-off product bug the harness could not know about), it
says why in one line.

This project's copy never edits its own `harness/`, `.claude/`, `AGENTS.md` or `scripts/` to apply a proposal. The
human ports accepted proposals into the template repository (README "Porting lessons into the template"), then
marks the row `[ported <harness version>]` or `[declined: <why>]`. The next `install.sh` upgrade brings them back.

`scripts/lessons-check.sh --release` (run by `/release`) fails until an entry covers the current code.

## Entries

<!-- One section per run, newest last:

## 2026-01-31 · release at 1a2b3c4
| Finding | Prevented by the harness? | Proposed rule text or check | Harness file |
|---|---|---|---|
| Oversell under parallel holds on one event | yes: a check | `make workload` action mixing hold and cancel on one event; workload default 20% parallel was too low for 2 seats | harness/rules/testing.md |
| Typo in a product email | no: product copy, nothing generic to check | — | — |

A run with no findings still gets its heading and the line `No findings.` -->
