# Tashil ERP — instructions for coding agents

Offline-first inventory + POS for SUNMI V3 (Android 13 Go, 58mm thermal
printer, camera barcode). Flutter + Drift + Riverpod on the device, Firebase
(Auth, Firestore, Cloud Functions) in the cloud, Angular Material M3 admin.

You (the agent) implement the roadmap one step at a time. The plan is in
`docs/plan/` — start with `docs/plan/README.md`. Use the `next-step` skill
(`/next-step`) to pick and run the next step.

## Language
- Code, comments, commits, PR titles and descriptions: **English**.
- UI strings: **Arabic first** (RTL), with English as the second locale.
- When you write a message for the product owner (summary, question,
  walkthrough), write it in **Egyptian Arabic**.

## Sources of truth (read before touching the area)
| Topic | File |
|---|---|
| Locked decisions | `docs/decisions.md` |
| Shared schema, ids, money, rounding, Drift tables, outbox | `docs/database/core-schema.md` (wins over every other doc for shared tables) |
| Sync protocol (push, pull, hash, poison, projector) | `docs/database/sync-strategy.md` |
| Firestore layout, claims, Security Rules, modules | `docs/database/multi-tenant-plan.md`, `docs/database/tashil-erp.dbml` |
| UI rules, tokens, components | `docs/design-system.md`, `docs/m3-catalog.md`, `lib/core/design/` |
| What to build now | `docs/plan/steps/*.md` |
| Map of every doc, branch and reference file | `docs/README.md` |
| Historical Drive docs (not binding) | `docs/reference/` |

If two sources disagree, stop and ask; do not pick one silently. If a step
needs a decision that is not written anywhere, ask the owner and record the
answer in `docs/decisions.md` in the same PR.

## Non-negotiable rules
1. **Money** is `int` piastres everywhere (Dart, TS, Firestore, SQLite).
   Never `double` for money. 12.50 EGP = `1250`.
2. **Quantities** are `int` thousandths of the unit (`quantityMilli`).
   **Rates** are basis points (14% = `1400`).
3. **Rounding** follows core-schema §1.4 exactly (line level, half away from
   zero, totals = sum of lines). One implementation per language:
   `lib/core/money/` and `functions/src/core/money.ts`, both tested against
   `shared/test-vectors/money.json`.
4. **Ids** are ULIDs minted once (monotonic factory). No autoincrement ids,
   no Firestore auto-ids.
5. **Time**: Drift stores `INTEGER` epoch ms UTC. Business day = `yyyyMMdd`
   in `Africa/Cairo` computed from `deviceTime`.
6. **Three data kinds only** (core-schema §1.6): reference (pulled, revision
   wins, tombstones), documents (created once, immutable, pushed via outbox),
   projections (written by Cloud Functions only). Every new table is one of
   them.
7. **Documents are never updated after commit.** Cancel/return/close = a new
   document. Drafts never sync.
8. **Stock** changes only through documents. On the device: document +
   `local_stock_movements` + one `sync_outbox` row in **one Drift
   transaction**. In the cloud: only the projector writes `stockMovements` /
   `stockLevels`. No stock column on products.
9. **Clients never write Firestore directly.** Writes go through callables
   (`syncPush`, `upsertMaster`, `createCompany`, `activateDevice`, …).
   Security Rules are read-only for clients and scoped by claims.
10. **Commit, then print.** A failed print never loses or duplicates a sale.
11. **Snapshots**: every printed name/price/cost/VAT is copied onto the line.
12. **Secrets never enter the repo** (it is public): no
    `google-services.json`, `GoogleService-Info.plist`, service-account
    JSON, keystores, `.env`, ETA keys. Use `.gitignore`, GitHub Secrets,
    Secret Manager. Before every commit run `git status` and check.
13. **UI is Material Design 3**: Flutter imports `package:material_ui/material_ui.dart`
    and uses `lib/core/design/` tokens and widgets; Angular uses Angular
    Material M3 theme. No hard-coded colors, sizes or fonts. Font: Cairo.
    Western digits everywhere. **Button labels** (Flutter `FilledButton`,
    `ElevatedButton`, `OutlinedButton`, `TextButton`, `SegmentedButton`,
    `ButtonGroup`, `FloatingActionButton.extended`, dialog/SnackBar actions,
    and Angular `mat-button` variants) are **one or two words only** (Arabic
    and English), contain no newlines, and **never wrap to a second line**
    (`maxLines: 1`, `softWrap: false`, `overflow: TextOverflow.ellipsis` in
    Flutter; `white-space: nowrap` in Angular).
