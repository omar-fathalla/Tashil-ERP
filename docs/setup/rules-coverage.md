# Firestore Security Rules Coverage — Tashil ERP

> Reference: `TAS2-94` (Test Phase 1).  
> Collects and uploads the Firestore Emulator's security-rules coverage report (**HTML**, **JSON**, **LCOV**, and a **Markdown summary**) on every `functions` CI run. **Report-only** for now (no coverage threshold gate).

## Running Locally on the Mac

Prerequisites: **Node 24** (`>=24.12`), **Java 21 (JDK)**, and **Firebase CLI** (`firebase-tools@15.39.0`). See [`docs/setup/toolchain.md`](./toolchain.md) and [`docs/setup/firebase.md`](./firebase.md).

From the repository root (exact command used in CI):

```bash
npm --prefix functions run build
firebase emulators:exec --project tashil-erp-dev --only auth,firestore,functions \
  "npm --prefix functions run test:with-rules-coverage"
```

Or from inside `functions/`:

```bash
npm run build
npm run test:emulators:rules-coverage
```

> **Tip (Mac port conflict on `8080`):** If another local process is already listening on `127.0.0.1:8080`, pass a temporary emulator config with `-c <file>` overriding `emulators.firestore.port` (do not commit the temporary file). The rules tests and coverage script both read `FIRESTORE_EMULATOR_HOST` automatically.

### Generated Report Files (git-ignored)

All files are written to `functions/coverage/rules/` (ignored by `functions/.gitignore` and excluded from Firebase deploy by `firebase.json`):

| File | Format | Purpose |
|---|---|---|
| `firestore-rules-coverage.html` | HTML | Interactive color-coded view of `firestore.rules` from the Firestore Emulator (`:ruleCoverage.html`). Open directly in Chrome/Safari (`open functions/coverage/rules/firestore-rules-coverage.html`). |
| `firestore-rules-coverage.lcov` | LCOV | Line-level hit counts (`SF:firestore.rules`) compatible with IDE coverage plugins and CI coverage viewers. |
| `firestore-rules-summary.json` | JSON | Compact machine-readable summary of every tracked expression (`line`, `matchPath`, `allowOp`, `total`, `trueCount`, `falseCount`). |
| `summary.md` | Markdown | Summary table of hit vs. never-hit `allow` statements, one-sided (`true`-only or `false`-only) `allow read` rules, and unhit helpers (also printed to stdout and appended to the GitHub Actions Job Summary). |

## How It Works

1. `functions/scripts/run_with_rules_coverage.mjs` preloads `firestore.rules` **once** via `PUT http://$FIRESTORE_EMULATOR_HOST/emulator/v1/projects/$GCLOUD_PROJECT:securityRules` so coverage counters start at zero.
2. It runs Vitest with `FIRESTORE_RULES_PRELOADED=1`. Both `functions/test/rules/security_rules.test.ts` and `functions/test/rules/tenancy_matrix.test.ts` honor this flag and skip re-uploading `firestore.rules` in `beforeAll` — otherwise the second suite would reset the emulator's coverage counters and erase the first suite's hits. (When running a single rules test file directly via `vitest run`, the flag is unset and the file still loads `firestore.rules` on its own.)
3. After Vitest completes (whether tests pass or fail), the script fetches `:ruleCoverage` and `:ruleCoverage.html` before the emulator exits, writes all four files, and exits with Vitest's exact exit code.

## Reading the Report

- **HTML report (`firestore-rules-coverage.html`):**
  - Open it locally with `open functions/coverage/rules/firestore-rules-coverage.html`, or download the **`firestore-rules-coverage`** artifact from any GitHub Actions `CI` run (retained for 14 days).
  - Hover over any underlined expression in `firestore.rules` to inspect how many times it evaluated to `true`, `false`, or `error`.
  - Uncovered sub-expressions (0 evaluations) stand out immediately — use them to spot missing deny/allow cases in `functions/test/rules/tenancy_matrix.test.ts` or `security_rules.test.ts`.
- **Constant `allow ...: if false;` statements:**
  - The Firestore Emulator's `:ruleCoverage` endpoint tracks **dynamic `allow` expressions** and **helper function expressions**, and omits constant-literal `allow write: if false;` / `allow read, write: if false;` statements from its AST report. Client write denials are instead enforced explicitly by the universal write-denial sweep in `functions/test/rules/tenancy_matrix.test.ts` and `security_rules.test.ts`.
- **One-sided `allow read` table in `summary.md`:**
  - Even if an `allow read` statement is hit, `summary.md` flags any rule that only ever returned `true` (0 denials) or only `false` (0 grants), which helps tighten negative test coverage.
