import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';

import 'helpers/pos_e2e_harness.dart';

/// Phase 3 Patrol E2E offline burst test (`TAS2-103`):
/// Commits 100 consecutive offline POS sales while disconnected, verifies
/// local SQLite invariants (stock deductions, monotonic `seq`, unbroken
/// SHA-256 hash chain), then reconnects and drains all 101 outbox rows
/// (1 shift + 100 sales) in strict ascending sequence order across batches.
void main() {
  patrolTest(
    '100 offline sales commit cleanly and sync in strict order on reconnect',
    ($) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      var currentMs = kE2eBaseTimeMs;
      DateTime clock() =>
          DateTime.fromMillisecondsSinceEpoch(currentMs, isUtc: true);

      final seeded = await seedPosE2eDatabase(db);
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

      final shift = await shiftService.openShift(
        branchId: kE2eBranchId,
        deviceId: kE2eDeviceId,
        createdBy: seeded.owner.id,
        openingCash: 100000,
      );

      // 1) Simulate offline burst of 100 sales (1 unit of Milk = 50.00 EGP).
      final transport = OrderedRecordingPushTransport()..online = false;
      final pushWorker = PushWorker(
        db,
        transport: transport,
        now: clock,
        backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _zero),
      );

      const burstCount = 100;
      final committedIds = <String>[];
      for (var i = 1; i <= burstCount; i++) {
        currentMs += 1000;
        final sale = await salesService.commitSale(
          branchId: kE2eBranchId,
          deviceId: kE2eDeviceId,
          createdBy: seeded.owner.id,
          shiftId: shift.id,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: kE2eProductMilkId, quantityMilli: 1000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 5000),
          ],
          pricesIncludeVat: true,
        );
        committedIds.add(sale.id);
      }

      // Attempt push while offline -> 0 acked, all 101 rows stay pending.
      final offlinePush = await pushWorker.pushOnce();
      expect(offlinePush.retriedCount, greaterThan(0));
      expect(transport.receivedItems, isEmpty);

      // Verify local SQLite invariants before reconnect.
      final salesRows = await db.select(db.sales).get();
      expect(salesRows, hasLength(burstCount));
      expect(committedIds.toSet(), hasLength(burstCount));

      final stockReader = StockReader(db);
      expect(
        await stockReader.available(
          branchId: kE2eBranchId,
          productId: kE2eProductMilkId,
        ),
        500000 - burstCount * 1000, // 400.000 units remaining
      );

      final pendingRows = await (db.select(
        db.syncOutbox,
      )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
      expect(pendingRows, hasLength(burstCount + 1)); // shift + 100 sales
      var prevHash = '';
      for (var i = 0; i < pendingRows.length; i++) {
        final row = pendingRows[i];
        expect(row.seq, i + 1);
        expect(row.prevHash, prevHash);
        expect(row.status, 'pending');
        prevHash = row.payloadHash;
      }

      // 2) Reconnect online -> advance past backoff and drain all 101 rows in
      //    strict order across chunked batches (20 x 5 + 1 = 101).
      transport.online = true;
      currentMs += 60 * 60 * 1000; // clear any transient backoff window
      final drainSummary = await pushWorker.drain();
      expect(drainSummary.authBlocked, isFalse);
      expect(drainSummary.retriedCount, 0);
      expect(drainSummary.batchesSent, 6);
      expect(
        transport.receivedBatches.map((b) => b.items.length).toList(),
        <int>[20, 20, 20, 20, 20, 1],
      );

      expect(transport.chainViolations, isEmpty);
      expect(transport.receivedItems, hasLength(burstCount + 1));
      expect(
        transport.receivedItems.map((i) => i.seq).toList(),
        List<int>.generate(burstCount + 1, (idx) => idx + 1),
      );

      // Every outbox row and every local sale row is now `synced`.
      final remainingPending = await (db.select(
        db.syncOutbox,
      )..where((t) => t.status.isNotValue('synced'))).get();
      expect(remainingPending, isEmpty);

      final unsyncedSales = await (db.select(
        db.sales,
      )..where((t) => t.syncStatus.isNotValue('synced'))).get();
      expect(unsyncedSales, isEmpty);

      // Mount SalesHistoryScreen to confirm UI loads synced sales cleanly.
      final printer = FakeReceiptPrinter();
      final renderer = RecordingReceiptRenderer();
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
    },
  );
}

double _zero() => 0;
