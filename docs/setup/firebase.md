# Firebase Setup & Local Emulator Runbook — Tashil ERP

> Reference: `TAS2-56` / `TAS2-75` (Step 02 · Infrastructure).  
> Locked decisions: `docs/decisions.md` (#17 region `europe-west1`, #18 Android `applicationId` `com.tashil.erp` / `com.tashil.erp.dev`).

---

## 1. Environments & Projects

| Flavor | `.firebaserc` alias | Firebase Project ID | Android `applicationId` | Firestore & Functions Region | Billing |
|---|---|---|---|---|---|
| `dev` | `dev` (default) | `tashil-erp-dev` | `com.tashil.erp.dev` | `europe-west1` | Blaze ($10/mo budget alert) |
| `prod` | `prod` | `tashil-erp-prod` | `com.tashil.erp` | `europe-west1` | Blaze ($10/mo budget alert) |

Both flavors can be installed side-by-side on the same SUNMI V3 device (`تسهيل (Dev)` vs `تسهيل`).

---

## 2. Firebase Console Provisioning Checklist (Dev & Prod)

Perform these steps in the [Firebase Console](https://console.firebase.google.com/) for **both** `tashil-erp-dev` and `tashil-erp-prod`:

1. **Create project & billing:**
   - Enable Blaze plan (required for Cloud Functions v2) and add a monthly budget alert (e.g., $10/mo).
2. **Firestore Database:**
   - Create Firestore in **Native mode** in **`europe-west1`**.
   - Keep `firestore.rules` deny-all until Step 03 (`TAS2-57`) rules are deployed.
3. **Authentication:**
   - Enable **Email/Password** and **Phone** sign-in providers.
4. **Register Android App:**
   - `tashil-erp-dev`: package name `com.tashil.erp.dev` → download `google-services.json` into `android/app/src/dev/google-services.json` (**git-ignored**).
   - `tashil-erp-prod`: package name `com.tashil.erp` → download `google-services.json` into `android/app/src/prod/google-services.json` (**git-ignored**).
5. **Observability & Security:**
   - Enable **Crashlytics**, **Google Analytics**, and **Performance Monitoring** (wired in `TAS2-53`).
   - Enable **App Check** (Debug provider for `dev`, **Play Integrity** for `prod`) and **Remote Config** (`min_app_version`, `max_offline_hours`, feature flags) (wired in `TAS2-54`).

---

## 3. Secrets & GitHub Actions (Public Repo Rule)

This repository is **public**. Never commit native Firebase configs, service-account JSONs, keystores, or `.env` files (`.gitignore` blocks them).

- **Committed (public client identifiers only):**
  - `lib/firebase_options_dev.dart`
  - `lib/firebase_options_prod.dart`
- **Git-ignored (local developer machine & GitHub Secrets only):**
  - `android/app/src/dev/google-services.json`
  - `android/app/src/prod/google-services.json`

### Adding native configs to GitHub Secrets (for CI APK builds)

Encode each local `google-services.json` as single-line Base64 and add it under **Settings → Secrets and variables → Actions**:

```bash
base64 -i android/app/src/dev/google-services.json | tr -d '\n' | pbcopy
# Paste into GitHub Secret: GOOGLE_SERVICES_DEV_B64

base64 -i android/app/src/prod/google-services.json | tr -d '\n' | pbcopy
# Paste into GitHub Secret: GOOGLE_SERVICES_PROD_B64
```

> `android/app/build.gradle.kts` checks whether any `google-services.json` file exists on disk (locally or decoded in CI from `GOOGLE_SERVICES_DEV_B64`). When present, it applies the Google Services, Crashlytics, and Performance Gradle plugins automatically; when absent (e.g. secret-less CI runs), debug APK compilation still succeeds without those plugins.

---

## 4. Running the Local Firebase Emulator Suite

Prerequisites: **Node 24** (`>=24.12`), **Java 21 (JDK)**, and **Firebase CLI** (`npm i -g firebase-tools@15.39.0`).

### Ports (`firebase.json`)
| Emulator | Port |
|---|---|
| Auth | `9099` |
| Firestore | `8080` |
| Cloud Functions | `5001` |
| Emulator UI | `4000` |

### Start emulators interactively
```bash
cd functions && npm install && npm run build && cd ..
firebase emulators:start --project tashil-erp-dev
```

Verify the `health` callable:
```bash
curl -sS -X POST \
  http://127.0.0.1:5001/tashil-erp-dev/europe-west1/health \
  -H "Content-Type: application/json" \
  -d '{"data":{"echo":"sunmi-v3"}}'
```

### Run automated Functions & Security Rules tests (same command as CI)
```bash
cd functions && npm run lint && npm run build && cd ..
firebase emulators:exec --project tashil-erp-dev --only auth,firestore,functions \
  "npm --prefix functions run test:with-rules-coverage"
```
This runs all Functions and Security Rules tests and writes the Firestore rules coverage reports (`HTML`, `LCOV`, `JSON`, `summary.md`) to `functions/coverage/rules/`. See [`docs/setup/rules-coverage.md`](./rules-coverage.md) for how to read the report and download it from CI.

---

## 5. Running Flutter Flavors

### Against the local Emulator Suite (Android Emulator)
```bash
flutter run --flavor dev -t lib/main_dev.dart --dart-define=USE_EMULATOR=true
```
(`EMULATOR_HOST` defaults to `10.0.2.2` for Android Emulator.)

### Against the local Emulator Suite (Physical SUNMI V3 over USB)
```bash
adb reverse tcp:9099 tcp:9099
adb reverse tcp:8080 tcp:8080
adb reverse tcp:5001 tcp:5001
flutter run --flavor dev -t lib/main_dev.dart \
  --dart-define=USE_EMULATOR=true \
  --dart-define=EMULATOR_HOST=127.0.0.1
```

### Against real Firebase projects
```bash
# Dev project (tashil-erp-dev)
flutter run --flavor dev -t lib/main_dev.dart

# Prod project (tashil-erp-prod) — USE_EMULATOR is always ignored in prod
flutter run --flavor prod -t lib/main_prod.dart
```

---

## 6. Crashlytics, Analytics & Performance Monitoring (`TAS2-53`)

- **Offline behavior:** Firebase Crashlytics, Analytics, and Performance SDKs buffer events, crash reports, and traces locally on disk when the device is offline and upload them automatically when connectivity returns.
- **Native auto-collection disabled by default:** `android/app/src/main/AndroidManifest.xml` sets `firebase_crashlytics_collection_enabled`, `firebase_analytics_collection_enabled`, and `firebase_performance_collection_enabled` to `false` so no early-launch telemetry leaks before Dart initializes.
- **Runtime collection rules & consent:**
  - Always `false` when `--dart-define=USE_EMULATOR=true`.
  - `false` in `kDebugMode` unless explicitly opted in with `--dart-define=TELEMETRY=true`.
  - Enabled in release/profile builds by default and toggleable at runtime via `TelemetryService.setCollectionEnabled(bool)` (see `docs/decisions.md` #19).
- **Crashlytics context:** `FirebaseTelemetryService` attaches `flavor`, `app_version`, `app_build`, and `device_id` custom keys (updated via `setDeviceContext` after device activation) and chains both `FlutterError.onError` (non-fatal) and `PlatformDispatcher.instance.onError` (fatal). **`setUserIdentifier` must ONLY receive opaque device ULIDs — never staff phone numbers or emails.**
- **Analytics events (strict per-event allowlist, zero customer PII):** `shift_opened`, `invoice_created`, `receipt_printed`, and `print_failed` pass through `sanitizeAnalyticsParams(eventName, raw)`, which drops any key outside the event's explicit allowlist and normalizes booleans to `0`/`1`.
- **Performance traces:** cold-start latency is captured by Firebase Performance's automatic `_app_start` trace; `bootstrap_init` records Dart/Firebase initialization duration (`bootstrap_duration_ms`), and `invoice_save` instruments `SalesService.createSale` (with all SDK calls guarded so telemetry can never fail a committed sale).
- **Verifying Crashlytics on `tashil-erp-dev`:** Run the `dev` flavor with `--dart-define=TELEMETRY=true` (and without `USE_EMULATOR=true`) on a device/emulator with `android/app/src/dev/google-services.json`, tap the debug-only bug icon in the Home `AppBar` (disabled in `prod`), then relaunch the app so Crashlytics uploads the crash report to `tashil-erp-dev`.

---

## 7. App Check & Remote Config (`TAS2-54`)

### App Check Console Setup (Owner Action Required Before Production)
1. **Register SHA-256 fingerprints:**
   - In **Firebase Console → Project Settings → Your apps** for `com.tashil.erp.dev` (`tashil-erp-dev`) and `com.tashil.erp` (`tashil-erp-prod`), add the release/upload SHA-256 certificate fingerprint (required for Play Integrity).
2. **Configure App Check providers:**
   - In **Firebase Console → App Check → Apps**:
     - `tashil-erp-prod` (`com.tashil.erp`): register **Play Integrity**.
     - `tashil-erp-dev` (`com.tashil.erp.dev`): register **Play Integrity** and add **Debug tokens** (printed in `adb logcat` on first dev launch, or injected via `--dart-define=APP_CHECK_DEBUG_TOKEN=<uuid>`).
3. **Enforce App Check (Ordering Note):**
   - **Important:** Cloud Functions already set `enforceAppCheck: true` in deployed environments (`functions/src/core/config.ts`) and disable enforcement only when `FUNCTIONS_EMULATOR=true`. Register your SHA-256 fingerprints and `dev` Debug tokens in Firebase Console **before** deploying Cloud Functions to `tashil-erp-dev`, otherwise `dev` builds calling `health` (or future callables) will receive `unauthenticated` until their debug token is registered.
   - Once verified in monitoring mode, click **Enforce** on **Cloud Firestore** and **Cloud Functions** in **App Check → APIs**.
   - **SUNMI V3 GMS note:** Play Integrity requires Google Mobile Services (GMS). Confirm target SUNMI V3 units are GMS-certified; if a non-GMS variant is ever deployed, fallback is `AndroidReCaptchaProvider` or a custom attestation provider — and `DefaultFirebaseBootstrapper` fails open to `NoopAppCheckService` (recording a non-fatal Crashlytics error) so an offline POS cashier is never locked out at startup.

### Remote Config Template & Feature Flags
- Local offline defaults live in `lib/core/config/remote_config_service.dart` and mirror `remoteconfig.template.json` 1-to-1:
  - `min_app_version` (`"1.0.0"`), `max_offline_hours` (`72`), `sync_batch_limit` (`50`), `announcement_ar` (`""`), `announcement_en` (`""`).
  - Gradual module flags: `flag_credit_module` (`false`), `flag_expenses_module` (`false`), `flag_reports_module` (`false`), `flag_eta_module` (`false`), `flag_bluetooth_scanner` (`true`).
- Startup never blocks on network: cached values activate immediately, and a background `fetchAndActivate` refreshes settings when online.
- To publish `remoteconfig.template.json` to Firebase (owner action):
  ```bash
  firebase deploy --only remoteconfig --project tashil-erp-dev
  firebase deploy --only remoteconfig --project tashil-erp-prod
  ```
