# Step 02 · Infrastructure: Firebase dev/prod, Emulator Suite, CI

- **Linear:** TAS2-56 (step), TAS2-75 (Firebase dev/prod + emulators). TAS2-76 (Linear↔GitHub) is already Done.
- **Depends on:** 00.
- **Checkpoint:** the owner creates the Firebase projects and downloads config files (agent gives exact console steps). Region choice is the owner's decision.

## Goal
Two Firebase projects (dev, prod), the app and functions running against the
local Emulator Suite, and Crashlytics / Analytics / App Check / Remote Config
wired in the app behind flavors.

## Tasks
1. **Decision (ask owner, record in `docs/decisions.md`):** Firestore +
   Functions region. Present options with latency/cost notes (e.g.
   `europe-west1`, `me-central2`); recommend one.
2. Write `docs/setup/firebase.md`: exact console steps for the owner to create
   `tashil-erp-dev` and `tashil-erp-prod` (Blaze needed for Functions),
   enable Auth (Email/Password + Phone), Firestore Native in the chosen region,
   App Check (Play Integrity), Crashlytics, Analytics, Remote Config.
3. `firebase.json`, `.firebaserc` (aliases `dev`, `prod`), `firestore.rules`
   (deny-all placeholder), `firestore.indexes.json`, emulator ports
   (auth 9099, firestore 8080, functions 5001, ui 4000).
4. `functions/` scaffold: TypeScript strict, Node 22, eslint, vitest (or jest),
   `@firebase/rules-unit-testing`, a `health` callable + test.
5. Flutter flavors `dev` and `prod` (Android `productFlavors`, `lib/main_dev.dart`,
   `lib/main_prod.dart`), `flutterfire configure` per flavor. Generated
   `firebase_options_*.dart` contain only public config; the native
   `google-services.json` stay git-ignored and CI writes them from GitHub Secrets.
6. App bootstrap: `Firebase.initializeApp`, emulator switch (`--dart-define=USE_EMULATOR=true`),
   Crashlytics (`FlutterError.onError` + `PlatformDispatcher.onError`),
   Analytics, App Check (debug provider in dev, Play Integrity in prod),
   Remote Config defaults (`min_app_version`, `max_offline_hours`).
7. CI: add a `functions` job (lint, build, emulator tests) and keep the
   Flutter job; path filters so each job runs only when its folder changes.
8. Android: `minSdk` that SUNMI V3 (Android 13) supports, app id
   `com.tashil.erp` (+ `.dev` suffix for dev flavor) — confirm id with owner.

## Acceptance criteria
- [ ] `firebase emulators:start` runs auth, firestore, functions; `health` callable answers.
- [ ] `flutter run --flavor dev -t lib/main_dev.dart --dart-define=USE_EMULATOR=true` starts and talks to the emulator.
- [ ] A test crash appears in Crashlytics (dev project) — owner confirms.
- [ ] No Firebase native config or keys committed; CI builds with secrets.
- [ ] CI green for Flutter and functions jobs.

## Tests
- `functions/test/health.test.ts` on emulator.
- Flutter: widget test that the app boots with a fake Firebase (no network).
