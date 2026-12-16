import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/sale_receipt_printer_service.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';

const _nowMs = 1765879200000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _managerId = '01J0000000MEMBER0000000001';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';

class _RecordingReceiptRenderer extends ReceiptRenderer {
  final List<ReceiptDocument> documents = <ReceiptDocument>[];
  bool throwOnRender = false;

  @override
  Future<ReceiptRasterResult> renderDocument(
    ReceiptDocument document, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    if (throwOnRender) {
      throw StateError('Simulated bitmap encoding error');
    }
    documents.add(document);
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: 384,
      heightPx: 520,
      renderDuration: const Duration(milliseconds: 6),
    );
  }
}

Future<CommittedSale> _seedAndCommitSampleSale(
  AppDatabase db, {
  bool pricesIncludeVat = true,
  int invoiceDiscount = 500,
}) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'سوبر ماركت تسهيل',
          taxRegistrationNo: const Value('456-789-123'),
          commercialRegisterNo: const Value('98765'),
          addressJson: const Value(
            '{"governorate":"القاهرة","regionCity":"المعادي",'
            '"street":"شارع 9","buildingNumber":"14"}',
          ),
          receiptHeader: const Value('أهلاً بكم في تسهيل'),
          receiptFooter: const Value('شكراً لتسوقكم — الاستبدال خلال 14 يوم'),
          pricesIncludeVat: Value(pricesIncludeVat),
          defaultVatRateBp: const Value(1400),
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
          phone: const Value('0223581234'),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.syncState)
      .insert(
        SyncStateCompanion.insert(
          key: SyncStateKeys.invoicePrefix,
          value: 'POS1',
          updatedAt: _nowMs,
        ),
        mode: InsertMode.insertOrReplace,
      );

  for (final role in kSystemRoles) {
    await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            id: role.id,
            name: role.name,
            isSystem: const Value(true),
            permissionsJson: Value(
              '[${role.permissions.map((p) => '"$p"').join(',')}]',
            ),
            maxDiscountBp: Value(role.maxDiscountBp),
            revision: 1,
            createdAt: _nowMs,
            updatedAt: _nowMs,
          ),
        );
  }
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _cashierId,
          displayName: 'سارة محمود',
          roleId: SystemRoleId.cashier,
          branchIdsJson: const Value('["$_branchId"]'),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _managerId,
          displayName: 'أحمد المدير',
          roleId: SystemRoleId.owner,
          branchIdsJson: const Value('["$_branchId"]'),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  await db
      .into(db.shifts)
      .insert(
        ShiftsCompanion.insert(
          id: '01J0000000SH1FT00000000001',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 0,
          deviceTime: _nowMs,
          businessDay: '20261216',
          createdBy: _cashierId,
          payloadHash: 'seed_shift_hash',
          cashierName: 'سارة محمود',
          openingCash: 0,
        ),
      );

  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitPiece,
          name: 'قطعة',
          decimals: const Value(0),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodMilk,
          name: 'لبن جهينة 1 لتر',
          baseUnitId: _unitPiece,
          sellingPrice: 4500,
          costPrice: const Value(3500),
          allowNegativeStock: const Value(true),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: kCashCustomerId,
          name: kCashCustomerName,
          phone: '',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  final salesService = SalesService(
    db,
    enabledModules: () => AppModule.all,
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
  );
  return await salesService.commitSale(
    branchId: _branchId,
    deviceId: _deviceId,
    createdBy: _cashierId,
    approvedBy: invoiceDiscount > 0 ? _managerId : null,
    lines: const <SaleLineInput>[
      SaleLineInput(productId: _prodMilk, quantityMilli: 2000),
    ],
    invoiceDiscount: invoiceDiscount,
    payments: <SalePaymentInput>[
      SalePaymentInput(
        method: SalePaymentMethod.cash,
        amount: pricesIncludeVat ? 10000 : 15000,
      ),
    ],
    pricesIncludeVat: pricesIncludeVat,
  );
}

