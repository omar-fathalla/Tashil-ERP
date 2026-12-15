import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';

import '../../goldens/harness.dart';

const String _branchId = '01J0000000BRANCH0000000001';
const String _unitId = '01J000000000000000000000U1';
const int _baseTimeMs = 1700000000000;

class _CommittedSale {
  const new({
    required this.saleId,
    required this.invoiceNumber,
    required this.productName,
    required this.quantityMilli,
    required this.unitPricePiastres,
    required this.totalPiastres,
  });

  final String saleId;
  final String invoiceNumber;
  final String productName;
  final int quantityMilli;
  final int unitPricePiastres;
  final int totalPiastres;
}

ReceiptDocument _receiptForCommittedSale(_CommittedSale sale) {
  return ReceiptDocument(
    storeName: 'سوبر ماركت تسهيل',
    invoiceNo: sale.invoiceNumber,
    dateTime: '2026-12-15 10:30',
    lines: [
      ReceiptLine(
        name: sale.productName,
        quantityMilli: sale.quantityMilli,
        unitPricePiastres: sale.unitPricePiastres,
        lineTotalPiastres: sale.totalPiastres,
      ),
    ],
    subtotalPiastres: sale.totalPiastres,
    vatPiastres: 0,
    totalPiastres: sale.totalPiastres,
    paidPiastres: sale.totalPiastres,
    qrData: 'tashil://inv/${sale.invoiceNumber}?total=${sale.totalPiastres}',
  );
}

Future<String> _seedProductWithStock(
  AppDatabase db, {
  required String name,
  required int pricePiastres,
  required int stockMilli,
}) async {
  final ulids = UlidFactory();
  final productId = ulids.next(_baseTimeMs);
  await db
      .into(db.units)
      .insertOnConflictUpdate(
        UnitsCompanion.insert(
          id: _unitId,
          name: 'قطعة',
          revision: 1,
          createdAt: _baseTimeMs,
          updatedAt: _baseTimeMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: productId,
          name: name,
          baseUnitId: _unitId,
          sellingPrice: pricePiastres,
          revision: 1,
          createdAt: _baseTimeMs,
          updatedAt: _baseTimeMs,
        ),
      );
  await db
      .into(db.stockSnapshot)
      .insert(
        StockSnapshotCompanion.insert(
          branchId: _branchId,
          productId: productId,
          quantityMilli: Value(stockMilli),
          updatedAt: _baseTimeMs,
        ),
      );
  return productId;
}

Future<int> _availableStockMilli(AppDatabase db, String productId) async {
  final snap =
      await (db.select(db.stockSnapshot)..where(
            (t) => t.branchId.equals(_branchId) & t.productId.equals(productId),
          ))
          .getSingleOrNull();
  final appliedSeq = snap?.appliedSeq ?? 0;
  final movements =
      await (db.select(db.localStockMovements)..where(
            (t) =>
                t.branchId.equals(_branchId) &
                t.productId.equals(productId) &
                t.deviceSeq.isBiggerThanValue(appliedSeq),
          ))
          .get();
  var total = snap?.quantityMilli ?? 0;
  for (final m in movements) {
    total += m.quantityMilli;
  }
  return total;
}

