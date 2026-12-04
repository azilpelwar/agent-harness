---
description: "Handle a mid-build requirement: impact analysis, additive migration, tests, docs"
argument-hint: "<paste the new requirement>"
---

# /change-request

Arguments: $ARGUMENTS

A new requirement arrived mid-build. The requirement is in the arguments above; if empty, ask the human to paste it.

1. Save the requirement verbatim to `docs/CHANGE-REQUESTS.md` under a numbered heading (CR-1, CR-2...).
2. Impact analysis — reply before coding, keep it short:
   - Endpoints added/changed, tables/columns added, existing tests affected, backward-compatibility risk.
3. Implement:
   - Schema changes as a NEW migration only (additive: new tables/columns with defaults or nullable). Never edit old migrations.
   - Existing behaviour stays compatible unless the CR explicitly changes it.
   - Tests first for the new behaviour; update tests whose expectations the CR changes (say which and why).
4. The same change must update: docs/API.md, docs/ARCHITECTURE.md (if model changed), CHANGELOG.md entry
   referencing CR-n, docs/DECISIONS.md for any interpretation made.
5. `make check` green. Do not commit: end with the "Ready to commit" block, suggested message `feat: CR-n <summary>`.
