# E2E Testing Setup (Patrol) — Tashil ERP

> Reference: `TAS2-98` (Test Phase 3).  
> Integration / E2E tests run locally on the developer's Mac Android Emulator (API 33+) and nightly in `.github/workflows/e2e-nightly.yml`. Never use Firebase Test Lab or cloud device farms.

## Pinned Versions

- **`patrol`:** `^4.12.0` (`dev_dependencies` in `pubspec.yaml`)
- **`integration_test`:** `sdk: flutter` (`dev_dependencies` in `pubspec.yaml`, **not** the discontinued pub.dev package)
- **`patrol_cli`:** `4.10.0` (matches `patrol 4.12.0` + Flutter `3.50.1`)

## One-Time Local Setup (Mac)

1. Activate the pinned `patrol_cli` globally and ensure `~/.pub-cache/bin` is on your `PATH`:

   ```bash
   dart pub global activate patrol_cli 4.10.0
   export PATH="$PATH:$HOME/.pub-cache/bin"
   ```

2. Verify the local Patrol and Android toolchain:

   ```bash
   patrol doctor
   ```

3. Android native runner config is already wired in:
   - `pubspec.yaml` (`patrol:` block with `flavor: dev`, `test_directory: integration_test`, `package_name: com.tashil.erp.dev`)
   - `android/app/build.gradle.kts` (`PatrolJUnitRunner`, `clearPackageData = true`, `ANDROIDX_TEST_ORCHESTRATOR`, `androidx.test:orchestrator:1.5.1`)
   - `android/app/src/androidTest/java/com/tashil/erp/MainActivityTest.java`

## Running E2E Tests Locally on the Mac Android Emulator

1. List available AVDs and launch an Android 13 (API 33) emulator — matching CI and the SUNMI V3 target OS — then wait until boot completes:

   ```bash
   flutter emulators
   flutter emulators --launch Pixel_6_API_33
   adb devices
   ```

2. Run the `dev` flavor smoke test via Patrol (`--device` optional when one emulator is running):

   ```bash
   patrol test --flavor dev --target integration_test/smoke_test.dart --device emulator-5554
   ```

   To run all E2E tests under `integration_test/`:

   ```bash
   patrol test --flavor dev --device emulator-5554
   ```

   > **Note:** Patrol generates transient files such as `integration_test/patrol_test_bundle.dart` during test runs. These are listed in `.gitignore` and must never be committed.

## Nightly CI Workflow (`.github/workflows/e2e-nightly.yml`)

- Runs on a daily UTC schedule (`0 2 * * *`) and via manual `workflow_dispatch`.
- Spins up an Android API 33 emulator (`reactivecircus/android-emulator-runner@v2`) on GitHub Actions.
- Uses either `secrets.GOOGLE_SERVICES_DEV_B64` or an ephemeral dev placeholder `google-services.json`.
- Uploads `e2e-artifacts/` (logcat + failure screencap), Patrol screenshots (`build/app/outputs/patrol/`), and Android instrumentation reports on failure (`e2e-nightly-failures` artifact).
- Intentionally **excluded** from `CI/ci-ok` in `.github/workflows/ci.yml` so PR merges are never blocked by nightly emulator runs.