/// Canonical commit-then-print POS helper (`docs/decisions.md` #10):
/// 1) Commit local stock movement and §6.3 `sync_outbox` row atomically in
///    one SQLite transaction.
/// 2) Render and print receipt; any [PrinterException] lets the caller retry
///    printing using the already-committed sale without re-committing.
///
/// NOTE: Test-only harness helper while the Step 11 POS checkout coordinator is
/// not yet built; replace with the production checkout flow once Step 11
/// (`TAS2-67`) lands so this invariant is enforced directly against production
/// checkout code.
Future<_CommittedSale> _commitThenPrint({
  required AppDatabase db,
  required String productId,
  required String productName,
  required int quantityMilli,
  required int unitPricePiastres,
  required ReceiptRenderer renderer,
  required ReceiptPrinter printer,
}) async {
  final ulids = UlidFactory();
  final saleId = ulids.next(_baseTimeMs + 1000);
  final moveId = ulids.next(_baseTimeMs + 1001);
  final totalPiastres = (unitPricePiastres * quantityMilli) ~/ 1000;

  late final _CommittedSale committed;
  await db.transaction(() async {
    final seqRow = await (db.select(
      db.syncState,
    )..where((t) => t.key.equals('next_seq'))).getSingleOrNull();
    final seq = int.tryParse(seqRow?.value ?? '') ?? 1;
    final hashRow = await (db.select(
      db.syncState,
    )..where((t) => t.key.equals('last_hash'))).getSingleOrNull();
    final prevHash = hashRow?.value ?? '';

    final invoiceNumber = 'D1-20261215-${seq.toString().padLeft(4, '0')}';
    final payloadJson = canonicalJson(<String, Object?>{
      'id': saleId,
      'invoiceNumber': invoiceNumber,
      'branchId': _branchId,
      'deviceSeq': seq,
      'totalPiastres': totalPiastres,
    });
    final payloadHash = sha256Hex(payloadJson);

    await db
        .into(db.localStockMovements)
        .insert(
          LocalStockMovementsCompanion.insert(
            id: moveId,
            branchId: _branchId,
            productId: productId,
            quantityMilli: -quantityMilli,
            sourceType: 'SALE',
            sourceId: saleId,
            lineNo: 1,
            deviceSeq: seq,
            deviceTime: _baseTimeMs,
          ),
        );
    await db
        .into(db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            seq: Value(seq),
            docType: 'sale',
            collection: 'sales',
            docId: saleId,
            payloadJson: payloadJson,
            payloadHash: payloadHash,
            prevHash: prevHash,
            createdAt: _baseTimeMs,
          ),
        );
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'next_seq',
            value: '${seq + 1}',
            updatedAt: _baseTimeMs,
          ),
        );
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'last_hash',
            value: payloadHash,
            updatedAt: _baseTimeMs,
          ),
        );

    committed = _CommittedSale(
      saleId: saleId,
      invoiceNumber: invoiceNumber,
      productName: productName,
      quantityMilli: quantityMilli,
      unitPricePiastres: unitPricePiastres,
      totalPiastres: totalPiastres,
    );
  });

  await renderer.renderAndPrint(
    document: _receiptForCommittedSale(committed),
    printer: printer,
  );
  return committed;
}

