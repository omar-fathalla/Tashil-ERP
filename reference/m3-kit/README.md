# M3 kit (from Tashil ERP)

Material Design 3 design system for Flutter: tokens, theme, layout,
components, a live playground, tests, and the numbered catalog.
Taken from Tashil ERP on 2026-11-26 (PR #2). Arabic RTL first.

## What is inside
| Path | What |
| --- | --- |
| `lib/core/design/` | Tokens, theme, colour schemes, typography, motion, layout, bidi, money, all widgets |
| `lib/features/playground/` + `lib/main_playground.dart` | The playground app (8 tabs) |
| `test/design/` | 150 widget and unit tests |
| `docs/m3-catalog.md` | Every item with a fixed ID (F, C, P) and the review steps |
| `docs/design-system.md` | All the rules |
| `assets/fonts/cairo/` | Cairo variable font (OFL licence) |
| `skills/m3-review.md` | The review procedure as a skill |

## Use it in a new Flutter project
1. Copy `lib/core/design`, `lib/features/playground`, `lib/main_playground.dart`,
   `test/design`, `docs` and `assets/fonts` into the new project.
2. In `pubspec.yaml` add (skip `material_ui` if the template has it):
   ```yaml
   dependencies:
     material_ui: ^1.1.0
     animations: ^3.0.0
     intl: ^0.20.2
     dynamic_color: ^2.1.0

   flutter:
     fonts:
       - family: Cairo
         fonts:
           - asset: assets/fonts/cairo/Cairo-Variable.ttf
   ```
3. In the tests replace `package:tashil_erp/` with `package:<your_app>/`:
   `grep -rl "package:tashil_erp/" test | xargs sed -i '' 's#package:tashil_erp/#package:my_app/#g'`
4. `flutter pub get && flutter analyze && flutter test`
5. Run the playground: `flutter run -t lib/main_playground.dart`
6. Change the brand: seed colour in `tokens.dart` (`TashilColors.seed`),
   font in `app_theme.dart`. Tashil-only parts (POS widgets, receipt,
   money in piastres, P-xx rows in the catalog) can be deleted.

Checked: a fresh `flutter create` project with these steps analyzes clean
and passes all 150 tests.
