---
trigger: glob
globs: lib/features/**/presentation/**, lib/core/design/**, admin/src/**/*.html, admin/src/**/*.scss
description: Material Design 3 UI rules for screens in Flutter and Angular.
---

# M3 UI rules

- Follow `docs/design-system.md` and the numbered catalog `docs/m3-catalog.md`.
  Reuse widgets in `lib/core/design/widgets/` before writing a new one; if you
  need a new component, add it to the design system + playground + a test.
- Colors only from `ColorScheme` roles; spacing/radius/type from `tokens.dart`
  and `typography.dart`. No raw hex, no magic numbers.
- Layout must work at 360×720 dp portrait (SUNMI V3) and on a tablet width.
  Touch targets ≥ 48 dp. Large, clear numbers for totals.
- RTL: use `EdgeInsetsDirectional`, `AlignmentDirectional`, logical icons.
  Mixed Arabic/number text goes through `bidi.dart` helpers.
- Every screen has empty, loading and error states, and an Arabic label for
  every action. Destructive actions confirm with an M3 dialog.
- Attach a screenshot (light + dark) of each new screen to the PR.