void main() {
  late AppDatabase db;

  setUpAll(loadCairoFont);

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('FakePrinter commit-then-print safety (TAS2-101)', () {
    testWidgets('outOfPaper never duplicates or loses sale on retry', (
      tester,
    ) async {
      final productId = await _seedProductWithStock(
        db,
        name: 'سكر أبيض 1 كجم',
        pricePiastres: 4550,
        stockMilli: 10000,
      );
      final fakePrinter = FakeReceiptPrinter()
        ..failOnceWith(ReceiptPrinterStatus.outOfPaper);
      const renderer = ReceiptRenderer();

      _CommittedSale? committed;
      Object? capturedError;
      await tester.runAsync(() async {
        try {
          committed = await _commitThenPrint(
            db: db,
            productId: productId,
            productName: 'سكر أبيض 1 كجم',
            quantityMilli: 3000,
            unitPricePiastres: 4550,
            renderer: renderer,
            printer: fakePrinter,
          );
        } on Object catch (error) {
          capturedError = error;
        }
      });

      // Print failed with outOfPaper before any bitmap reached printer.
      expect(
        capturedError,
        isA<PrinterException>().having(
          (e) => e.status,
          'status',
          ReceiptPrinterStatus.outOfPaper,
        ),
      );
      expect(fakePrinter.printedBitmaps, isEmpty);
      expect(committed, isNull);

      // Sale WAS committed locally before print failure: never lost!
      final outboxAfterFailure = await db.select(db.syncOutbox).get();
      final saleOutbox = outboxAfterFailure
          .where((e) => e.docType == 'sale')
          .toList();
      expect(saleOutbox, hasLength(1));
      expect(await _availableStockMilli(db, productId), 7000);

      final savedRow = saleOutbox.single;
      final savedSale = _CommittedSale(
        saleId: savedRow.docId,
        invoiceNumber: 'D1-20261215-0001',
        productName: 'سكر أبيض 1 كجم',
        quantityMilli: 3000,
        unitPricePiastres: 4550,
        totalPiastres: 13650,
      );

      // Retry printing the committed sale: print-only, never re-commits!
      await tester.runAsync(() async {
        await renderer.renderAndPrint(
          document: _receiptForCommittedSale(savedSale),
          printer: fakePrinter,
        );
      });

      expect(fakePrinter.printedBitmaps, hasLength(1));
      expect(fakePrinter.cutCount, 1);

      // DB state remains strictly single-committed (zero duplicate outbox).
      final outboxAfterRetry = await db.select(db.syncOutbox).get();
      expect(outboxAfterRetry.where((e) => e.docType == 'sale'), hasLength(1));
      expect(outboxAfterRetry.single.docId, savedRow.docId);
      expect(await _availableStockMilli(db, productId), 7000);
    });

    testWidgets(
      'overheat failure across multiple attempts keeps sale intact and '
      'succeeds cleanly once printer cools',
      (tester) async {
        final productId = await _seedProductWithStock(
          db,
          name: 'شاي ناعم 250 جم',
          pricePiastres: 6500,
          stockMilli: 8000,
        );
        final fakePrinter = FakeReceiptPrinter(
          simulatedStatus: ReceiptPrinterStatus.overheat,
        );
        const renderer = ReceiptRenderer();

        await tester.runAsync(() async {
          await expectLater(
            _commitThenPrint(
              db: db,
              productId: productId,
              productName: 'شاي ناعم 250 جم',
              quantityMilli: 2000,
              unitPricePiastres: 6500,
              renderer: renderer,
              printer: fakePrinter,
            ),
            throwsA(
              isA<PrinterException>().having(
                (e) => e.status,
                'status',
                ReceiptPrinterStatus.overheat,
              ),
            ),
          );
        });

        final savedRow = (await db.select(db.syncOutbox).get()).single;
        final doc = _receiptForCommittedSale(
          _CommittedSale(
            saleId: savedRow.docId,
            invoiceNumber: 'D1-20261215-0001',
            productName: 'شاي ناعم 250 جم',
            quantityMilli: 2000,
            unitPricePiastres: 6500,
            totalPiastres: 13000,
          ),
        );

        // Still overheated on first retry: throws again without touching DB.
        await tester.runAsync(() async {
          await expectLater(
            renderer.renderAndPrint(document: doc, printer: fakePrinter),
            throwsA(
              isA<PrinterException>().having(
                (e) => e.status,
                'status',
                ReceiptPrinterStatus.overheat,
              ),
            ),
          );
        });
        expect(fakePrinter.printedBitmaps, isEmpty);

        // Cooldown complete: retry print succeeds cleanly, then reprint works.
        fakePrinter.simulatedStatus = ReceiptPrinterStatus.ready;
        await tester.runAsync(() async {
          await renderer.renderAndPrint(document: doc, printer: fakePrinter);
          await renderer.renderAndPrint(document: doc, printer: fakePrinter);
        });

        expect(fakePrinter.printedBitmaps, hasLength(2));
        expect(fakePrinter.cutCount, 2);
        expect(await db.select(db.localStockMovements).get(), hasLength(1));
        expect(await _availableStockMilli(db, productId), 6000);
        expect(
          (await db.select(db.syncOutbox).get()).where(
            (e) => e.docType == 'sale',
          ),
          hasLength(1),
        );
      },
    );
  });
}
