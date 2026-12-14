# Golden Tests (Alchemist) — Tashil ERP

> Reference: `TAS2-87` (Test Phase 0).  
> Visual regression tests for the Tashil M3 design system use [`alchemist`](https://pub.dev/packages/alchemist) (`0.15.0`) with **SUNMI V3 (`360×780 dp @2x`)** as the mandatory device width (`test/goldens/devices.dart`).

## Directory & Config Scope

`test/goldens/flutter_test_config.dart` is scoped to **`test/goldens/`** — Flutter only applies that config file to tests inside `test/goldens/`. **Place all future golden tests under `test/goldens/`** so they automatically inherit the Tashil Alchemist config, `TargetPlatform.android` pinning, and CI/platform split.

## How CI Goldens vs. Mac Platform Goldens Work

Alchemist maintains two strict (`0.0` zero-pixel tolerance) sets of committed golden PNGs under `test/goldens/goldens/`:

| Variant | Directory | Text & Rendering | Generated On | Verified On |
|---|---|---|---|---|
| **CI goldens** | `test/goldens/goldens/ci/` | Obscured blocks (`Ahem` + bundled `Cairo-Variable.ttf` fallback for Arabic `U+0600–U+06FF`, shadows disabled) | **Linux (`ubuntu-latest`, Flutter `3.50.1`)** | **GitHub Actions (`goldens` job, `CI=true`)** — strict `0.0` diff |
| **Platform goldens** | `test/goldens/goldens/macos/` | Real `Cairo-Variable.ttf` glyphs (Arabic shaping, lam-alef, tashkeel), Material icons, and M3 shadows | **Mac (`macOS`, Flutter `3.50.1`)** | **Mac locally** (`CI` unset) — strict `0.0` diff |

### Why CI Goldens Are Linux-Generated (and Disabled Locally on Mac)
`Ahem.ttf` only covers Latin/ASCII glyphs, so Arabic strings (`U+0600–U+06FF`) fall back to the bundled `Cairo-Variable.ttf` font for box-width measurement before Alchemist draws solid blocks. macOS CoreText and Linux FreeType round variable-font advance widths by ~0.5 px on Arabic text, which shifts shrink-wrapped pill borders (such as `FilledButton` / `StockBadge`) by up to 1 px (~0.2%) between OSes.

To keep **strict `0.0` pixel tolerance** everywhere without weakening thresholds, `test/goldens/flutter_test_config.dart` enables:
- `platformGoldensConfig` when running locally on macOS (`!CI && Platform.isMacOS`), and
- `ciGoldensConfig` when `CI=true` (GitHub Actions Linux `goldens` job or a Linux container).

Running `flutter test --update-goldens --tags golden` on the Mac therefore updates **`goldens/macos/`** only and never overwrites the Linux **`goldens/ci/`** baselines.

## Test Tags (`dart_test.yaml`)

- **`golden`**: Every Alchemist visual regression test under `test/goldens/`.
- **`platform_golden`**: Mac-only real-font goldens that have no CI obscured variant (for example `test/goldens/typography_golden_test.dart`). Excluded by the GitHub Actions `goldens` job.

## Commands (Pinned Flutter `3.50.1`)

### On the Mac (daily development)
Run all Mac platform golden tests (real Cairo font, strict `0.0` diff):
```bash
flutter test --tags golden
```

Run only the Mac real-font typography goldens:
```bash
flutter test --tags platform_golden
```

Update Mac platform golden PNGs (`test/goldens/goldens/macos/*.png`) after an intentional UI change:
```bash
flutter test --update-goldens --tags golden
```

Run non-golden unit & widget tests only (exact command used by the `flutter` CI job):
```bash
flutter test --exclude-tags golden
```

### Updating Linux CI Goldens (`test/goldens/goldens/ci/*.png`)
Whenever an intentional layout/theme change affects the CI golden images, regenerate `test/goldens/goldens/ci/*.png` on **Linux with Flutter `3.50.1`**:
1. **Linux container on the Mac** (preferred when Docker/Colima is running):
   ```bash
   docker run --rm -v "$PWD":/work -w /work ghcr.io/cirruslabs/flutter:3.50.1 \
     env CI=true flutter test --update-goldens --tags golden --exclude-tags platform_golden
   ```
2. **From GitHub Actions `golden-failures` artifact:** push the PR, visually inspect `*_maskedDiff.png` and `*_testImage.png` from the `golden-failures` artifact uploaded by the `goldens` job, and copy verified `*_testImage.png` files into `test/goldens/goldens/ci/<name>.png`.
   > **Note:** Alchemist only writes `failures/*_testImage.png` when an existing baseline PNG exists at `goldens/ci/<name>.png` and differs; for brand-new golden files, either generate them on Linux (Docker/Colima) or temporarily seed placeholder PNGs in `goldens/ci/` first so CI uploads the rendered `*_testImage.png` files.

## Review & CI Rules

- **Strict `0.0` tolerance everywhere:** Never loosen `diffThreshold` or delete goldens to go green. Investigate every pixel diff.
- **Before/after screenshots:** Whenever a PR updates existing golden PNGs with `--update-goldens`, include before/after comparison screenshots in the PR description.
- **Failure artifacts:** When the GitHub Actions `goldens` job fails, it uploads `test/**/failures/` (master, test, masked diff, and isolated diff PNGs) as the `golden-failures` workflow artifact for 7 days.
