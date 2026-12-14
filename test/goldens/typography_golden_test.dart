import 'dart:async' show unawaited;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';

import 'harness.dart';

void main() {
  if (runPlatformGoldens) {
    setUpAll(loadCairoFont);
  }

  group('Cairo typography goldens — Mac real font (TAS2-87)', () {
    for (final brightness in Brightness.values) {
      final theme = tashilGoldenTheme(brightness);

      // Platform-only golden: renders real Cairo-Variable.ttf glyphs (lam-alef,
      // tashkeel, mixed Arabic + Latin SKU). Skipped on Linux CI via tag
      // `platform_golden` and `skip: !runPlatformGoldens`.
      AlchemistConfig.runWithConfig(
        config: AlchemistConfig(
          theme: theme,
          goldenTestTheme: tashilGoldenTestTheme(theme),
          ciGoldensConfig: const CiGoldensConfig(enabled: false),
          platformGoldensConfig: PlatformGoldensConfig(
            enabled: runPlatformGoldens,
            platforms: {HostPlatform.macOS},
          ),
        ),
        run: () {
          unawaited(
            goldenTest(
              'Cairo Arabic shaping, lam-alef, tashkeel, and Latin SKU '
              '(${brightness.name})',
              fileName: 'typography_cairo_${brightness.name}',
              tags: const ['golden', 'platform_golden'],
              skip: !runPlatformGoldens,
              builder: () => GoldenTestGroup(
                columns: 2,
                children: [
                  tashilScenario(
                    name: 'RTL lam-alef & tashkeel',
                    child: Builder(
                      builder: (context) {
                        final tt = Theme.of(context).textTheme;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'لا · لأجل · لإدارة · لآخر · الإيصال',
                              style: tt.headlineSmall,
                            ),
                            const SizedBox(height: TashilSpacing.sm),
                            Text(
                              'بِسْمِ اللَّهِ — تَسْهِيلٌ لِلْبَيْعِ '
                              'وَالْمَخْزُونِ',
                              style: tt.titleMedium,
                            ),
                            const SizedBox(height: TashilSpacing.sm),
                            Text(
                              'فاتورة مبيعات رقم ${Bidi.ltr('INV-2026-00419')}',
                              style: tt.bodyLarge,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  tashilScenario(
                    name: 'RTL Latin SKU & tabular money',
                    child: Builder(
                      builder: (context) {
                        final tt = Theme.of(context).textTheme;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'صنف ${Bidi.ltr('SKU-0492-XL')} · باركود '
                              '${Bidi.ltr('6221000482910')}',
                              style: tt.titleMedium,
                            ),
                            const SizedBox(height: TashilSpacing.sm),
                            Text(
                              'السعر شامل الضريبة: ${Money.format(12550)}',
                              style: tt.bodyMedium,
                            ),
                            const SizedBox(height: TashilSpacing.sm),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                MoneyText(1245000, style: tt.titleLarge),
                                MoneyText(-45025, style: tt.titleMedium),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  tashilScenario(
                    name: 'Cairo variable weights (w400–w700)',
                    child: Builder(
                      builder: (context) {
                        final base =
                            Theme.of(context).textTheme.titleMedium ??
                            const TextStyle();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'وزن عادي 400 — تسهيل للمبيعات',
                              style: base.copyWith(fontWeight: FontWeight.w400),
                            ),
                            Text(
                              'وزن متوسط 500 — تسهيل للمبيعات',
                              style: base.copyWith(fontWeight: FontWeight.w500),
                            ),
                            Text(
                              'وزن شبه عريض 600 — تسهيل للمبيعات',
                              style: base.copyWith(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'وزن عريض 700 — تسهيل للمبيعات',
                              style: base.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  tashilScenario(
                    name: 'LTR counterpart (mixed English & SKU)',
                    textDirection: TextDirection.ltr,
                    child: Builder(
                      builder: (context) {
                        final tt = Theme.of(context).textTheme;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Item SKU-0492-XL · Barcode 6221000482910',
                              style: tt.titleMedium,
                            ),
                            const SizedBox(height: TashilSpacing.sm),
                            Text(
                              'Total due: ${Money.format(1245050)}',
                              style: tt.bodyLarge,
                            ),
                            const SizedBox(height: TashilSpacing.sm),
                            MoneyText(-45025, style: tt.titleMedium),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }
  });
}
