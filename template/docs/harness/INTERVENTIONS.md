# Manual interventions log

Every time the human had to step in, `/intervention` adds an entry at the end of this file.
After a run, turn each entry into a harness fix (rule line, command step, or check), then mark it `[fixed]`.

## Release check-ins

`/release` asks the human whether they stepped in manually and adds one line here only after they answer
(`- <YYYY-MM-DD> · release at <commit> · answer: no` or `answer: yes, <n> logged`). The agent never writes a line
or an entry on the human's behalf. `scripts/interventions-check.sh` blocks the release until a line covers the
current code.

## Entries
