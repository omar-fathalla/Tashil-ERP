import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/eta/eta_qr_helper.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';
import 'package:tashil_erp/core/sync/pull_worker.dart';
import 'package:tashil_erp/features/pos/data/sale_receipt_printer_service.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_receipt_builder.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';

class _FakeEtaPullSource implements SyncPullSource {
  new(this.etaDocs);

  final List<PullDocument> etaDocs;

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => null;

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      null;

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    if (spec.collection != 'etaDocuments') {
      return const PullPage(documents: <PullDocument>[], hasMore: false);
    }
    return PullPage(
      documents: etaDocs,
      hasMore: false,
      lastCursor: etaDocs.isEmpty ? null : etaDocs.last.cursor,
    );
  }
}

void main() {
  group('ETA e-Receipt Dart vectors, PullWorker & receipt builder', () {
    test('matches shared/test-vectors/eta.json formatting and QR strings', () {
      final raw = File('shared/test-vectors/eta.json').readAsStringSync();
      final vectors = jsonDecode(raw) as Map<String, Object?>;

      for (final row
          in (vectors['piastresFormat']! as List<Object?>)
              .cast<Map<String, Object?>>()) {
        expect(
          formatPiastresEtaDecimal(row['piastres']! as int),
          row['expected'],
        );
      }
      for (final row
          in (vectors['milliFormat']! as List<Object?>)
              .cast<Map<String, Object?>>()) {
        expect(formatMilliEtaDecimal(row['milli']! as int), row['expected']);
      }
      for (final row
          in (vectors['basisPointsFormat']! as List<Object?>)
              .cast<Map<String, Object?>>()) {
        expect(formatBasisPointsEtaDecimal(row['bp']! as int), row['expected']);
      }
      for (final row
          in (vectors['qrDateTime']! as List<Object?>)
              .cast<Map<String, Object?>>()) {
        expect(
          formatEtaQrDateTime(row['fullUtc']! as String),
          row['expectedQr'],
        );
      }

      for (final receipt
          in (vectors['receipts']! as List<Object?>)
              .cast<Map<String, Object?>>()) {
        final input = receipt['input']! as Map<String, Object?>;
        final qr = buildEtaQrString(
          environment: input['environment']! as String,
          uuid: receipt['expectedUuid']! as String,
          dateTimeIssuedUtc: input['dateTimeIssuedUtc']! as String,
          totalPiastres: input['totalPiastres']! as int,
          issuerRin: input['sellerRin']! as String,
        );
        expect(
          qr,
          receipt['expectedQrUrl'],
          reason: receipt['name']! as String,
        );
      }

      expect(sanitizeEtaInternalId('INV/01 #2', 'fb'), 'INV_01__2');
      expect(sanitizeEtaInternalId('   ', 'fb-1'), 'fb-1');
    });

    test('PullWorker syncs etaDocuments into eta_receipt_status', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      const etaUuid =
          '2a816392cec9a21462c7ff9863476b5cc1b924a9fa6dffa949f3475c15391a8e';
      const etaQr =
          'https://preprod.invoicing.eta.gov.eg/receipts/search/$etaUuid'
          '/share/2026-12-17T10:15Z#Total:114.00,IssuerRIN:123456789';

      final worker = PullWorker(
        db,
        source: _FakeEtaPullSource(const <PullDocument>[
          PullDocument(
            id: 'SUNMI01-20261217-0001',
            revision: 1,
            createdAtMs: 1700000000000,
            updatedAtMs: 1700000005000,
            data: <String, Object?>{
              'branchId': '01J000000000000000000000B1',
              'saleId': '01J000000000000000000000S1',
              'docType': 'receipt',
              'etaReceiptType': 's',
              'status': 'valid',
              'etaUuid': etaUuid,
              'qrUrl': etaQr,
              'errors': <Object?>[],
            },
          ),
          PullDocument(
            id: 'SUNMI01-20261217-0002',
            revision: 1,
            createdAtMs: 1700000000000,
            updatedAtMs: 1700000006000,
            data: <String, Object?>{
              'branchId': '01J000000000000000000000B1',
              'saleId': '01J000000000000000000000S2',
              'docType': 'receipt',
              'etaReceiptType': 's',
              'status': 'invalid',
              'errors': <Map<String, Object?>>[
                <String, Object?>{
                  'code': 'MISSING_ETA_ITEM_CODE',
                  'message': 'Line 1 is missing EGS code.',
                },
              ],
            },
          ),
        ]),
      );

      final summary = await worker.pullAll(
        companyId: '01J000000000000000000000C1',
        branchId: '01J000000000000000000000B1',
        deviceId: '01J000000000000000000000D1',
        enabledModules: const <String>{AppModule.eta},
      );

      expect(summary.hasErrors, isFalse);
      final rows = await db.select(db.etaReceiptStatus).get();
      expect(rows, hasLength(2));

      final validRow = rows.firstWhere(
        (r) => r.internalId == 'SUNMI01-20261217-0001',
      );
      expect(validRow.status, 'valid');
      expect(validRow.etaUuid, etaUuid);
      expect(validRow.qrUrl, etaQr);
      expect(validRow.errorSummary, isNull);

      final invalidRow = rows.firstWhere(
        (r) => r.internalId == 'SUNMI01-20261217-0002',
      );
      expect(invalidRow.status, 'invalid');
      expect(invalidRow.errorSummary, contains('MISSING_ETA_ITEM_CODE'));
    });

    test('buildSaleReceiptDocument prints official ETA QR & UUID', () {
      const sale = CommittedSale(
        id: '01J000000000000000000000S1',
        invoiceNo: 'SUNMI01-20261217-0001',
        branchId: '01J000000000000000000000B1',
        deviceId: '01J000000000000000000000D1',
        deviceSeq: 1,
        businessDay: '20261217',
        deviceTimeMs: 1700000000000,
        createdBy: '01J000000000000000000000M1',
        customerName: 'عميل نقدي',
        pricesIncludeVat: true,
        subTotal: 10000,
        discount: 0,
        invoiceDiscount: 0,
        tax: 1400,
        total: 11400,
        paidTotal: 11400,
        changeDue: 0,
        syncStatus: 'pending',
        items: <SaleLineSnapshot>[
          SaleLineSnapshot(
            lineNo: 1,
            productId: 'p1',
            productName: 'قهوة عربية',
            unitName: 'قطعة',
            unitFactorMilli: 1000,
            quantityMilli: 2000,
            baseQuantityMilli: 2000,
            unitPrice: 5700,
            unitCost: 3000,
            costPrice: 3000,
            priceOverridden: false,
            vatRateBp: 1400,
            lineGross: 11400,
            lineNet: 10000,
            lineDiscount: 0,
            lineTax: 1400,
            lineTotal: 11400,
            trackStock: true,
          ),
        ],
        payments: <SalePaymentSnapshot>[
          SalePaymentSnapshot(
            lineNo: 1,
            method: SalePaymentMethod.cash,
            amount: 11400,
          ),
        ],
      );

      final offlineDoc = buildSaleReceiptDocument(sale: sale);
      expect(
        offlineDoc.qrData,
        startsWith('tashil://inv/SUNMI01-20261217-0001'),
      );
      expect(offlineDoc.qrCaption, 'امسح للتحقق من الفاتورة');

      const etaUuid =
          '2a816392cec9a21462c7ff9863476b5cc1b924a9fa6dffa949f3475c15391a8e';
      const etaQr =
          'https://preprod.invoicing.eta.gov.eg/receipts/search/$etaUuid'
          '/share/2026-12-17T10:15Z#Total:114.00,IssuerRIN:123456789';

      final etaDoc = buildSaleReceiptDocument(
        sale: sale,
        etaStatus: 'valid',
        etaUuid: etaUuid,
        etaQrUrl: etaQr,
      );
      expect(etaDoc.qrData, etaQr);
      expect(etaDoc.qrCaption, 'الإيصال الإلكتروني (ETA)');
      expect(etaDoc.footer, contains('ETA UUID: $etaUuid'));

      // Finding 5: null/rejected/queued/submitting receipts MUST NOT print ETA QR/UUID.
      for (final unaccepted in const <String?>[
        null,
        'invalid',
        'queued',
        'submitting',
      ]) {
        final fallbackDoc = buildSaleReceiptDocument(
          sale: sale,
          etaStatus: unaccepted,
          etaUuid: etaUuid,
          etaQrUrl: etaQr,
        );
        expect(
          fallbackDoc.qrData,
          startsWith('tashil://inv/SUNMI01-20261217-0001'),
          reason: 'status=$unaccepted must fall back to local tashil:// QR',
        );
        expect(fallbackDoc.footer, isNot(contains('ETA UUID:')));
      }
    });

    test(
      'SaleReceiptPrinterService prints ETA QR only for valid/submitted rows '
      'and falls back for invalid/queued/submitting rows (Finding 5)',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final printerService = SaleReceiptPrinterService(
          db: db,
          salesService: SalesService(db),
          settingsRepository: DriftLocalSettingsRepository(db),
          renderer: const ReceiptRenderer(),
          printer: FakeReceiptPrinter(),
        );

        const sale = CommittedSale(
          id: '01J000000000000000000000S1',
          invoiceNo: 'SUNMI01-20261217-0001',
          branchId: '01J000000000000000000000B1',
          deviceId: '01J000000000000000000000D1',
          deviceSeq: 1,
          businessDay: '20261217',
          deviceTimeMs: 1700000000000,
          createdBy: '01J000000000000000000000M1',
          customerName: 'عميل نقدي',
          pricesIncludeVat: true,
          subTotal: 10000,
          discount: 0,
          invoiceDiscount: 0,
          tax: 1400,
          total: 11400,
          paidTotal: 11400,
          changeDue: 0,
          syncStatus: 'synced',
          items: <SaleLineSnapshot>[
            SaleLineSnapshot(
              lineNo: 1,
              productId: 'p1',
              productName: 'قهوة عربية',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 2000,
              baseQuantityMilli: 2000,
              unitPrice: 5700,
              unitCost: 3000,
              costPrice: 3000,
              priceOverridden: false,
              vatRateBp: 1400,
              lineGross: 11400,
              lineNet: 10000,
              lineDiscount: 0,
              lineTax: 1400,
              lineTotal: 11400,
              trackStock: true,
            ),
          ],
          payments: <SalePaymentSnapshot>[
            SalePaymentSnapshot(
              lineNo: 1,
              method: SalePaymentMethod.cash,
              amount: 11400,
            ),
          ],
        );

        const etaUuid =
            '2a816392cec9a21462c7ff9863476b5cc1b924a9fa6dffa949f3475c15391a8e';
        const etaQr =
            'https://preprod.invoicing.eta.gov.eg/receipts/search/$etaUuid'
            '/share/2026-12-17T10:15Z#Total:114.00,IssuerRIN:123456789';

        for (final status in const <String>[
          'queued',
          'submitting',
          'invalid',
        ]) {
          await db
              .into(db.etaReceiptStatus)
              .insertOnConflictUpdate(
                EtaReceiptStatusCompanion.insert(
                  internalId: 'SUNMI01-20261217-0001',
                  branchId: sale.branchId,
                  status: Value(status),
                  etaUuid: const Value(etaUuid),
                  qrUrl: const Value(etaQr),
                  updatedAt: 1700000005000,
                ),
              );
          final doc = await printerService.buildDocumentForSale(sale);
          expect(
            doc.qrData,
            startsWith('tashil://inv/SUNMI01-20261217-0001'),
            reason: 'status=$status must never print official ETA QR',
          );
          expect(doc.footer, isNot(contains('ETA UUID:')));
        }

        for (final status in const <String>['submitted', 'valid']) {
          await db
              .into(db.etaReceiptStatus)
              .insertOnConflictUpdate(
                EtaReceiptStatusCompanion.insert(
                  internalId: 'SUNMI01-20261217-0001',
                  branchId: sale.branchId,
                  status: Value(status),
                  etaUuid: const Value(etaUuid),
                  qrUrl: const Value(etaQr),
                  updatedAt: 1700000006000,
                ),
              );
          final doc = await printerService.buildDocumentForSale(sale);
          expect(doc.qrData, etaQr, reason: 'status=$status prints ETA QR');
          expect(doc.footer, contains('ETA UUID: $etaUuid'));
        }
      },
    );
  });
}