14. Prefer Google/Firebase tools when they fit (ML Kit, Crashlytics,
    Analytics, Remote Config, App Check, BigQuery).

## Repository layout (target)
```
lib/                 Flutter app (feature-first, Clean Architecture)
  core/              database, design, money, ids, auth, sync, printing
  features/<name>/   data/ domain/ presentation/
test/                Flutter tests (mirror lib/)
functions/           Cloud Functions, TypeScript (Node 24), src/ + test/
firestore.rules      Security Rules; tests in functions/test/rules/
firebase.json        Emulator config (auth, firestore, functions)
admin/               Angular admin (Angular Material M3)
shared/test-vectors/ JSON vectors shared by Dart and TS tests
docs/                decisions, database docs, design system, plan
```

## Workflow for every step
The full handshake is in **`docs/plan/review-protocol.md`** — read it first.
You talk to the reviewer (Claude) through the Linear ticket, using the
Linear MCP server. Claude checks TAS2 every hour (and on demand).

1. Pick the next unblocked `Roadmap` ticket in team TAS2 (`next-step` skill).
   Read the ticket, its sub-issues, its comments, the step file and the
   source docs it lists.
2. Post your implementation plan as **one comment** on the ticket
   (`PLAN v1 for TAS2-NN …`, format in the protocol) and add the label
   **`Plan review`**. Then **stop and wait**.
3. **Do not write code until Claude's signed `PLAN: APPROVED` comment for
   your latest plan version is on the ticket.** On `PLAN: CHANGES`, post
   `PLAN v<n+1>` answering every point and wait again.
4. After approval: branch from latest `main`: `step/<NN>-<slug>`. Small
   commits: `type(scope): summary (Refs TAS2-NN)`.
5. Run the checks below until green. Never skip, delete or weaken a test to
   go green. Never edit generated `*.g.dart` by hand.
6. Open one PR per step (or per sub-issue if the step file splits it).
   PR title ends with the issue id; body contains **`Refs TAS2-NN`** (never
   `Fixes`, `Closes` or `Resolves`), what changed, how it was tested,
   screenshots for UI, and anything left for later. Update
   `docs/plan/STATUS.md` (state `in-review`, branch, PR link) in the PR.
7. Comment the PR link on the ticket and add the label **`Code review`**.
   Stop and follow the **Review gate** below.

## Review gate (mandatory)
- Reviewers: **Claude** and **Grok** (GitHub Actions `Grok plan review`
  and `Grok review`), on both the plan and the code. Only they write comments that start with
  `PLAN:`, `REVIEW:`, `GROK:` or contain `— SIGNED`. **You never write such
  a comment**, in Linear or on GitHub.
- In Linear you may only read, post plan/reply/status comments, and add the
  labels `Plan review` and `Code review`. **You never change a ticket's
  state**, assignee, priority, project or relations, never remove a
  reviewer's label, never touch another team. Only Claude moves tickets.
- **You never merge** and never approve your own PR.
- Never edit `.github/workflows/grok-*.yml` or anything in
  `.github/scripts/`.
- Code review verdicts arrive on the PR:
  - `REVIEW: CHANGES REQUESTED` or `GROK: CHANGES REQUESTED` → run the
    `address-review` skill on the same branch, then comment
    `READY FOR RE-REVIEW` on the ticket. Do not start the next step.
  - `REVIEW: APPROVED` **and** `GROK: APPROVED` on the head commit → the
    owner merges, then Claude moves the ticket to Done. Only after that may
    you start the next step.
- A step counts as not done until both approvals exist for the head commit
  and the PR is merged, even if CI is green.
- If no reviewer answers within 60 minutes of your label, tell the owner in
  Egyptian Arabic; never proceed on your own.

## Checks before pushing
Flutter (repo root):
```
dart run build_runner build --delete-conflicting-outputs
dart format lib test
flutter analyze
flutter test
```
Functions (`functions/`): `npm run lint && npm run build && npm test`
(rules + callable tests run with `firebase emulators:exec`).
Admin (`admin/`): `npm run lint && npm test -- --watch=false && npm run build`.
CI must be green on the PR.

## Things you must ask before doing
- Creating Firebase projects, enabling billing, changing IAM, deploying to
  any real Firebase project (dev or prod).
- Adding a paid service or a package with a non-permissive license.
- Changing anything in `docs/decisions.md` or `core-schema.md` that is
  marked locked.
- Creating or moving Linear issues outside the "Tashil ERP" (TAS2) team.
- Merging, force-pushing, deleting branches, rewriting history on `main`.
- Anything in Linear beyond the plan/reply comments and the two review
  labels (see Review gate).
