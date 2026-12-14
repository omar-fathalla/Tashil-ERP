# Code Coverage Reports (Flutter & Functions) — Tashil ERP

> Reference: `TAS2-96` (Test Phase 2).  
> Collects line/statement coverage reports for both the Flutter app and Cloud Functions in GitHub Actions and uploads them as workflow artifacts. **Report-only** for now (no blocking coverage gate yet; diff-gate enforcement is tracked in `TAS2-97`).

## CI Artifacts (14-Day Retention)

| CI Job | Artifact Name | Contents |
|---|---|---|
| `flutter` | `flutter-coverage` | Filtered `coverage/lcov.info` (excludes `*.g.dart` and `*.freezed.dart`) + `coverage/summary.md` (per-folder breakdown printed in the job log and Job Summary). |
| `functions` | `functions-coverage` | Vitest V8 coverage under `functions/coverage/functions/` (`lcov.info`, interactive `index.html`, `coverage-summary.json`). |
| `functions` | `firestore-rules-coverage` | Firestore Security Rules coverage under `functions/coverage/rules/` (see [`docs/setup/rules-coverage.md`](./rules-coverage.md)). |

---

## Flutter Coverage (Mac Local Run)

1. Run non-golden tests with coverage enabled (same command as CI):
   ```bash
   flutter test --exclude-tags golden --coverage
   ```
2. Strip generated files (`*.g.dart`, `*.freezed.dart`) from `coverage/lcov.info` and print the per-folder summary (`lib/core/money`, `lib/core/sync`, `lib/core/database`, `lib/features`, `lib/core/design`):
   ```bash
   dart run tool/coverage_summary.dart coverage/lcov.info \
     --filter-in-place \
     --summary-md coverage/summary.md
   ```
3. Open an interactive HTML report locally on the Mac:
   ```bash
   # One-time install (Homebrew)
   brew install lcov

   genhtml coverage/lcov.info -o coverage/html
   open coverage/html/index.html
   ```
   Alternatively, open `coverage/lcov.info` directly inside VS Code / Cursor using the **Coverage Gutters** extension (`Watch`).

> `coverage/` at the repository root is git-ignored (`.gitignore`).

---

## Cloud Functions Coverage (Mac Local Run)

`functions/vitest.config.ts` uses `@vitest/coverage-v8` and writes `text`, `lcov`, `html`, and `json-summary` reports to `functions/coverage/functions/` (git-ignored by `functions/.gitignore` and excluded from Firebase deploy by `firebase.json`).

### Pure unit tests (fast, no emulators required)
```bash
npm --prefix functions run test:coverage -- test/core/ test/config.test.ts test/callables/callable_config_contract.test.ts
```

### Full Functions + Rules suite on the Emulator Suite (same command as CI)
```bash
npm --prefix functions run build
firebase emulators:exec --project tashil-erp-dev --only auth,firestore,functions \
  "npm --prefix functions run test:with-rules-coverage -- --coverage"
```
Or from inside `functions/`:
```bash
npm run build && npm run test:emulators:coverage
```

### Open the Functions HTML report on the Mac
No extra CLI tools are required — Vitest writes the HTML report directly:
```bash
open functions/coverage/functions/index.html
```

> **Note on Emulator subprocess execution:** Vitest's in-process V8 coverage measures source files executed directly inside the Vitest worker (such as `functions/src/core/**` and callable definitions loaded by unit/contract tests). HTTP invocations against the Firebase Functions Emulator execute compiled JS inside the separate emulator subprocess, so emulator-only callable paths are verified behaviorally by `functions/test/callables/*.test.ts` rather than counted as in-process Vitest lines.
