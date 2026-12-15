import 'dart:async' show unawaited;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';

import 'harness.dart';

void main() {
  if (runPlatformGoldens) {
    setUpAll(loadCairoFont);
  }

  group('58mm Arabic thermal receipt goldens (384 px, TAS2-4)', () {
    final lightTheme = tashilGoldenTheme(Brightness.light);
    final current = AlchemistConfig.current();

    AlchemistConfig.runWithConfig(
      config: current.copyWith(
        theme: lightTheme,
        goldenTestTheme: tashilGoldenTestTheme(lightTheme),
        ciGoldensConfig: current.ciGoldensConfig.copyWith(
          theme: tashilCiGoldenTheme(lightTheme),
        ),
        platformGoldensConfig: current.platformGoldensConfig.copyWith(
          theme: lightTheme,
        ),
      ),
      run: () {
        unawaited(
          goldenTest(
            'renders 384 px Arabic 58mm receipt with logo, tashkeel, numbers, '
            'totals, and QR',
            fileName: 'receipt_58mm_arabic',
            builder: () => GoldenTestGroup(
              children: [
                tashilScenario(
                  name: '384 px 58mm Arabic receipt',
                  width: TashilSizes.receiptDots + (TashilSpacing.md * 2),
                  child: ReceiptDocument.shortSample().toWidget(),
                ),
                tashilScenario(
                  name: 'Long wrapping Arabic item line (384 px)',
                  width: TashilSizes.receiptDots + (TashilSpacing.md * 2),
                  child: const ReceiptDocument(
                    storeName: 'سوبر ماركت تسهيل',
                    invoiceNo: 'SUNMI01-20261215-0088',
                    dateTime: '2026-12-15  19:10',
                    lines: [
                      ReceiptLine(
                        name:
                            'زيت عباد الشمس نقي عبوة التوفير العائلية 3.5 لتر '
                            'مع عرض خاص رقم 2026',
                        quantityMilli: 1250,
                        unitPricePiastres: 18400,
                        lineTotalPiastres: 23000,
                      ),
                    ],
                    subtotalPiastres: 23000,
                    discountPiastres: 1000,
                    vatPiastres: 2702,
                    totalPiastres: 22000,
                    qrData: 'tashil://inv/SUNMI01-20261215-0088?total=22000',
                  ).toWidget(),
                ),
              ],
            ),
          ),
        );
      },
    );
  });
}
