import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/features/pos/data/sale_receipt_printer_service.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_screen.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';
import 'package:tashil_erp/features/shifts/data/shift_z_report_printer_service.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

import 'helpers/pos_e2e_harness.dart';

/// Phase 3 Patrol E2E happy path (`TAS2-103`):
/// open shift -> scan barcode twice on PosScreen -> tap Pay -> exact cash ->
/// commit & auto-print 58mm receipt -> partial refund with restock & slip print
/// -> close shift (zero variance) -> print 58mm Z-Report -> verify ShiftScreen.
void main() {
  patrolTest(
    'POS happy path: scan, sell, print, partial refund, close shift & Z report',
    ($) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      var currentMs = kE2eBaseTimeMs;
      DateTime clock() =>
          DateTime.fromMillisecondsSinceEpoch(currentMs, isUtc: true);

      final seeded = await seedPosE2eDatabase(db);
      final printer = FakeReceiptPrinter();
      final renderer = RecordingReceiptRenderer();
      final settingsRepo = DriftLocalSettingsRepository(db);
      final shiftService = ShiftService(
        db,
        now: clock,
        enabledModules: () => AppModule.all,
      );
      final salesService = SalesService(
        db,
        now: clock,
        enabledModules: () => AppModule.all,
      );
      final receiptPrinterService = SaleReceiptPrinterService(
        db: db,
        salesService: salesService,
        settingsRepository: settingsRepo,
        renderer: renderer,
        printer: printer,
      );
      final zReportPrinterService = ShiftZReportPrinterService(
        shiftService: shiftService,
        settingsRepository: settingsRepo,
        renderer: renderer,
        printer: printer,
      );

      // 1) Open shift with 1,000.00 EGP (100000 piastres) opening float.
      final shift = await shiftService.openShift(
        branchId: kE2eBranchId,
        deviceId: kE2eDeviceId,
        createdBy: seeded.owner.id,
        openingCash: 100000,
      );
      expect(shift.isOpen, isTrue);

      // 2) Mount PosScreen and scan barcode twice (2 x 50.00 = 100.00 EGP).
      await $.pumpWidgetAndSettle(
        buildPosE2eApp(
          db: db,
          activeMember: seeded.owner,
          allMembers: <Member>[seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
          clock: clock,
          home: const PosScreen(),
        ),
      );
      expect($(PosScreen), findsOneWidget);

      final searchField = find.byKey(const Key('pos_search_field'));
      expect(searchField, findsOneWidget);
      for (var i = 0; i < 2; i++) {
        currentMs += 1500;
        await $.tester.tap(searchField);
        await $.pumpAndSettle();
        await $.tester.enterText(searchField, kE2eMilkBarcode);
        await $.pumpAndSettle();
        await $.tester.testTextInput.receiveAction(TextInputAction.search);
        await $.pumpAndSettle();
      }
      expect(find.byKey(const Key('pos_checkout_bar')), findsOneWidget);

      // 3) Drive real UI checkout: Pay -> Exact Cash -> Commit & Print.
      currentMs += 1000;
      await $.tester.tap(find.byKey(const Key('pos_pay_button')));
      await $.pumpAndSettle();
      expect(find.byKey(const Key('pos_payment_screen')), findsOneWidget);

      await $.tester.tap(find.byKey(const Key('pos_quick_exact_button')));
      await $.pumpAndSettle();
      await $.tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
      await $.pumpAndSettle();

      expect(
        find.byKey(const Key('pos_payment_completed_screen')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('pos_print_status_printed')), findsOneWidget);
      expect(printer.printedBitmaps, hasLength(1));

      final salesRowsAfterSell = await db.select(db.sales).get();
      expect(salesRowsAfterSell, hasLength(1));
      final committedSaleRow = salesRowsAfterSell.single;
      expect(committedSaleRow.total, 10000);
      expect(renderer.renderedDocuments, hasLength(1));
      expect(
        renderer.renderedDocuments.single.invoiceNo,
        committedSaleRow.invoiceNo,
      );

      // Verify stock deducted by 2000 milli (500.000 -> 498.000).
      final stockReader = StockReader(db);
      expect(
        await stockReader.available(
          branchId: kE2eBranchId,
          productId: kE2eProductMilkId,
        ),
        498000,
      );

      // 4) Partial refund: return 1 unit (50.00 EGP = 5000p) with restock and
      //    print the 58mm thermal return receipt.
      currentMs += 2000;
      final partialReturn = await salesService.createPartialReturn(
        branchId: kE2eBranchId,
        deviceId: kE2eDeviceId,
        createdBy: seeded.owner.id,
        shiftId: shift.id,
        saleId: committedSaleRow.id,
        lines: const <SaleReturnLineInput>[
          SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
        ],
        reason: 'استبدال عبوة',
      );
      expect(partialReturn.total, 5000);

      final returnPrint = await receiptPrinterService.printSaleReturn(
        partialReturn,
      );
      expect(returnPrint.isPrinted, isTrue);
      expect(printer.printedBitmaps, hasLength(2));

      // Verify stock restored by +1000 milli (498.000 -> 499.000) and original
      // sale remains immutable.
      expect(
        await stockReader.available(
          branchId: kE2eBranchId,
          productId: kE2eProductMilkId,
        ),
        499000,
      );
      expect(await db.select(db.sales).get(), hasLength(1));

      // 5) Close shift: expected drawer cash = 100000 + 10000 - 5000 = 105000p
      //    (zero variance), then print 58mm Z-Report and verify ShiftScreen UI.
      currentMs += 5000;
      final closedShift = await shiftService.closeShift(
        shiftId: shift.id,
        branchId: kE2eBranchId,
        deviceId: kE2eDeviceId,
        createdBy: seeded.owner.id,
        countedCash: 105000,
      );
      expect(closedShift.isClosed, isTrue);
      expect(closedShift.expectedCash, 105000);
      expect(closedShift.difference, 0);

      final zPrint = await zReportPrinterService.printZReport(closedShift);
      expect(zPrint.isPrinted, isTrue);
      expect(zPrint.report?.expectedCash, 105000);
      expect(printer.printedBitmaps, hasLength(3));

      await $.pumpWidgetAndSettle(
        buildPosE2eApp(
          db: db,
          activeMember: seeded.owner,
          allMembers: <Member>[seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
          clock: clock,
          home: const ShiftScreen(),
        ),
      );
      expect($(ShiftScreen), findsOneWidget);

      // Outbox contains 4 immutable docs in strict monotonic seq order:
      // 1: shift open, 2: sale, 3: sale_return, 4: shift_close.
      final outbox = await (db.select(
        db.syncOutbox,
      )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
      expect(outbox.map((r) => r.seq).toList(), <int>[1, 2, 3, 4]);
      expect(outbox.map((r) => r.collection).toList(), <String>[
        'shifts',
        'sales',
        'saleReturns',
        'shiftCloses',
      ]);
    },
  );
}