void main() {
  group('SaleReceiptPrinterService (TAS2-24)', () {
    test(
      'original receipt includes all store details, original cashier, items, '
      'discount, VAT, total, paid, change, and QR; reprintById adds نسخة '
      'watermark without duplicating sale',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final sale = await _seedAndCommitSampleSale(db);
        final salesService = SalesService(db);
        final settingsRepo = DriftLocalSettingsRepository(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = FakeReceiptPrinter();

        final service = SaleReceiptPrinterService(
          db: db,
          salesService: salesService,
          settingsRepository: settingsRepo,
          renderer: renderer,
          printer: printer,
        );

        // 1) Initial original print.
        final originalRes = await service.printSale(
          sale,
          respectAutoPrint: true,
        );
        expect(originalRes.isPrinted, isTrue);
        expect(originalRes.isCopy, isFalse);
        expect(printer.printedBitmaps, hasLength(1));
        expect(printer.cutCount, 1);

        final originalDoc = originalRes.document!;
        expect(originalDoc.storeName, 'سوبر ماركت تسهيل');
        expect(originalDoc.storeSubtitle, contains('أهلاً بكم في تسهيل'));
        expect(originalDoc.storeSubtitle, contains('فرع المعادي'));
        expect(originalDoc.storeSubtitle, contains('0223581234'));
        expect(originalDoc.storeSubtitle, contains('456-789-123'));
        expect(originalDoc.storeSubtitle, contains('س.ت 98765'));
        expect(originalDoc.bannerText, isNull);
        expect(originalDoc.invoiceNo, sale.invoiceNo);
        expect(originalDoc.cashierName, 'سارة محمود');
        expect(originalDoc.lines, hasLength(1));
        expect(originalDoc.lines.first.name, 'لبن جهينة 1 لتر (قطعة)');
        expect(originalDoc.subtotalPiastres, 9000);
        expect(originalDoc.discountPiastres, 500);
        expect(originalDoc.vatPiastres, sale.tax);
        expect(originalDoc.vatLabel, 'يشمل ضريبة ق.م');
        expect(originalDoc.totalPiastres, 8500);
        expect(originalDoc.paidPiastres, 10000);
        expect(originalDoc.changePiastres, 1500);
        expect(originalDoc.footer, contains('نقدي 100.00'));
        expect(originalDoc.footer, contains('الاستبدال خلال 14 يوم'));
        expect(originalDoc.qrData, contains(sale.invoiceNo));

        // 2) Reprint old invoice by ID (even with different fallback cashier):
        //    keeps original cashier 'سارة محمود' and marks banner 'نسخة'.
        final reprintRes = await service.reprintSaleById(
          sale.id,
          fallbackCashierName: 'أحمد المدير',
        );
        expect(reprintRes.isPrinted, isTrue);
        expect(reprintRes.isCopy, isTrue);
        expect(reprintRes.document!.bannerText, 'نسخة');
        expect(reprintRes.document!.cashierName, 'سارة محمود');
        expect(printer.printedBitmaps, hasLength(2));

        // Database still has exactly 1 immutable sale row.
        expect(await db.select(db.sales).get(), hasLength(1));
      },
    );

    test('VAT-exclusive sale uses non-inclusive VAT label', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final sale = await _seedAndCommitSampleSale(
        db,
        pricesIncludeVat: false,
        invoiceDiscount: 0,
      );
      final service = SaleReceiptPrinterService(
        db: db,
        salesService: SalesService(db),
        settingsRepository: DriftLocalSettingsRepository(db),
        renderer: _RecordingReceiptRenderer(),
        printer: FakeReceiptPrinter(),
      );

      final doc = await service.buildDocumentForSale(sale);
      expect(doc.vatLabel, 'ضريبة ق.م');
      expect(doc.vatPiastres, greaterThan(0));
    });

    test('pre-flight checks report Arabic errors for printer faults '
        'while keeping sale saved', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final sale = await _seedAndCommitSampleSale(db);
      final renderer = _RecordingReceiptRenderer();
      final printer = FakeReceiptPrinter();
      final service = SaleReceiptPrinterService(
        db: db,
        salesService: SalesService(db),
        settingsRepository: DriftLocalSettingsRepository(db),
        renderer: renderer,
        printer: printer,
      );

      for (final fault in const <ReceiptPrinterStatus>[
        ReceiptPrinterStatus.outOfPaper,
        ReceiptPrinterStatus.coverOpen,
        ReceiptPrinterStatus.overheat,
        ReceiptPrinterStatus.offline,
      ]) {
        printer.simulatedStatus = fault;
        final res = await service.printSale(sale);
        expect(res.isFailed, isTrue);
        expect(res.printerStatus, fault);
        expect(res.errorMessageAr, fault.labelAr);
        expect(res.retryable, isTrue);
        // Pre-flight caught hardware issue before rasterizing/sending bitmap.
        expect(renderer.documents, isEmpty);
        expect(printer.printedBitmaps, isEmpty);
      }

      // Sale stays untouched in Drift and prints cleanly once printer is ready.
      expect(await db.select(db.sales).get(), hasLength(1));
      printer.simulatedStatus = ReceiptPrinterStatus.ready;
      final recovered = await service.printSale(sale);
      expect(recovered.isPrinted, isTrue);
      expect(printer.printedBitmaps, hasLength(1));
      expect(await db.select(db.sales).get(), hasLength(1));
    });

    test(
      'respects autoPrintReceipt=false for initial auto-print while allowing '
      'manual reprint',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final sale = await _seedAndCommitSampleSale(db);
        final settingsRepo = DriftLocalSettingsRepository(db);
        await settingsRepo.setAutoPrintReceipt(enabled: false);

        final printer = FakeReceiptPrinter();
        final service = SaleReceiptPrinterService(
          db: db,
          salesService: SalesService(db),
          settingsRepository: settingsRepo,
          renderer: _RecordingReceiptRenderer(),
          printer: printer,
        );

        final autoRes = await service.printSale(sale, respectAutoPrint: true);
        expect(autoRes.isSkippedAutoPrint, isTrue);
        expect(printer.printedBitmaps, isEmpty);

        // Manual print still succeeds.
        final manualRes = await service.printSale(sale);
        expect(manualRes.isPrinted, isTrue);
        expect(printer.printedBitmaps, hasLength(1));
      },
    );

    test('handles missing saleId and render exceptions safely', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final sale = await _seedAndCommitSampleSale(db);
      final renderer = _RecordingReceiptRenderer()..throwOnRender = true;
      final service = SaleReceiptPrinterService(
        db: db,
        salesService: SalesService(db),
        settingsRepository: DriftLocalSettingsRepository(db),
        renderer: renderer,
        printer: FakeReceiptPrinter(),
      );

      final missing = await service.reprintSaleById(
        '01J0000000M1SS1NG000000001',
      );
      expect(missing.isFailed, isTrue);
      expect(missing.retryable, isFalse);

      final renderFail = await service.printSale(sale);
      expect(renderFail.isFailed, isTrue);
      expect(renderFail.errorMessageAr, contains('الفاتورة محفوظة'));
    });
  });
}
