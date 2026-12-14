# Tashil ERP — instructions for coding agents

Offline-first inventory + POS for SUNMI V3 (Android 13 Go, 58mm thermal
printer, camera barcode). Flutter + Drift + Riverpod on the device, Firebase
(Auth, Firestore, Cloud Functions) in the cloud, Angular Material M3 admin.

You (the agent, Antigravity) implement the roadmap one step at a time. The plan is in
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
    Western digits everywhere.
14. Prefer Google/Firebase tools when they fit (ML Kit, Crashlytics,
    Analytics, Remote Config, App Check, BigQuery).

## Repository layout (target)
```
lib/                 Flutter app (feature-first, Clean Architecture)
  core/              database, design, money, ids, auth, sync, printing
  features/<name>/   data/ domain/ presentation/
test/                Flutter tests (mirror lib/)
functions/           Cloud Functions, TypeScript (Node 22), src/ + test/
firestore.rules      Security Rules; tests in functions/test/rules/
firebase.json        Emulator config (auth, firestore, functions)
admin/               Angular admin (Angular Material M3)
shared/test-vectors/ JSON vectors shared by Dart and TS tests
docs/                decisions, database docs, design system, plan
```

## Workflow for every ticket
The full handshake is in **`docs/plan/review-protocol.md`** — read it first.
You are **Antigravity**: you build, and you merge your own PR once it is
approved. **Grok Bot** reviews. Everything is tracked on the Linear ticket
(team TAS2, Linear MCP server) and the GitHub PR. You are woken by push
(Linear → Cloudflare relay → the Mac); **never poll Linear or any file** for
new work or verdicts.

1. **Get the work.** Either a Linear comment that starts with
   `TASK FOR ANTIGRAVITY:` (do what the text after it says; it can list
   several tickets to do in order), or the next unblocked `Roadmap` ticket
   (`next-step` skill). Read the ticket, its sub-issues and comments, the
   step file and the source docs it lists.
2. Move the ticket to **In Progress**. Branch from latest `main`:
   `step/<NN>-<slug>` for roadmap steps, `<type>/<slug>` for any other
   ticket. Small commits: `type(scope): summary (Refs TAS2-NN)`. There is
   **no plan-approval gate**: build directly. If a step needs a decision that
   is not written anywhere, ask the owner (Egyptian Arabic) and record the
   answer in `docs/decisions.md` in the same PR.
3. Write tests with the code and run the checks below until green. Never
   skip, delete or weaken a test to go green. Never edit generated
   `*.g.dart` by hand.
4. Open one PR per step (or per sub-issue if the step file splits it). PR
   title ends with the issue id; body contains **`Refs TAS2-NN`** (never
   `Fixes`, `Closes` or `Resolves`), what changed, how it was tested,
   screenshots for UI, and anything left for later. Update
   `docs/plan/STATUS.md` in the PR.
5. Comment **`READY FOR REVIEW`** on the ticket (PR link, head SHA, what you
   ran) and move the ticket to **Needs Review**. Then stop work on that
   ticket. (GitHub's integration may also set In Review; that is fine.)
6. Grok Bot reviews the head commit and answers on the ticket (see the
   Review gate). Then:
   - **`REVIEW: CHANGES`** and the ticket is moved to **In Progress** → you
     are woken with the findings. Fix every point on the same branch (the
     `address-review` skill), push, comment `READY FOR REVIEW` with the new
     head SHA and move the ticket back to **Needs Review**.
   - **`REVIEW: APPROVED`** and the ticket is moved to **Reviewed** → merge
     your PR **only if** the approved SHA is still the PR head and CI is
     green (the required `ci-ok` check once it exists; until then every
     check green). Then move the ticket to **Done** with a comment linking
     the merge commit. Only after that start the next ticket.

## Review gate (mandatory)
- The only reviewer is **Grok Bot**. Its verdict is a Linear comment whose
  first line is `REVIEW: APPROVED` or `REVIEW: CHANGES`, naming the head
  SHA it reviewed, in English, signed `— Grok Bot (Tashil ERP Review)`.
  All Linear comments appear under the owner's account, so **you never
  write a comment that starts with `REVIEW:`** (or the old `PLAN:` /
  `GROK:`), in Linear or on GitHub, and never edit or delete one.
- A verdict covers only the commit it names. A push after approval needs a
  new `READY FOR REVIEW` and a new verdict.
- You may move a ticket only to **In Progress** (when you start or when you
  pick up requested changes), **Needs Review** (when ready) and **Done**
  (after your merge). Never move it to **Reviewed**, Canceled or Backlog.
  Never change assignee, priority, project or relations, never touch another
  team, never remove another agent's labels.
- Never approve your own PR and never merge a PR whose ticket is not
  **Reviewed** with a `REVIEW: APPROVED` for the current head SHA.
- A step is not done until the PR is merged, even if CI is green.
- Only the owner and Grok Bot write `TASK FOR ANTIGRAVITY:` comments; you
  do not.
- The old GitHub Actions `Grok plan review` and `Grok review`
  (`.github/workflows/grok-*.yml`, `.github/scripts/`) are legacy and are
  not part of this loop; their `GROK:` comments are not verdicts. Never
  edit those files unless a ticket explicitly asks.
- If a ticket sits in **Needs Review** for more than 60 minutes with no
  `REVIEW:` comment, tell the owner in Egyptian Arabic. Do not poll and do
  not proceed on your own.

## Checks before pushing
Run everything on the owner's **Mac** (Android emulator, Xcode tools, Firebase
emulators). Do **not** use the Zeiad Windows laptop for tests. GitHub Actions
runs the same commands on Linux as the PR gate. No Firebase Test Lab.

Flutter (repo root):
```
dart run build_runner build --delete-conflicting-outputs
dart format lib test
flutter analyze
flutter test
```
Static analysis is `very_good_analysis` on the **whole project** (`lib/`,
`test/`, `tool/`); it is being adopted in TAS2-90, until it merges
`flutter_lints` applies. Golden images (alchemist) are generated and updated
on the Mac only; never update goldens just to make a test pass, and show
before/after images in the PR.

Functions (`functions/`): `npm run lint && npm run build && npm test`
(rules + callable tests run with `firebase emulators:exec` on the Mac).
Admin (`admin/`): `npm run lint && npm test -- --watch=false && npm run build`.
CI must be green on the PR.

## Things you must ask before doing
- Creating Firebase projects, enabling billing, changing IAM, deploying to
  any real Firebase project (dev or prod). Firebase Console setup and billing
  are done by Grok Bot, never by you.
- Adding a paid service or a package with a non-permissive license.
- Changing anything in `docs/decisions.md` or `core-schema.md` that is
  marked locked.
- Creating or moving Linear issues outside the "Tashil ERP" (TAS2) team.
- Merging a PR that is not **Reviewed** with a matching `REVIEW: APPROVED`,
  force-pushing, deleting branches, rewriting history on `main`.
- Anything in Linear beyond comments and the state moves allowed in the
  Review gate.
