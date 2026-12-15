# Code Coverage Reports & Blocking Diff Gate — Tashil ERP

> References: `TAS2-96` (reporting & artifacts), `TAS2-97` (blocking `0.5` percentage-point diff gate).  
> GitHub Actions collects line coverage for both the Flutter app and Cloud Functions, uploads the reports as artifacts, and enforces a **blocking diff gate** (`coverage-gate`, required by `ci-ok`) so no PR may lower total Flutter or Functions line coverage by more than **0.5 percentage points**.

---

## Blocking Diff Gate (`coverage-gate` → `ci-ok`)

- **Rule:** On every `pull_request` that runs `flutter` and/or `functions`, `coverage-gate` compares the PR's total line coverage (`lcov.info`) against the latest successful `push` artifact from the base branch (`main`) using [`tool/coverage_gate.dart`](../../tool/coverage_gate.dart).
- **Threshold:** Fails CI (exit code `1`, blocking `ci-ok`) whenever `base_percent - pr_percent > 0.5` percentage points (evaluated independently for **Flutter** and **Functions**).
- **Fallback baseline:** If no unexpired `main` CI coverage artifact exists (for example, after >14 days without a push to `main`), `coverage-gate` logs a warning and compares against the committed fallback totals in [`tool/coverage_baseline.json`](../../tool/coverage_baseline.json).
- **Push to `main`:** Reports the new totals without self-blocking and refreshes the `flutter-coverage` / `functions-coverage` base artifacts for future PRs.

### Running the Diff Gate Locally on the Mac

```bash
# Compare local Flutter coverage against a base LCOV (or explicit percentage)
dart tool/coverage_gate.dart \
  --label Flutter \
  --current coverage/lcov.info \
  --base-percent 86.92 \
  --max-drop 0.5 \
  --filter-generated

# Compare local Functions coverage against a base LCOV (or explicit percentage)
dart tool/coverage_gate.dart \
  --label Functions \
  --current functions/coverage/functions/lcov.info \
  --base-percent 36.88 \
  --max-drop 0.5
```

---

## Recorded Baselines (`main` @ `c811367`, 2026-12-15)

Measured on GitHub Actions Linux CI (run `49424196904`):

### Flutter Baseline (`flutter-coverage`, filtered)

| Folder | Files | Lines Hit | Lines Found | Baseline |
|---|---:|---:|---:|---:|
| `lib/core/money` | 1 | 68 | 71 | **95.8%** |
| `lib/core/sync` | 0 | 0 | 0 | n/a |
| `lib/core/database` | 9 | 31 | 115 | **27.0%** |
| `lib/features` | 33 | 2323 | 2749 | **84.5%** |
| `lib/core/design` | 32 | 2875 | 2998 | **95.9%** |
| `other (lib/)` | 22 | 693 | 958 | **72.3%** |
| **Total** | **97** | **5990** | **6891** | **86.92%** |

### Cloud Functions Baseline (`functions-coverage`)

| Metric | Covered | Total | Baseline |
|---|---:|---:|---:|
| **Lines (`lcov.info`, gated)** | **239** | **648** | **36.88%** |
| Statements | 256 | 678 | 37.75% |
| Functions | 40 | 70 | 57.14% |
| Branches | 110 | 512 | 21.48% |

---

## Coverage Targets (Documented — Not Gated Yet)

Per-layer steady-state targets as roadmap features mature (currently enforced only via the `<= 0.5` pp total diff gate above; per-folder enforcement will be evaluated in a future phase):

| Area | Target Line Coverage |
|---|---:|
| `lib/core/money`, `lib/core/sync`, `lib/core/database` | **95%** |
| `lib/features/*/data` & `domain` | **85%** |
| `lib/core/design` | **80%** |
| Presentation (`lib/features/*/presentation`, screens & widgets) | **60%** |
| Cloud Functions (`functions/src/**`) | **90%** |

---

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

`functions/vitest.config.ts` uses `@vitest/coverage-v8` and writes `text`, `lcovonly`, `html`, and `json-summary` reports to `functions/coverage/functions/` (git-ignored by `functions/.gitignore` and excluded from Firebase deploy by `firebase.json`).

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
