import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/features/products/presentation/duplicate_barcode_conflict_dialog.dart';

import 'harness.dart';

void main() {
  group('DuplicateBarcodeConflictDialog goldens (SUNMI V3, TAS2-116)', () {
    tashilBrightnessGoldenTests(
      description:
          'DuplicateBarcodeConflictDialog RTL at 360dp (local + sync conflict)',
      fileNamePrefix: 'duplicate_barcode_conflict_dialog',
      builder: (_) {
        const localConflict = BarcodeConflictInfo(
          barcode: '6221112223334',
          existingProductId: '01J0000000PR0DVCT000000001',
          existingProductName: 'لبن المراعي كامل الدسم 1 لتر',
          existingSellingPrice: 4850,
        );
        const syncConflict = BarcodeConflictInfo(
          barcode: '6224001122334',
          existingProductId: '01J0000000PR0DVCT000000002',
          existingProductName: 'شاي العروسة 250 جم',
          existingSellingPrice: 5500,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Local duplicate barcode (offline)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const Scaffold(
                body: Center(
                  child: DuplicateBarcodeConflictDialog(
                    conflict: localConflict,
                  ),
                ),
              ),
            ),
            tashilScenario(
              name: 'Sync conflict (pending copy)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const Scaffold(
                body: Center(
                  child: DuplicateBarcodeConflictDialog(
                    conflict: syncConflict,
                    pendingProductName: 'شاي عروسة أوفلاين',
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
