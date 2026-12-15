# Toolchain & CI Versions — Tashil ERP

> Reference: `TAS2-83` (Test Phase 0).  
> Keep local developer machines and GitHub Actions pinned to the exact same versions so golden tests, static analysis, and emulator runs stay reproducible.

| Tool | Pinned Version | Where Pinned |
|---|---|---|
| **Flutter** | `3.50.1` (`stable`, Dart `3.14.0`) | `.github/workflows/ci.yml`, `.github/workflows/playground-pages.yml` |
| **Node.js** | `24` (`>=24.12`, Cloud Functions 2nd gen `nodejs24`) | `.nvmrc`, `.node-version`, `functions/package.json`, `firebase.json`, `.github/workflows/ci.yml` |
| **Java (JDK)** | `21` (Temurin) | `.github/workflows/ci.yml` (Android Gradle & Firebase Emulators) |
| **Firebase CLI** | `firebase-tools@15.39.0` | `.github/workflows/ci.yml` (emulators cached at `~/.cache/firebase/emulators`) |
| **Patrol CLI** | `patrol_cli@4.10.0` (`patrol: ^4.12.0`) | `.github/workflows/e2e-nightly.yml`, [`docs/setup/e2e.md`](./e2e.md) |

## Required CI Check (`ci-ok`)

`.github/workflows/ci.yml` exposes a single aggregate check job named **`ci-ok`** (`needs: [changes, flutter, goldens, functions]`, `if: always()`). It passes when every required job succeeded and untouched areas were legitimately skipped by `paths-filter`, and fails if any job failed, was cancelled, or was unexpectedly skipped.

## Local Verification

Run `flutter --version` locally and confirm it reports **Flutter 3.50.1** (Dart 3.14.0). For Firebase emulator and environment setup, see [`docs/setup/firebase.md`](./firebase.md). For Flutter and Cloud Functions code coverage reports (local Mac commands and CI artifacts), see [`docs/setup/coverage.md`](./coverage.md). For Firestore Security Rules coverage reports, see [`docs/setup/rules-coverage.md`](./rules-coverage.md). For Alchemist golden tests (tags, CI vs. Mac platform goldens, and `--update-goldens`), see [`docs/setup/goldens.md`](./goldens.md).
