# Tashil ERP — build plan for the coding agent

This folder turns the Linear roadmap (team **Tashil ERP / TAS2**, issues
labelled `Roadmap`) into steps an agent can run one at a time. Each step file
has: Linear issue, dependencies, goal, scope, files, ordered tasks,
acceptance criteria, tests, and human checkpoints.

Run steps with the `next-step` skill, or from a Linear comment starting `TASK FOR ANTIGRAVITY:`. Track progress in [`STATUS.md`](STATUS.md).

## Where the repo stands (2026-12-13)
- `main` has only `README.md`.
- PR #1 `feat/core-database` (open): Flutter scaffold, CI, first Drift schema
  and transactional services. Its schema is **older** than
  `core-schema.md` (int ids + `localUuid`, `currentStock`, real quantities);
  step 04 replaces it.
- PR #2 (closed, not merged) branch `claude/project-thread-fcg6zn`: M3 design
  system, playground, `CLAUDE.md`, `docs/design-system.md`, `docs/m3-catalog.md`,
  Cairo font. Built on top of PR #1.
- PR #3 `claude/project-thread-jps6ax` (open): multi-tenant plan, sync strategy, DBML.
- PR #4 (closed, not merged) branch `claude/project-thread-z3n1xb`: final
  `core-schema.md` + `docs/decisions.md`, stacked on PR #3.

Step 00 lands all of this on `main` so every later step starts from one base.

## Order
| # | Step | Linear | Depends on | Area |
|---|---|---|---|---|
| 00 | [Land foundations on main](steps/00-land-foundations.md) | TAS2-55, TAS2-74 | — | repo, docs |
| 02 | [Infrastructure: Firebase dev/prod, emulators, CI](steps/02-infrastructure.md) | TAS2-56, TAS2-75 | 00 | infra |
| 03 | [Core: company, roles, claims, Rules, device activation](steps/03-core-tenancy.md) | TAS2-57, TAS2-77 | 02 | functions, rules, app |
| 04 | [Device database (Drift) on the final schema](steps/04-device-database.md) | TAS2-58 | 03 | app |
| 04b | [Spike: Arabic thermal printing on SUNMI V3](steps/04b-printing-spike.md) | TAS2-59 | 02 | app, hardware |
| 05 | [Sync engine: push, pull, cursor, projector](steps/05-sync-engine.md) | TAS2-60, TAS2-78 | 04 | app, functions |
| 06 | [Sync field test on categories and units](steps/06-sync-field-test.md) | TAS2-61 | 05 | app, QA |
| 07 | [Products](steps/07-products.md) | TAS2-62 | 06 | app, functions |
| 07b | [Mini admin panel](steps/07b-mini-admin.md) | TAS2-63, TAS2-79 | 07 | admin |
| 08 | [Customers and suppliers (tables + screens)](steps/08-customers-suppliers.md) | TAS2-64 | 07 | app, functions |
| 09 | [Inventory](steps/09-inventory.md) | TAS2-65 | 08 | app, functions |
| 10 | [Receiving](steps/10-receiving.md) | TAS2-66 | 09 | app, functions |
| 11 | [POS + shifts + printing](steps/11-pos-shifts.md) | TAS2-67 | 10, 04b | app, functions |
| 12 | [Simple daily report (end-to-end check)](steps/12-daily-report.md) | TAS2-68 | 11 | functions, app |
| 13 | [Credit and vouchers](steps/13-credit.md) | TAS2-69 | 12 | app, functions |
| 14 | [Expenses](steps/14-expenses.md) | TAS2-70 | 13 | app, functions |
| 15 | [Full reports + BigQuery](steps/15-reports-bigquery.md) | TAS2-71, TAS2-80 | 14 | functions, infra |
| 16 | [Full admin panel](steps/16-full-admin.md) | TAS2-73 | 15, 07b | admin |
| 17 | [ETA e-receipt](steps/17-eta.md) | TAS2-72 | 16 | functions, app |

Step 01 (TAS2-55, decisions) is folded into step 00. 04b and 07b can run in
parallel with the step next to them.

## How each step is done
- One branch `step/<NN>-<slug>` from `main`, one PR (bigger steps list
  their sub-PRs), PR body has `Refs TAS2-NN` (never a closing keyword).
- **Review gate** (full text: [`review-protocol.md`](review-protocol.md)):
  Antigravity builds without a plan-approval gate, opens the PR
  (`Refs TAS2-NN`), comments `READY FOR REVIEW` and moves the ticket to
  Needs Review. Grok Bot reviews and comments `REVIEW: APPROVED` or
  `REVIEW: CHANGES` and moves the ticket to Reviewed or In Progress.
  Antigravity merges after Reviewed and green CI, then moves the ticket to
  Done. Nobody polls: agents are woken by the Linear relay.
- `Checkpoint:` lines in a step file are where the agent stops and waits for
  the owner (decision, real device test, Firebase console action done by Grok Bot).

## Definition of done (every step)
- Grok Bot's `REVIEW: APPROVED` on the head commit, the ticket Reviewed, CI green, and the PR merged.
- All acceptance criteria checked, all checks in the `verify` skill green in CI.
- New tables follow core-schema §1.6; new money/qty fields are int.
- New screens follow the M3 rules, work RTL at 360 dp width, have screenshots.
- Docs updated where behaviour changed (`docs/decisions.md` for new decisions).
- `STATUS.md` updated.
