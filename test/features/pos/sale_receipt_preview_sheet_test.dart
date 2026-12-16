import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/sale_receipt_preview_sheet.dart';

const _nowMs = 1765879200000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _cashierId = '01J0000000MEMBER0000000002';

class _StubReceiptRenderer extends ReceiptRenderer {
  final List<ReceiptDocument> printedDocs = <ReceiptDocument>[];

  @override
  Future<ReceiptRasterResult> renderDocument(
    ReceiptDocument document, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    printedDocs.add(document);
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: 384,
      heightPx: 480,
      renderDuration: const Duration(milliseconds: 5),
    );
  }
}

const _sampleCommittedSale = CommittedSale(
  id: '01J0000000SALE000000000001',
  invoiceNo: 'POS1-20261216-0007',
  branchId: _branchId,
  deviceId: _deviceId,
  deviceSeq: 7,
  deviceTimeMs: _nowMs,
  businessDay: '20261216',
  createdBy: _cashierId,
  customerId: kCashCustomerId,
  customerName: kCashCustomerName,
  pricesIncludeVat: true,
  subTotal: 15000,
  discount: 1000,
  invoiceDiscount: 1000,
  tax: 1719,
  total: 14000,
  paidTotal: 20000,
  changeDue: 6000,
  items: <SaleLineSnapshot>[
    SaleLineSnapshot(
      lineNo: 1,
      productId: '01J0000000PR0DVCT000000001',
      productName: 'لبن جهينة 1 لتر',
      unitName: 'قطعة',
      unitFactorMilli: 1000,
      quantityMilli: 2000,
      baseQuantityMilli: 2000,
      unitPrice: 7500,
      unitCost: 6000,
      costPrice: 6000,
      priceOverridden: false,
      lineDiscount: 1000,
      vatRateBp: 1400,
      lineGross: 15000,
      lineNet: 14000,
      lineTax: 1719,
      lineTotal: 14000,
      trackStock: true,
    ),
  ],
  payments: <SalePaymentSnapshot>[
    SalePaymentSnapshot(
      lineNo: 1,
      method: SalePaymentMethod.cash,
      amount: 20000,
    ),
  ],
  syncStatus: 'pending',
);

Future<void> _seedStoreAndMember(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل',
          tradeName: 'ماركت تسهيل',
          taxRegistrationNo: const Value('456-789-123'),
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: _branchId,
          name: 'فرع المعادي',
          code: 'MAADI',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _cashierId,
          displayName: 'سارة محمود',
          roleId: 'cashier',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
}

void main() {
  group('SaleReceiptPreviewSheet (TAS2-24)', () {
    testWidgets(
      'displays 58mm copy preview with نسخة banner, handles outOfPaper '
      'clearly, and prints copy cleanly on retry',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedStoreAndMember(db);

        final renderer = _StubReceiptRenderer();
        final printer = FakeReceiptPrinter(
          simulatedStatus: ReceiptPrinterStatus.outOfPaper,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              receiptRendererProvider.overrideWithValue(renderer),
              receiptPrinterProvider.overrideWithValue(printer),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const Scaffold(
                body: SaleReceiptPreviewSheet(sale: _sampleCommittedSale),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('receipt_copy_banner')), findsOneWidget);
        expect(find.text('*** نسخة ***'), findsOneWidget);
        expect(find.text('ماركت تسهيل'), findsOneWidget);
        expect(find.textContaining('سارة محمود'), findsOneWidget);
        expect(
          find.byKey(const Key('receipt_printer_status_badge')),
          findsOneWidget,
        );
        expect(find.textContaining('نفاد الورق'), findsOneWidget);

        // Attempt print while out of paper -> shows clear error + saved notice.
        await tester.tap(find.byKey(const Key('receipt_preview_print_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('receipt_preview_error_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('الفاتورة محفوظة'), findsOneWidget);
        expect(printer.printedBitmaps, isEmpty);

        // Reload paper -> refresh status -> tap `طباعة نسخة` -> succeeds!
        printer.simulatedStatus = ReceiptPrinterStatus.ready;
        await tester.tap(
          find.byKey(const Key('receipt_preview_refresh_status')),
        );
        await tester.pumpAndSettle();
        expect(find.text('جاهزة للطباعة'), findsOneWidget);

        await tester.tap(find.byKey(const Key('receipt_preview_print_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('receipt_preview_success_banner')),
          findsOneWidget,
        );
        expect(printer.printedBitmaps, hasLength(1));
        expect(renderer.printedDocs.single.bannerText, 'نسخة');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
