# Golden Tests (Alchemist) — Tashil ERP

> Reference: `TAS2-87` (Test Phase 0).  
> Visual regression tests for the Tashil M3 design system use [`alchemist`](https://pub.dev/packages/alchemist) (`0.15.0`) with **SUNMI V3 (`360×780 dp @2x`)** as the mandatory device width (`test/goldens/devices.dart`).

## How CI Goldens vs. Mac Platform Goldens Work

Alchemist produces two complementary sets of golden images under `test/goldens/goldens/`:

| Variant | Directory | Text Rendering | Where It Runs |
|---|---|---|---|
| **CI goldens** | `test/goldens/goldens/ci/` | Obscured blocks (`Ahem`, shadows disabled) — pixel-identical across macOS and Linux | **GitHub Actions (`goldens` job)** and **Mac locally** |
| **Platform goldens** | `test/goldens/goldens/macos/` | Real `Cairo-Variable.ttf` font (Arabic shaping, lam-alef, tashkeel), Material icons, and M3 shadows | **Mac locally only** (skipped automatically when `CI=true` or on non-macOS hosts) |

## Test Tags (`dart_test.yaml`)

- **`golden`**: Every Alchemist visual regression test (all files under `test/goldens/`).
- **`platform_golden`**: Mac-only real-font goldens that have no CI obscured variant (for example `test/goldens/typography_golden_test.dart`). Excluded by GitHub Actions so Linux CI only runs deterministic CI goldens.

## Commands (Run on Mac, Pinned Flutter `3.50.1`)

Run all golden tests (both CI and Mac platform goldens):
```bash
flutter test --tags golden
```

Run only the deterministic CI goldens (exact command used by GitHub Actions `goldens` job):
```bash
CI=true flutter test --tags golden --exclude-tags platform_golden
```

Run only the Mac real-font typography goldens:
```bash
flutter test --tags platform_golden
```

Regenerate golden PNGs on the Mac after an intentional UI change:
```bash
flutter test --update-goldens --tags golden
```

Run non-golden unit & widget tests only (exact command used by the `flutter` CI job):
```bash
flutter test --exclude-tags golden
```

## Review & CI Rules

- **Strict tolerance:** Mac platform goldens enforce strict **`0.0` (zero-pixel)** diff tolerance. Cross-platform CI goldens pin `TargetPlatform.android`, use `Ahem` with bundled `Cairo-Variable.ttf` fallback for Arabic code points (`U+0600–U+06FF`), and allow a tight **`0.003` (0.3%)** `diffThreshold` solely for macOS CoreText vs. Linux FreeType subpixel advance rounding on shrink-wrapped pill edges (~0.21% worst-case on button grids). Never raise thresholds or delete goldens to bypass real visual regressions.
- **Before/after screenshots:** Whenever a PR updates existing golden PNGs with `--update-goldens`, include before/after comparison screenshots in the PR description.
- **Failure artifacts:** When the GitHub Actions `goldens` job fails, it uploads `test/**/failures/` (master, test, masked diff, and isolated diff PNGs) as the `golden-failures` workflow artifact for 7 days.
