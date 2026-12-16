import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/cash_movement_sheet.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';

import 'harness.dart';

void main() {
  group('Cash drawer movements UI goldens (SUNMI V3, TAS2-44)', () {
    tashilBrightnessGoldenTests(
      description: 'CashMovementSheet deposit & withdrawal RTL 360dp',
      fileNamePrefix: 'cash_movement_sheet',
      builder: (_) {
        const openShift = ShiftView(
          id: '01J0000000SH1FT00000000002',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          openedBy: '01J0000000MEMBER0000000002',
          cashierName: 'كريم الكاشير',
          openedAtMs: 1797415200000,
          businessDay: '20261216',
          openingCash: 50000,
          openSyncStatus: 'synced',
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Cash deposit sheet (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  canCashInShiftProvider.overrideWithValue(true),
                  canCashOutShiftProvider.overrideWithValue(false),
                ],
                child: const Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: CashMovementSheet(
                      shift: openShift,
                      type: CashMovementType.cashIn,
                    ),
                  ),
                ),
              ),
            ),
            tashilScenario(
              name: 'Cash withdrawal sheet (cashier locked, 360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  canCashInShiftProvider.overrideWithValue(true),
                  canCashOutShiftProvider.overrideWithValue(false),
                ],
                child: const Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: CashMovementSheet(
                      shift: openShift,
                      type: CashMovementType.cashOut,
                    ),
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
