import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/sales/data/sales_service.dart';

import '../../goldens/harness.dart';
import '../../helpers/test_env.dart';

ReceiptDocument _receiptForCommittedSale(SaleResult saleResult) {
  final sale = saleResult.sale;
  final lines = [
    for (final item in saleResult.items)
      ReceiptLine(
        name: item.productName,
        quantityMilli: (item.quantity * 1000).round(),
        unitPricePiastres: item.unitPrice,
        lineTotalPiastres: item.total,
      ),
  ];
  return ReceiptDocument(
    storeName: 'سوبر ماركت تسهيل',
    invoiceNo: sale.invoiceNumber,
    dateTime: sale.createdAt.toIso8601String().substring(0, 16),
    lines: lines,
    subtotalPiastres: sale.subTotal,
    discountPiastres: sale.discount,
    vatPiastres: sale.tax,
    totalPiastres: sale.total,
    paidPiastres: sale.total,
    qrData: 'tashil://inv/${sale.invoiceNumber}?total=${sale.total}',
  );
}

/// Canonical commit-then-print POS helper (`docs/decisions.md` #10):
/// 1) Commit sale, items, movements, and outbox atomically in SQLite.
/// 2) Render and print receipt; any [PrinterException] lets the caller retry
///    printing using the already-committed [SaleResult] without re-running
///    [SalesService.createSale].
///
/// NOTE: Test-only harness helper while the Step 11 POS checkout coordinator is
/// not yet built; replace with the production checkout flow once Step 11
/// (`TAS2-67`) lands so this invariant is enforced directly against production
/// checkout code.
Future<SaleResult> _commitThenPrint({
  required TestEnv env,
  required SaleDraft draft,
  required ReceiptRenderer renderer,
  required ReceiptPrinter printer,
}) async {
  final committed = await env.sales.createSale(draft);
  await renderer.renderAndPrint(
    document: _receiptForCommittedSale(committed),
    printer: printer,
  );
  return committed;
}

void main() {
  late TestEnv env;

  setUpAll(loadCairoFont);

  setUp(() => env = TestEnv());
  tearDown(() => env.dispose());

  group('FakePrinter commit-then-print safety (TAS2-101)', () {
    testWidgets('outOfPaper never duplicates or loses sale on retry', (
      tester,
    ) async {
      final product = await env.productWithStock(
        name: 'سكر أبيض 1 كجم',
        price: 4550,
        stock: 10,
      );
      final fakePrinter = FakeReceiptPrinter()
        ..failOnceWith(ReceiptPrinterStatus.outOfPaper);
      const renderer = ReceiptRenderer();

      SaleResult? committed;
      Object? capturedError;
      await tester.runAsync(() async {
        try {
          committed = await _commitThenPrint(
            env: env,
            draft: SaleDraft(
              lines: [SaleLine(productId: product.id, quantity: 3)],
            ),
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
      final salesAfterFailure = await env.db.select(env.db.sales).get();
      expect(salesAfterFailure, hasLength(1));
      final savedSale = salesAfterFailure.single;
      final savedItems = await env.sales.itemsOf(savedSale.id);
      final outboxAfterFailure = await env.outbox.nextBatch();
      expect((await env.products.getById(product.id)).currentStock, 7);
      expect(
        outboxAfterFailure.where((e) => e.entityType == EntityType.sale),
        hasLength(1),
      );

      // Retry printing the committed sale: print-only, never calls createSale!
      await tester.runAsync(() async {
        await renderer.renderAndPrint(
          document: _receiptForCommittedSale(SaleResult(savedSale, savedItems)),
          printer: fakePrinter,
        );
      });

      expect(fakePrinter.printedBitmaps, hasLength(1));
      expect(fakePrinter.cutCount, 1);

      // DB state remains strictly single-committed (zero duplicate sale/outbox).
      final salesAfterRetry = await env.db.select(env.db.sales).get();
      final outboxAfterRetry = await env.outbox.nextBatch();
      expect(salesAfterRetry, hasLength(1));
      expect(salesAfterRetry.single.localUuid, savedSale.localUuid);
      expect((await env.products.getById(product.id)).currentStock, 7);
      expect(
        outboxAfterRetry.where((e) => e.entityType == EntityType.sale),
        hasLength(1),
      );
    });

    testWidgets(
      'overheat failure across multiple attempts keeps sale intact and '
      'succeeds cleanly once printer cools',
      (tester) async {
        final product = await env.productWithStock(
          name: 'شاي ناعم 250 جم',
          price: 6500,
          stock: 8,
        );
        final fakePrinter = FakeReceiptPrinter(
          simulatedStatus: ReceiptPrinterStatus.overheat,
        );
        const renderer = ReceiptRenderer();

        await tester.runAsync(() async {
          await expectLater(
            _commitThenPrint(
              env: env,
              draft: SaleDraft(
                lines: [SaleLine(productId: product.id, quantity: 2)],
              ),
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

        final savedSale = (await env.db.select(env.db.sales).get()).single;
        final savedItems = await env.sales.itemsOf(savedSale.id);
        final doc = _receiptForCommittedSale(SaleResult(savedSale, savedItems));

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
        expect(await env.db.select(env.db.sales).get(), hasLength(1));
        expect((await env.products.getById(product.id)).currentStock, 6);
        expect(
          (await env.outbox.nextBatch()).where(
            (e) => e.entityType == EntityType.sale,
          ),
          hasLength(1),
        );
      },
    );
  });
}
