import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/receiving/presentation/recent_purchases_screen.dart';

import 'harness.dart';

void main() {
  group('VoidPurchaseConfirmDialog goldens (SUNMI V3, TAS2-20)', () {
    tashilBrightnessGoldenTests(
      description: 'VoidPurchaseConfirmDialog RTL 360dp (normal + neg stock)',
      fileNamePrefix: 'purchase_void_confirm_dialog',
      builder: (_) {
        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Standard purchase void confirm',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const Scaffold(
                body: Center(
                  child: VoidPurchaseConfirmDialog(
                    purchaseNo: 'PUR-D1-00001',
                    negativeStockProductNames: <String>[],
                  ),
                ),
              ),
            ),
            tashilScenario(
              name: 'Negative stock warning void confirm',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const Scaffold(
                body: Center(
                  child: VoidPurchaseConfirmDialog(
                    purchaseNo: 'PUR-D1-00002',
                    negativeStockProductNames: <String>['لبن جهينة 1 لتر'],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  });
}
