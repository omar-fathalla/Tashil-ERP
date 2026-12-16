import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/shifts/data/shift_z_report_printer_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_z_report_screen.dart';

import 'harness.dart';

void main() {
  group('End-of-shift Z-Report UI & 58mm thermal goldens (TAS2-45)', () {
    tashilBrightnessGoldenTests(
      description: 'ShiftZReportScreen & 58mm Z-Report Preview RTL 360dp',
      fileNamePrefix: 'shift_z_report',
      builder: (_) {
        const closedShift = ShiftView(
          id: '01J0000000SH1FT00000000045',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          openedBy: '01J0000000MEMBER0000000002',
          cashierName: 'كريم الكاشير',
          openedAtMs: 1797415200000,
          businessDay: '20261216',
          openingCash: 50000,
          openSyncStatus: 'synced',
          closedAtMs: 1797444000000,
          closedBy: '01J0000000MEMBER0000000001',
          cashSalesNet: 120000,
          cashRefunds: 15000,
          cashIn: 20000,
          cashOut: 30000,
          cashExpenses: 5000,
          expectedCash: 140000,
          countedCash: 138000,
          difference: -2000,
          denominations: <int, int>{20000: 5, 10000: 3, 5000: 1, 1000: 3},
          closeNotes: 'عجز فكة 20 جنيه',
          closeSyncStatus: 'synced',
        );

        const summary = ShiftCashSummary(
          openingCash: 50000,
          cashSalesNet: 120000,
          cardSales: 85000,
          walletSales: 25000,
          creditSales: 10000,
          discountsTotal: 7500,
          taxTotal: 28000,
          cashRefunds: 15000,
          cardRefunds: 5000,
          cashIn: 20000,
          cashOut: 30000,
          cashExpenses: 5000,
          salesCount: 18,
          returnsCount: 2,
          cashInCount: 1,
          cashOutCount: 1,
        );

        const movements = <CashMovementView>[
          CashMovementView(
            id: '01J0000000CASHMV0000000002',
            shiftId: '01J0000000SH1FT00000000045',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CE0000000001',
            type: CashMovementType.cashOut,
            amount: 30000,
            reason: 'توريد للمالك',
            createdBy: '01J0000000MEMBER0000000002',
            approvedBy: '01J0000000MEMBER0000000001',
            deviceTimeMs: 1797430000000,
            businessDay: '20261216',
            syncStatus: 'synced',
          ),
          CashMovementView(
            id: '01J0000000CASHMV0000000001',
            shiftId: '01J0000000SH1FT00000000045',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CE0000000001',
            type: CashMovementType.cashIn,
            amount: 20000,
            reason: 'فكة للدرج',
            createdBy: '01J0000000MEMBER0000000002',
            deviceTimeMs: 1797420000000,
            businessDay: '20261216',
            syncStatus: 'synced',
          ),
        ];

        const report = ShiftZReportData(
          shift: closedShift,
          summary: summary,
          storeName: 'ماركت تسهيل',
          storeSubtitle: 'فرع المعادي · ض.ر 123-456-789',
          closedByName: 'محمد المدير',
          movements: movements,
          isCopy: true,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'ShiftZReportScreen detail (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const ProviderScope(
                child: ShiftZReportScreen(
                  shift: closedShift,
                  initialReport: report,
                ),
              ),
            ),
            tashilScenario(
              name: '58mm Z-Report thermal slip (copy)',
              padding: const EdgeInsets.all(8),
              width: 400,
              child: ShiftZReportPrinterService.buildPreviewWidget(report),
            ),
          ],
        );
      },
    );
  });
}
