# Step 00 · Land the foundations on main

- **Linear:** TAS2-55 (step 01, decisions), TAS2-74 (decisions.md). PR #1 sub-issues TAS2-1, 2, 3, 14, 15, 18, 21.
- **Depends on:** nothing.
- **Checkpoint:** the owner merges each PR in order. The agent prepares, never merges.

## Goal
`main` contains the Flutter scaffold + CI, the M3 design system, and all
database/decision docs, so every later step branches from one base.

## Tasks (in order)
1. **PR #3 (docs: multi-tenant plan)** — check it still has no conflicts with
   `main`; if it does, merge `main` into its branch. Ask the owner to merge it.
2. **Core schema + decisions** (was PR #4, closed): after #3 is merged, create
   `step/00-core-schema` from `main`, bring the files from branch
   `claude/project-thread-z3n1xb` (`git checkout origin/claude/project-thread-z3n1xb -- docs/ README.md`),
   review the diff is only those docs, open a PR `docs: core shared schema and locked decisions (TAS2-55)`
   with `Refs TAS2-74, TAS2-55`.
3. **PR #1 (Flutter scaffold)** — update its branch from `main`, run the
   `verify` skill, fix anything red (Flutter SDK may have moved). Do **not**
   rework its Drift schema here; step 04 replaces it. Add to the PR body:
   "Drift schema is superseded by core-schema.md; rewritten in TAS2-58."
   Ask the owner to merge.
4. **Design system** (was PR #2, closed): after #1 is merged, create
   `step/00-design-system` from `main` and bring the design-system commits from
   `claude/project-thread-fcg6zn` (cherry-pick the commits after PR #1's
   commit `74e2753`, or checkout the paths `lib/core/design/`,
   `lib/features/playground/`, `lib/main_playground.dart`, `assets/fonts/`,
   `test/design/`, `docs/design-system.md`, `docs/m3-catalog.md`,
   `docs/design/`, `.github/workflows/playground-pages.yml`, `CLAUDE.md`,
   `pubspec.yaml` font/asset entries). Cross-check against the newer copy in
   the owner's `~/Development/tools/m3-kit` if present; prefer the newer file.
   The newest copy is also in the repo at `reference/m3-kit/` (adds
   `docs/tashil-design-system-guide.md` and `docs/catalog/tashil-m3-catalog.html`);
   copy those too, then delete `reference/m3-kit/` in the same PR and update
   the design rows in `docs/README.md` to the new paths.
   PR `feat(ui): Material 3 design system and playground (TAS2-52)`.
5. **Agent files**: `AGENTS.md`, `.agents/`, `docs/plan/` come from Claude's PR
   "agent rules and build plan"; make sure it is merged (owner merges).
6. Update `README.md` "Database rules" to point to `docs/database/core-schema.md`
   (if the core-schema PR did not already).

## Acceptance criteria
- [ ] `main` has: Flutter app that builds, CI workflow, `lib/core/design/`,
      playground, `docs/decisions.md`, `docs/database/{core-schema,sync-strategy,multi-tenant-plan}.md`,
      `docs/database/tashil-erp.dbml`, `docs/design-system.md`, `docs/m3-catalog.md`,
      `AGENTS.md`, `.agents/`, `docs/plan/`.
- [ ] CI green on `main`.
- [ ] `flutter run -t lib/main_playground.dart` opens the playground.
- [ ] TAS2-55 can be closed (decisions locked, PRs merged).

## Tests
Existing tests from PR #1 and `test/design/` all pass on `main`.
