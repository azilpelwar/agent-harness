---
description: Checklist before deleting, renaming or moving a file, export, script, dependency or obsolete harness file
alwaysApply: false
---

# Cleanup

A file can look unused and still be loaded. Before you delete, rename or move one (including an obsolete harness file
that `install.sh` reported), check each item below and list what you found in your reply. Anything you are unsure of:
keep it and say so.

- [ ] **Imports.** Search the whole repo for the path and the module name, with and without extension and with
      relative forms (`grep -rn "<name>"`, not only your editor's "find references"). Include re-exports (`index.ts`),
      type-only imports and `@`-imports in `CLAUDE.md` / `AGENTS.md`.
- [ ] **Dynamic entry points.** Things that load it by string or convention: route and plugin registries, `import()`
      with computed paths, glob loaders, `package.json` `bin` / `main` / `exports` / `scripts`, Makefile targets,
      hooks and commands named in `.claude/settings.json`, slash commands and agents referenced by other commands,
      cron or worker entry points, Docker `CMD` / `ENTRYPOINT`.
- [ ] **CI.** Workflows under `.github/workflows/` (paths, `working-directory`, cache keys, matrix entries, path
      filters) and any script CI calls.
- [ ] **Build inputs.** Dockerfile `COPY`, `.dockerignore`, `tsconfig` `include` / `paths`, bundler config, Tailwind
      `content` globs, lint ignore lists, `.gitignore` exceptions. A removed file a build copies breaks the build only
      on a fresh clone: run `scripts/fresh-clone-check.sh` when one is in play.
- [ ] **Test oracles.** Golden files, snapshots, pixel baselines, fixtures, seed data, recorded LLM responses and eval
      sets that encode the file's output. Deleting the code without them leaves stale passes; deleting them to make
      a test pass is never allowed (`harness/rules/testing.md`).

Then run the checks sized to the change (`make check`). Delete in its own step, never mixed into a feature change,
and never delete a harness file or anything the human owns without saying which and why in the "Ready to commit"
block.
