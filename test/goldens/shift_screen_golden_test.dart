import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

import 'harness.dart';

void main() {
  group('Cash shifts & drawer count UI goldens (SUNMI V3, TAS2-35)', () {
    tashilBrightnessGoldenTests(
      description: 'ShiftScreen & CloseShiftScreen RTL 360dp',
      fileNamePrefix: 'shift_screen',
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

        const closedShift = ShiftView(
          id: '01J0000000SH1FT00000000001',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          openedBy: '01J0000000MEMBER0000000002',
          cashierName: 'كريم الكاشير',
          openedAtMs: 1797328800000,
          businessDay: '20261215',
          openingCash: 50000,
          openSyncStatus: 'synced',
          closedAtMs: 1797357600000,
          closedBy: '01J0000000MEMBER0000000002',
          cashSalesNet: 125000,
          cashRefunds: 5000,
          expectedCash: 170000,
          countedCash: 168000,
          difference: -2000,
          closeSyncStatus: 'pending',
        );

        const liveSummary = ShiftCashSummary(
          openingCash: 50000,
          cashSalesNet: 85000,
          cardSales: 40000,
          cashRefunds: 4500,
          cashIn: 20000,
          cashOut: 10000,
          salesCount: 12,
          returnsCount: 1,
        );

        const movements = <CashMovementView>[
          CashMovementView(
            id: '01J0000000CASHMV0000000002',
            shiftId: '01J0000000SH1FT00000000002',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CE0000000001',
            type: CashMovementType.cashOut,
            amount: 10000,
            reason: 'توريد للمالك',
            deviceTimeMs: 1797418800000,
            businessDay: '20261216',
            createdBy: '01J0000000MEMBER0000000002',
            approvedBy: '01J0000000MEMBER0000000001',
            syncStatus: 'pending',
          ),
          CashMovementView(
            id: '01J0000000CASHMV0000000001',
            shiftId: '01J0000000SH1FT00000000002',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CE0000000001',
            type: CashMovementType.cashIn,
            amount: 20000,
            reason: 'فكة للدرج',
            deviceTimeMs: 1797417000000,
            businessDay: '20261216',
            createdBy: '01J0000000MEMBER0000000002',
            syncStatus: 'synced',
          ),
        ];

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Shift hub (open + history, 360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  canOpenCloseShiftProvider.overrideWithValue(true),
                  canCashInShiftProvider.overrideWithValue(true),
                  canCashOutShiftProvider.overrideWithValue(false),
                  canViewAllShiftsHistoryProvider.overrideWithValue(true),
                  activeShiftProvider.overrideWith(
                    (_) => Stream<ShiftView?>.value(openShift),
                  ),
                  shiftsHistoryProvider.overrideWith(
                    (_) => Stream<List<ShiftView>>.value(const <ShiftView>[
                      openShift,
                      closedShift,
                    ]),
                  ),
                  shiftCashSummaryProvider(openShift.id).overrideWith(
                    (_) => Stream<ShiftCashSummary>.value(liveSummary),
                  ),
                  cashMovementsForShiftProvider(openShift.id).overrideWith(
                    (_) => Stream<List<CashMovementView>>.value(movements),
                  ),
                ],
                child: const ShiftScreen(),
              ),
            ),
            tashilScenario(
              name: 'Close shift & drawer count (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const ProviderScope(
                child: CloseShiftScreen(
                  shift: openShift,
                  initialSummary: liveSummary,
                ),
              ),
            ),
          ],
        );
      },
    );
  });
}
