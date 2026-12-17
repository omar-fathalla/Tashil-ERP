import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/features/pos/presentation/pos_screen.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

import 'helpers/pos_e2e_harness.dart';

/// Phase 3 Patrol E2E happy path (`TAS2-103`):
/// Drives every step through the real SUNMI V3 UI screens:
/// 1) Scan barcode twice on `PosScreen` -> tap Pay -> open shift (1,000 EGP
///    float) via `open_shift_sheet`.
/// 2) Exact cash checkout on `PosPaymentScreen` -> commit & auto-print 58mm
///    thermal receipt.
/// 3) Partial refund (1 unit = 50 EGP, restock on) from `SalesHistoryScreen` ->
///    `SaleReturnScreen` -> auto-print 58mm return slip.
/// 4) Close shift on `ShiftScreen` -> `CloseShiftScreen` (1,050 EGP counted
///    cash, zero variance) -> auto-print 58mm Z-Report -> verify closed shift
///    card + DB/stock/outbox invariants.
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

      // 1) Mount PosScreen with NO shift open and scan barcode twice
      //    (2 x 50.00 = 100.00 EGP = 10000 piastres).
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

      // 2) Tap Pay -> PosScreen prompts open_shift_sheet because no shift is
      //    open -> pick 1,000 EGP preset (100000p) -> confirm open shift.
      //    Pump bounded frames while the modal sheet is open because PosScreen
      //    underneath keeps its pay-button progress indicator spinning while
      //    awaiting the sheet result.
      currentMs += 1000;
      await $.tester.tap(find.byKey(const Key('pos_pay_button')));
      await $.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('open_shift_sheet')), findsOneWidget);

      final preset1000 = find.byKey(const Key('open_shift_preset_100000'));
      await $.tester.ensureVisible(preset1000);
      await $.pump(const Duration(milliseconds: 200));
      await $.tester.tap(preset1000);
      await $.pump(const Duration(milliseconds: 200));

      final openConfirmBtn = find.byKey(const Key('open_shift_confirm_button'));
      await $.tester.ensureVisible(openConfirmBtn);
      await $.pump(const Duration(milliseconds: 200));
      await $.tester.tap(openConfirmBtn);
      await $.pumpAndSettle();

      final shiftsAfterOpen = await db.select(db.shifts).get();
      expect(shiftsAfterOpen, hasLength(1));
      final openedShiftId = shiftsAfterOpen.single.id;
      expect(shiftsAfterOpen.single.openingCash, 100000);

      // 3) PosPaymentScreen opens automatically -> Exact Cash -> Commit &
      //    Print.
      expect(find.byKey(const Key('pos_payment_screen')), findsOneWidget);
      currentMs += 1000;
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

      // 4) Partial refund via UI: mount SalesHistoryScreen -> open invoice
      //    details -> tap Return -> select qty 1 (50.00 EGP = 5000p, restock
      //    enabled by default) -> enter reason -> confirm & auto-print return.
      currentMs += 2000;
      await $.pumpWidgetAndSettle(
        buildPosE2eApp(
          db: db,
          activeMember: seeded.owner,
          allMembers: <Member>[seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
          clock: clock,
          home: const SalesHistoryScreen(),
        ),
      );
      expect($(SalesHistoryScreen), findsOneWidget);

      final saleCard = find.byKey(
        Key('sale_history_card_${committedSaleRow.id}'),
      );
      await $.tester.ensureVisible(saleCard);
      await $.tester.tap(saleCard);
      await $.pumpAndSettle();
      expect(find.byKey(const Key('sale_details_panel')), findsOneWidget);

      final returnBtn = find.byKey(const Key('sale_detail_return_button'));
      await $.tester.ensureVisible(returnBtn);
      await $.tester.tap(returnBtn);
      await $.pumpAndSettle();
      expect(find.byKey(const Key('sale_return_screen')), findsOneWidget);

      final incLine1 = find.byKey(const Key('sale_return_inc_1'));
      await $.tester.ensureVisible(incLine1);
      await $.tester.tap(incLine1);
      await $.pumpAndSettle();

      final reasonField = find.byKey(const Key('sale_return_reason_field'));
      await $.tester.ensureVisible(reasonField);
      await $.tester.enterText(reasonField, 'استبدال عبوة');
      await $.pumpAndSettle();

      final confirmReturnBtn = find.byKey(
        const Key('sale_return_confirm_button'),
      );
      await $.tester.ensureVisible(confirmReturnBtn);
      await $.tester.tap(confirmReturnBtn);
      await $.pumpAndSettle();

      expect(
        find.byKey(const Key('sale_return_completed_screen')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('sale_return_print_printed')),
        findsOneWidget,
      );
      expect(printer.printedBitmaps, hasLength(2));

      final returnRows = await db.select(db.saleReturns).get();
      expect(returnRows, hasLength(1));
      expect(returnRows.single.total, 5000);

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

      // 5) Close shift via UI: mount ShiftScreen -> tap Close Shift -> enter
      //    1050 EGP counted cash (100000 + 10000 - 5000 = 105000p, zero
      //    variance) -> confirm close -> auto-print 58mm Z-Report -> Done ->
      //    verify closed shift card on ShiftScreen.
      currentMs += 5000;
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
      expect(find.byKey(const Key('active_shift_card')), findsOneWidget);

      final closeShiftBtn = find.byKey(const Key('close_shift_button'));
      await $.tester.ensureVisible(closeShiftBtn);
      await $.tester.tap(closeShiftBtn);
      await $.pumpAndSettle();
      expect(find.byKey(const Key('close_shift_screen')), findsOneWidget);

      final keypad = find.byKey(const Key('close_shift_keypad'));
      for (final digit in const <String>['1', '0', '5', '0']) {
        final keyFinder = find.descendant(
          of: keypad,
          matching: find.text(digit),
        );
        await $.tester.ensureVisible(keyFinder);
        await $.tester.tap(keyFinder);
        await $.pumpAndSettle();
      }

      final closeConfirmBtn = find.byKey(
        const Key('close_shift_confirm_button'),
      );
      await $.tester.ensureVisible(closeConfirmBtn);
      await $.tester.tap(closeConfirmBtn);
      await $.pumpAndSettle();

      expect(
        find.byKey(const Key('close_shift_completed_screen')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('close_shift_printed_banner')),
        findsOneWidget,
      );
      expect(printer.printedBitmaps, hasLength(3));
      expect(renderer.renderedWidgets, hasLength(1)); // 58mm Z-Report slip

      final shiftCloses = await db.select(db.shiftCloses).get();
      expect(shiftCloses, hasLength(1));
      expect(shiftCloses.single.expectedCash, 105000);
      expect(shiftCloses.single.countedCash, 105000);
      expect(shiftCloses.single.difference, 0);

      final closeDoneBtn = find.byKey(const Key('close_shift_done_button'));
      await $.tester.ensureVisible(closeDoneBtn);
      await $.tester.tap(closeDoneBtn);
      await $.pumpAndSettle();

      expect(
        find.byKey(Key('closed_shift_card_$openedShiftId')),
        findsOneWidget,
      );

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
