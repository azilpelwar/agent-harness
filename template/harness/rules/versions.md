# Versions — pick current, verify, record

Version numbers you remember are out of date. A build that starts on an old major carries an upgrade debt from day
one (and Dependabot opens a PR for it within a month). Pick versions once, at plan time, from a live lookup.

## When
- `/spec-to-plan` picks every version and writes the **Versions** table in `docs/PLAN.md`.
- `/scaffold`, `/slice` and `/deps` install what that table says. A new runtime, framework or tool added later gets a
  row (picked the same way) before it is installed.

## How to pick
- **Runtimes with an LTS line** (Node.js, Java, Ubuntu base images, ...): the current **Active LTS** major. Not a
  Maintenance LTS, not the newest "Current" release. Node.js: even majors only, and only after they enter LTS
  (October); odd majors never reach LTS.
- **Databases and services** (PostgreSQL, Redis, nginx, ...): the newest major with a GA release that its official
  Docker image tags (`postgres:<major>-alpine`).
- **Frameworks, libraries and tools**: the newest stable major (`npm view <pkg> version`, which is the `latest`
  dist-tag).
- **Never**: pre-release (`alpha`, `beta`, `rc`, `canary`, `next`, `nightly`, `0.0.0-*`), a release marked
  end-of-life, or a major that a package you also pick does not support yet (check `peerDependencies` and
  `engines`). When a peer blocks the newest major, take the newest one that fits and say which peer blocked it.
- **Harness-provided files** (design kit, Tailwind preset, lint/test config) name the majors they were tested with.
  Use the newest major they support; a newer one waits for a harness update (`/deps` step 4).
- `@types/node` follows the Node.js major you run, not the newest one.

## Verify, don't recall
Every row comes from a lookup made in this step, never from memory or from the numbers in AGENTS.md (those are the
floor the harness was last tested on):
- npm packages: `npm view <pkg> version` (and `npm view <pkg> peerDependencies engines` for the checks above).
- Node.js: `https://nodejs.org/dist/index.json` (newest entry whose `lts` is not `false`) or
  `https://github.com/nodejs/Release/blob/main/schedule.json`.
- Docker images: the image's Docker Hub tags page. Other runtimes: the project's official release or EOL page
  (`endoflife.date` is fine as a cross-check).
No network: say so in the reply, use the AGENTS.md numbers, and mark each row `unverified` so the human checks it.

## Record
`docs/PLAN.md` gets a **Versions** table, one row per runtime, database, framework and tool the build installs:

| Component | Version | Channel | Source checked | Date |
|---|---|---|---|---|
| Node.js | 26 | Active LTS | nodejs.org/dist/index.json | 2026-12-07 |
| PostgreSQL | 18 | stable | hub.docker.com/_/postgres | 2026-12-07 |
| fastify | 5.x | latest | `npm view fastify version` | 2026-12-07 |

(Example values only.) `rule-checks.sh` enforces three parts of this file in `make check`: `node-pinned` (.nvmrc,
`engines.node` and Dockerfile majors agree), `no-prerelease`, and `deps-recorded` (every direct dependency has a
Versions row or a DECISIONS.md reason). Pin the runtime majors where the build reads them: `.nvmrc` (CI uses `node-version-file`),
`engines` in `package.json`, and the `FROM` / `image:` tags in Dockerfiles and compose files. Packages get `^` ranges
on the chosen major. Any row that is not the newest stable or LTS gets one line saying why (peer, harness file, spec).
