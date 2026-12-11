# Harness Makefile — targets assume the app was created with /scaffold.
# Ports and the health route live in harness.env; the scripts read it (scripts/harness-env.sh).
# Per-phase durations of every make check: .harness/timings.log
# Slow checks (make mutation, make workload, make backup-drill) run at /release and when the human asks, never in a
# step's gate. make check runs the static rule and ops checks, and a short workload run in full scope only.
.PHONY: mutation workload backup-drill rules eval up down logs db test lint typecheck check e2e visual e2e-docker redteam attack deps load fresh-clone spec-audit auto auto-status

# Local work always uses the same compose files, so `make db` and `make up` never disagree and recreate each other's
# containers. docker-compose.dev.yml only publishes Postgres on 127.0.0.1:DB_DEV_PORT for tests. A fresh clone
# (`docker compose up`, `make fresh-clone`) uses the base file alone.
# Capabilities from harness.env (CAP_DB=none: no Postgres, so targets that need it skip `make db`).
CAP_DB := $(shell bash -c '. ./scripts/harness-env.sh >/dev/null 2>&1; echo $$CAP_DB')
DB_DEP := $(if $(filter none,$(CAP_DB)),,db)

COMPOSE := docker compose -f docker-compose.yml $(if $(wildcard docker-compose.dev.yml),-f docker-compose.dev.yml)

up:            ## start app + db (dev: base + dev override)
	$(COMPOSE) up --build

down:          ## stop and remove volumes
	$(COMPOSE) down -v

logs:
	$(COMPOSE) logs -f app

db:            ## start only Postgres, published on 127.0.0.1:DB_DEV_PORT for local tests (no-op when CAP_DB=none)
	@if [ "$(CAP_DB)" = "none" ]; then echo "CAP_DB=none: no database"; else $(COMPOSE) up -d --wait db; fi

test: $(DB_DEP)
	npm test

lint:
	npm run lint

typecheck:
	npm run typecheck

check: $(DB_DEP)      ## lint + typecheck + format + tests — the definition of done (FORCE=1: ignore the pass cache)
	./scripts/check.sh

e2e: $(DB_DEP)       ## UI only: Playwright end-to-end + axe (starts fresh API and web servers on E2E_*_PORT itself)
	@[ -f web/package.json ] || { echo "No web/ — this project has no UI."; exit 0; }
	./scripts/e2e-ports.sh
	npm --prefix web run e2e

# Pinned Playwright image (docker-compose.e2e.yml, the one CI uses). Pixel baselines are made and checked only there.
E2E_COMPOSE := docker compose -f docker-compose.e2e.yml

visual:        ## UI only: pixel-baseline specs (web/e2e/visual) in the pinned image; UPDATE=1 rewrites baselines. Milestones only
	@if [ ! -f docker-compose.e2e.yml ] || [ ! -d web/e2e/visual ]; then echo "No visual specs (only when SPEC.md asks for pixel baselines)."; \
	else $(E2E_COMPOSE) run --rm e2e --project=visual $(if $(UPDATE),--update-snapshots); \
	  status=$$?; $(E2E_COMPOSE) down >/dev/null 2>&1; exit $$status; fi

e2e-docker:    ## UI only: functional e2e in the pinned image, as CI runs it (ARGS="--shard=1/3" or a spec path)
	@if [ ! -f docker-compose.e2e.yml ]; then echo "No docker-compose.e2e.yml (UI projects only; /scaffold copies it)."; \
	else $(E2E_COMPOSE) run --rm e2e --project=chromium $(ARGS); \
	  status=$$?; $(E2E_COMPOSE) down >/dev/null 2>&1; exit $$status; fi

attack:        ## isolated attacker (spec + running app only) writes new probes into redteam/; AREA=<area> (make up first)
	./scripts/attack-sandbox.sh start $(or $(AREA),all) && ./scripts/attack-sandbox.sh wait && ./scripts/attack-sandbox.sh collect

deps:          ## dependency report: outdated packages and audit findings (API and web); /deps acts on it
	-npm outdated
	-npm audit --omit=dev
	@[ ! -f web/package.json ] || { npm --prefix web outdated; npm --prefix web audit --omit=dev; true; }

redteam:       ## black-box attacks on the running app (written by /redteam; make up first)
	@[ -x redteam/run.sh ] || { echo "No redteam/run.sh yet: run /redteam in Claude Code first."; exit 1; }
	./redteam/run.sh

load:          ## k6 benchmark on an isolated, freshly seeded stack (own compose project + volume); LADDER=1 adds the capacity ladder (load/bench.sh)
	./load/bench.sh

eval:          ## LLM products only: run the live eval sets in test/evals/ (never part of make check)
	@npm run -s eval 2>/dev/null || echo "No eval script: only products with CAP_LLM=yes have evals (harness/rules/llm.md)."

mutation: $(DB_DEP)      ## mutation testing (StrykerJS) on modules of 🔴 story cards; fails on unexplained survivors; /release only (10–40 min)
	./scripts/mutation.sh

workload: $(DB_DEP)      ## random workload: WORKLOAD_STEPS seeded actions, then load/verify.sql (WORKLOAD_SEED=<n> replays); /release
	@if [ ! -f test/workload/workload.test.ts ]; then echo "No test/workload/ (needs CAP_API=yes and CAP_DB=postgres; /scaffold adds it)."; \
	else WORKLOAD=1 npx vitest run test/workload/workload.test.ts; fi

backup-drill: $(DB_DEP)  ## CAP_DEPLOY=yes: back up the test database, restore into a scratch one, compare counts, run load/verify.sql
	./scripts/backup-drill.sh

rules:         ## the rule checks alone (also inside make check); --list in scripts/rule-checks.sh names them
	./scripts/rule-checks.sh

spec-audit:    ## spec vs delivered: coverage of every spec id, status per requirement, gaps (RELEASE=1: fail on unaccepted gaps)
	./scripts/spec-audit.sh $(if $(RELEASE),--release)

fresh-clone:   ## prove a fresh clone starts with only `docker compose up`, within BOOT_TIMEOUT
	./scripts/fresh-clone-check.sh

auto:          ## auto mode, headless: preflight, then every step with claude -p (scripts/autopilot.sh; rerun to resume)
	./scripts/autopilot.sh

auto-status:   ## auto mode progress, open blockers, estimated spend
	./scripts/autopilot.sh status

# Project-specific targets (data pipelines, approvals, a `spec-check` data-coverage checker, ...) go in Makefile.local,
# which is not a harness file: agents may edit it, and harness updates never overwrite it.
-include Makefile.local
