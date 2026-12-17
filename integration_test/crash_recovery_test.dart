import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:patrol/patrol.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/features/pos/data/sale_receipt_printer_service.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';

import 'helpers/pos_e2e_harness.dart';

/// Phase 3 Patrol E2E power-off / force-stop crash recovery (`TAS2-103`):
/// Commits a POS sale into a real on-disk SQLite database, simulates an abrupt
/// power loss / `adb shell am force-stop` right after SQLite commit (before
/// receipt printing runs), cold-reopens the exact same on-disk database file,
/// and verifies zero data loss, zero duplicate rows, intact SHA-256 outbox
/// chain, and clean copy reprint (`نسخة`).
void main() {
  patrolTest(
    'power-off crash right after commit recovers sale with zero duplicates',
    ($) async {
      final appTmp = await getTemporaryDirectory();
      final tempDir = appTmp.createTempSync('tashil_crash_e2e_');
      final dbFile = File(p.join(tempDir.path, 'tashil_crash_recovery.sqlite'));
      final recoveredFile = File(
        p.join(tempDir.path, 'tashil_crash_recovered.sqlite'),
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      var currentMs = kE2eBaseTimeMs;
      DateTime clock() =>
          DateTime.fromMillisecondsSinceEpoch(currentMs, isUtc: true);

      final printer = FakeReceiptPrinter();
      final renderer = RecordingReceiptRenderer();

      late String committedSaleId;
      late String committedInvoiceNo;
      late String expectedOutboxHash;
      late ({Member owner, Member cashier, List<Role> roles}) seeded;

      // Phase 1: Commit sale on disk with WAL active and autocheckpoint
      // disabled so committed frames remain in the `-wal` sidecar. Leave this
      // handle UNCLOSED at the moment of the crash (no graceful close / no
      // checkpoint) to simulate `adb shell am force-stop` / battery pull right
      // after SQLite commit and BEFORE printing runs.
      final dbBeforeCrash = AppDatabase(
        NativeDatabase(
          dbFile,
          setup: (rawDb) {
            rawDb
              ..execute('PRAGMA journal_mode = WAL;')
              ..execute('PRAGMA wal_autocheckpoint = 0;');
          },
        ),
      );
      addTearDown(dbBeforeCrash.close);

      seeded = await seedPosE2eDatabase(dbBeforeCrash);
      final shiftService = ShiftService(
        dbBeforeCrash,
        now: clock,
        enabledModules: () => AppModule.all,
      );
      final salesService = SalesService(
        dbBeforeCrash,
        now: clock,
        enabledModules: () => AppModule.all,
      );

      final shift = await shiftService.openShift(
        branchId: kE2eBranchId,
        deviceId: kE2eDeviceId,
        createdBy: seeded.owner.id,
        openingCash: 50000,
      );

      currentMs += 1500;
      final sale = await salesService.commitSale(
        branchId: kE2eBranchId,
        deviceId: kE2eDeviceId,
        createdBy: seeded.owner.id,
        shiftId: shift.id,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: kE2eProductMilkId, quantityMilli: 3000),
        ],
        payments: const <SalePaymentInput>[
          SalePaymentInput(method: SalePaymentMethod.cash, amount: 15000),
        ],
        pricesIncludeVat: true,
      );
      committedSaleId = sale.id;
      committedInvoiceNo = sale.invoiceNo;

      final outboxBeforeCrash = await (dbBeforeCrash.select(
        dbBeforeCrash.syncOutbox,
      )..where((t) => t.docId.equals(committedSaleId))).getSingle();
      expectedOutboxHash = outboxBeforeCrash.payloadHash;

      // Pre-crash print never ran before power loss.
      expect(printer.printedBitmaps, isEmpty);
      expect(renderer.renderedDocuments, isEmpty);

      // Verify WAL sidecar holds uncheckpointed frames, then snapshot the live
      // unclosed DB + sidecars to `recoveredFile` without calling `.close()`.
      final walFile = File('${dbFile.path}-wal');
      expect(walFile.existsSync(), isTrue);
      expect(walFile.lengthSync(), greaterThan(0));

      dbFile.copySync(recoveredFile.path);
      for (final suffix in const <String>['-wal', '-shm', '-journal']) {
        final sidecar = File('${dbFile.path}$suffix');
        if (sidecar.existsSync()) {
          sidecar.copySync('${recoveredFile.path}$suffix');
        }
      }

      // Phase 2: Cold restart against the uncheckpointed crash snapshot.
      final dbAfterRestart = AppDatabase(NativeDatabase(recoveredFile));
      addTearDown(dbAfterRestart.close);

      final integrityRow = await dbAfterRestart
          .customSelect('PRAGMA integrity_check')
          .getSingle();
      expect(integrityRow.data.values.single, 'ok');

      final salesAfter = await dbAfterRestart
          .select(dbAfterRestart.sales)
          .get();
      expect(salesAfter, hasLength(1));
      expect(salesAfter.single.id, committedSaleId);
      expect(salesAfter.single.invoiceNo, committedInvoiceNo);
      expect(salesAfter.single.total, 15000);

      final movementsAfter = await dbAfterRestart
          .select(dbAfterRestart.localStockMovements)
          .get();
      expect(movementsAfter, hasLength(1));
      expect(movementsAfter.single.quantityMilli, -3000);

      final stockReader = StockReader(dbAfterRestart);
      expect(
        await stockReader.available(
          branchId: kE2eBranchId,
          productId: kE2eProductMilkId,
        ),
        497000,
      );

      final outboxAfter = await (dbAfterRestart.select(
        dbAfterRestart.syncOutbox,
      )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
      expect(outboxAfter, hasLength(2)); // seq 1: shift, seq 2: sale
      expect(outboxAfter[0].seq, 1);
      expect(outboxAfter[1].seq, 2);
      expect(outboxAfter[1].docId, committedSaleId);
      expect(outboxAfter[1].prevHash, outboxAfter[0].payloadHash);
      expect(outboxAfter[1].payloadHash, expectedOutboxHash);

      // Verify SalesHistoryScreen renders the recovered invoice on cold boot
      // and no receipt was printed prior to the operator reprint.
      expect(printer.printedBitmaps, isEmpty);
      await $.pumpWidgetAndSettle(
        buildPosE2eApp(
          db: dbAfterRestart,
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
      expect(
        find.byKey(Key('sale_history_card_$committedSaleId')),
        findsOneWidget,
      );

      // Reprinting the recovered sale prints a watermarked copy (`نسخة`) and
      // never duplicates `sales` or `sync_outbox`.
      final printerService = SaleReceiptPrinterService(
        db: dbAfterRestart,
        salesService: SalesService(
          dbAfterRestart,
          now: clock,
          enabledModules: () => AppModule.all,
        ),
        settingsRepository: DriftLocalSettingsRepository(dbAfterRestart),
        renderer: renderer,
        printer: printer,
      );
      final reprint = await printerService.reprintSaleById(committedSaleId);
      expect(reprint.isPrinted, isTrue);
      expect(reprint.isCopy, isTrue);
      expect(reprint.document?.bannerText, 'نسخة');
      expect(printer.printedBitmaps, hasLength(1));
      expect(
        await dbAfterRestart.select(dbAfterRestart.sales).get(),
        hasLength(1),
      );
      expect(
        await dbAfterRestart.select(dbAfterRestart.syncOutbox).get(),
        hasLength(2),
      );
    },
  );
}
