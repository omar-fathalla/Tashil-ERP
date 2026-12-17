import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/credit/data/account_statement_service.dart';
import 'package:tashil_erp/features/credit/data/party_statement_printer_service.dart';
import 'package:tashil_erp/features/credit/domain/account_statement_models.dart';
import 'package:tashil_erp/features/credit/presentation/account_statement_screen.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _ownerId = '01J00000000WNER00000000001';
const String _cashierId = '01J0000000CASH1ER000000001';
const String _customerAId = '01J0000000CVST0MER00000001';
const String _customerBId = '01J0000000CVST0MER00000002';
const String _supplierAId = '01J0000000SVPP71ER00000001';
const String _asOfDay = '20261216';
const int _nowMs = 1797415200000; // 2026-12-16 UTC

class _StaticActivationNotifier extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _StaticSessionNotifier extends MemberSessionNotifier {
  new(this._state);
  final MemberSessionState _state;

  @override
  MemberSessionState build() => _state;
}

class _FakeServerEntriesFetcher implements ServerAccountEntriesFetcher {
  new(this._entries, {this.isTruncated = false, this.isBranchScoped = false});
  final List<AccountStatementEntry>? _entries;
  final bool isTruncated;
  final bool isBranchScoped;
  int callCount = 0;
  String? lastFromBusinessDay;
  String? lastBranchId;

  @override
  Future<ServerAccountEntriesResult?> fetchPartyEntries({
    required String companyId,
    required PartyKind kind,
    required String partyId,
    String? fromBusinessDay,
    String? branchId,
  }) async {
    callCount++;
    lastFromBusinessDay = fromBusinessDay;
    lastBranchId = branchId;
    if (_entries == null) return null;
    final filtered = fromBusinessDay == null
        ? _entries
        : _entries
              .where((e) => e.businessDay.compareTo(fromBusinessDay) >= 0)
              .toList(growable: false);
    return ServerAccountEntriesResult(
      entries: filtered,
      isTruncated: isTruncated,
      isBranchScoped:
          isBranchScoped || (branchId != null && branchId.isNotEmpty),
    );
  }
}

class _FakeRenderer extends ReceiptRenderer {
  int renderCount = 0;

  @override
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    renderCount++;
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: width.round(),
      heightPx: 240,
      renderDuration: const Duration(milliseconds: 2),
    );
  }
}

class _FakePrinter implements ReceiptPrinter {
  ReceiptPrinterStatus nextStatus = ReceiptPrinterStatus.ready;
  bool throwOnPrint = false;
  int printedCount = 0;

  @override
  Future<ReceiptPrinterStatus> status() async => nextStatus;

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {
    if (throwOnPrint) {
      throw const PrinterException(
        status: ReceiptPrinterStatus.outOfPaper,
        messageAr: 'الورق نفد',
      );
    }
    printedCount++;
  }

  @override
  Future<void> feed({int lines = 3}) async {}

  @override
  Future<void> cut() async {}
}

Future<void> _seedBaseData(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TST',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'متجر تسهيل',
          receiptFooter: const Value('شكراً لتعاملكم معنا'),
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: _branchId,
          name: 'الفرع الرئيسي',
          code: 'MAIN',
          phone: const Value('01012345678'),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: _customerAId,
          name: 'شركة النور للتجارة',
          phone: '01011112222',
          creditLimit: const Value(500000),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: _customerBId,
          name: 'مؤسسة الفجر',
          phone: '01033334444',
          creditLimit: const Value(200000),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.suppliers)
      .insert(
        SuppliersCompanion.insert(
          id: _supplierAId,
          name: 'مورد الجملة الرئيسي',
          phone: '01099998888',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
}

Future<void> _insertCreditSale(
  AppDatabase db, {
  required String id,
  required String invoiceNo,
  required int seq,
  required String customerId,
  required String businessDay,
  required int deviceTime,
  required int creditAmount,
}) async {
  await db
      .into(db.sales)
      .insert(
        SalesCompanion.insert(
          id: id,
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: seq,
          deviceTime: deviceTime,
          businessDay: businessDay,
          createdBy: _ownerId,
          payloadHash: 'h_$id',
          invoiceNo: invoiceNo,
          customerId: Value(customerId),
          customerName: 'شركة النور للتجارة',
          subTotal: creditAmount,
          discount: const Value(0),
          tax: const Value(0),
          total: creditAmount,
          paidTotal: creditAmount,
          lineCount: 1,
          paymentsJson: jsonEncode(<Map<String, Object?>>[
            <String, Object?>{'method': 'credit', 'amount': creditAmount},
          ]),
          itemsJson: '[]',
        ),
      );
}

Future<void> _insertCreditSaleReturn(
  AppDatabase db, {
  required String id,
  required String returnNo,
  required String saleId,
  required int seq,
  required String customerId,
  required String businessDay,
  required int deviceTime,
  required int creditRefund,
}) async {
  await db
      .into(db.saleReturns)
      .insert(
        SaleReturnsCompanion.insert(
          id: id,
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: seq,
          deviceTime: deviceTime,
          businessDay: businessDay,
          createdBy: _ownerId,
          payloadHash: 'h_$id',
          returnNo: returnNo,
          saleId: saleId,
          invoiceNo: 'INV-D1-00002',
          kind: 'return',
          reason: 'مرتجع',
          customerId: Value(customerId),
          customerName: 'شركة النور للتجارة',
          subTotal: creditRefund,
          tax: const Value(0),
          total: creditRefund,
          lineCount: 1,
          refundMethod: const Value('credit'),
          refundsJson: Value(
            jsonEncode(<Map<String, Object?>>[
              <String, Object?>{'method': 'credit', 'amount': creditRefund},
            ]),
          ),
          itemsJson: '[]',
        ),
      );
}

Future<void> _insertCreditPurchase(
  AppDatabase db, {
  required String id,
  required String purchaseNo,
  required int seq,
  required String supplierId,
  required String businessDay,
  required int deviceTime,
  required int total,
}) async {
  await db
      .into(db.purchases)
      .insert(
        PurchasesCompanion.insert(
          id: id,
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: seq,
          deviceTime: deviceTime,
          businessDay: businessDay,
          createdBy: _ownerId,
          payloadHash: 'h_$id',
          purchaseNo: purchaseNo,
          supplierId: Value(supplierId),
          supplierName: 'مورد الجملة الرئيسي',
          paymentMethod: const Value('credit'),
          subTotal: total,
          discount: const Value(0),
          tax: const Value(0),
          total: total,
          lineCount: 1,
          linesJson: '[]',
        ),
      );
}

Future<void> _insertVoucher(
  AppDatabase db, {
  required String id,
  required String voucherNo,
  required int seq,
  required String kind,
  required String partyName,
  required String businessDay,
  required int deviceTime,
  required int amount,
  String? customerId,
  String? supplierId,
  String? voidOfId,
}) async {
  await db
      .into(db.vouchers)
      .insert(
        VouchersCompanion.insert(
          id: id,
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: seq,
          deviceTime: deviceTime,
          businessDay: businessDay,
          createdBy: _ownerId,
          payloadHash: 'h_$id',
          voucherNo: voucherNo,
          kind: kind,
          customerId: Value(customerId),
          supplierId: Value(supplierId),
          partyName: partyName,
          amount: amount,
          method: 'bank',
          voidOfId: Value(voidOfId),
          cashierName: 'المالك',
        ),
      );
}

void main() {
  group('Pure domain statement & FIFO aging math (TAS2-47)', () {
    test('business day helpers compute exact calendar differences', () {
      expect(businessDayDiffDays('20261201', '20261216'), 15);
      expect(businessDayDiffDays('20261116', '20261216'), 30);
      expect(businessDayDiffDays('20260901', '20261216'), 106);
      expect(shiftBusinessDay('20261216', -30), '20261116');
      expect(formatBusinessDayDisplay('20261216'), '2026-12-16');
      expect(parseBusinessDayUtc('bad'), isNull);
      expect(parseBusinessDayUtc('20260230'), isNull);
    });

    test('computePartyAging applies FIFO settlement across 0-30, 31-60, 61-90, '
        'and 90+ buckets identically in integer piastres', () {
      // Customer has 4 credit invoices totaling 1000.00 EGP (100000):
      // - 110 days ago (20260828): 300.00 EGP (30000)  [90+]
      // - 75 days ago  (20261002): 200.00 EGP (20000)  [61-90]
      // - 45 days ago  (20261101): 250.00 EGP (25000)  [31-60]
      // - 10 days ago  (20261206): 250.00 EGP (25000)  [0-30]
      // Customer paid 400.00 EGP (40000) -> FIFO settles 30000 (110d) + 10000
      // of the 75d invoice, leaving 600.00 EGP (60000):
      //   0-30: 25000, 31-60: 25000, 61-90: 10000, 90+: 0!
      final entries = <AccountStatementEntry>[
        const AccountStatementEntry(
          entryId: 'SALE_1',
          sourceType: StatementSourceType.sale,
          sourceId: '1',
          referenceNo: 'INV-1',
          descriptionAr: 'بيع آجل',
          occurredAtMs: 1,
          businessDay: '20260828',
          debit: 30000,
          credit: 0,
        ),
        const AccountStatementEntry(
          entryId: 'SALE_2',
          sourceType: StatementSourceType.sale,
          sourceId: '2',
          referenceNo: 'INV-2',
          descriptionAr: 'بيع آجل',
          occurredAtMs: 2,
          businessDay: '20261002',
          debit: 20000,
          credit: 0,
        ),
        const AccountStatementEntry(
          entryId: 'SALE_3',
          sourceType: StatementSourceType.sale,
          sourceId: '3',
          referenceNo: 'INV-3',
          descriptionAr: 'بيع آجل',
          occurredAtMs: 3,
          businessDay: '20261101',
          debit: 25000,
          credit: 0,
        ),
        const AccountStatementEntry(
          entryId: 'SALE_4',
          sourceType: StatementSourceType.sale,
          sourceId: '4',
          referenceNo: 'INV-4',
          descriptionAr: 'بيع آجل',
          occurredAtMs: 4,
          businessDay: '20261206',
          debit: 25000,
          credit: 0,
        ),
        const AccountStatementEntry(
          entryId: 'VOUCHER_1',
          sourceType: StatementSourceType.voucher,
          sourceId: 'v1',
          referenceNo: 'RCV-1',
          descriptionAr: 'سند تحصيل',
          occurredAtMs: 5,
          businessDay: '20261210',
          debit: 0,
          credit: 40000,
        ),
      ];

      final res = computePartyAging(
        kind: PartyKind.customer,
        effectiveBalance: 60000,
        entries: entries,
        asOfBusinessDay: _asOfDay,
      );
      expect(res.buckets.days0to30, 25000);
      expect(res.buckets.days31to60, 25000);
      expect(res.buckets.days61to90, 10000);
      expect(res.buckets.over90, 0);
      expect(res.buckets.over60, 10000);
      expect(res.buckets.total, 60000);
      expect(res.oldestUnpaidDays, 75);

      // Historical balance exceeding local entries rolls remainder into over90
      // when no fallbackBusinessDay is known, and flags unclassifiedPiastres.
      final offlineRes = computePartyAging(
        kind: PartyKind.customer,
        effectiveBalance: 15000,
        entries: const <AccountStatementEntry>[],
        asOfBusinessDay: _asOfDay,
      );
      expect(offlineRes.buckets.over90, 15000);
      expect(offlineRes.buckets.total, 15000);
      expect(offlineRes.oldestUnpaidDays, 91);
      expect(offlineRes.unclassifiedPiastres, 15000);

      // When party's created/opening fallbackBusinessDay is recent (5 days
      // ago), the unclassified remainder ages to 0-30 rather than +90.
      final recentFallback = computePartyAging(
        kind: PartyKind.customer,
        effectiveBalance: 15000,
        entries: const <AccountStatementEntry>[],
        asOfBusinessDay: _asOfDay,
        fallbackBusinessDay: '20261211',
      );
      expect(recentFallback.buckets.days0to30, 15000);
      expect(recentFallback.buckets.over90, 0);
      expect(recentFallback.oldestUnpaidDays, 5);
      expect(recentFallback.unclassifiedPiastres, 15000);

      // Zero or customer advance produces zero buckets.
      expect(
        computePartyAging(
          kind: PartyKind.customer,
          effectiveBalance: -5000,
          entries: entries,
          asOfBusinessDay: _asOfDay,
        ).buckets,
        AgingBuckets.zero,
      );
    });

    test('buildPartyAccountStatement preserves opening & running balance', () {
      final entries = <AccountStatementEntry>[
        const AccountStatementEntry(
          entryId: 'SALE_OLD',
          sourceType: StatementSourceType.sale,
          sourceId: 'old',
          referenceNo: 'INV-001',
          descriptionAr: 'بيع قديم',
          occurredAtMs: 100,
          businessDay: '20261101',
          debit: 20000,
          credit: 0,
        ),
        const AccountStatementEntry(
          entryId: 'SALE_IN',
          sourceType: StatementSourceType.sale,
          sourceId: 'in',
          referenceNo: 'INV-002',
          descriptionAr: 'بيع ضمن الفترة',
          occurredAtMs: 200,
          businessDay: '20261205',
          debit: 15000,
          credit: 0,
        ),
        const AccountStatementEntry(
          entryId: 'VOUCHER_IN',
          sourceType: StatementSourceType.voucher,
          sourceId: 'v1',
          referenceNo: 'RCV-001',
          descriptionAr: 'سند تحصيل',
          occurredAtMs: 300,
          businessDay: '20261210',
          debit: 0,
          credit: 10000,
        ),
      ];

      // Suppose effectiveBalance is 30000 while local entries sum to 25000
      // (5000 historical balance from another device).
      final stmt = buildPartyAccountStatement(
        partyKind: PartyKind.customer,
        partyId: _customerAId,
        partyName: 'شركة النور',
        partyPhone: '01011112222',
        fromBusinessDay: '20261201',
        toBusinessDay: '20261216',
        currentEffectiveBalance: 30000,
        allEntries: entries,
      );

      // Opening = 5000 (prior history) + 20000 (SALE_OLD) = 25000
      expect(stmt.openingBalance, 25000);
      expect(stmt.totalDebit, 15000);
      expect(stmt.totalCredit, 10000);
      expect(stmt.closingBalance, 30000);
      expect(stmt.rows, hasLength(2));
      expect(stmt.rows[0].runningBalance, 40000);
      expect(stmt.rows[1].runningBalance, 30000);
    });
  });

  group('AccountStatementService & Printer integration (TAS2-47)', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedBaseData(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('computes statements, merges cloud, and computes aging', () async {
      // Customer A:
      // - Sale 1 (20260910, 97d old): +300.00 (30000)
      // - Sale 2 (20261205, 11d old): +200.00 (20000)
      // - Return (20261208): -50.00 (5000)
      // - Receipt (20261210): -100.00 (10000)
      // Net receivable Customer A = 350.00 EGP (35000)
      // FIFO aging: 0-30 = 20000 (Sale 2), 90+ = 15000 (remainder of Sale 1)
      await _insertCreditSale(
        db,
        id: '01J0000000SA7E000000000001',
        invoiceNo: 'INV-D1-00001',
        seq: 1,
        customerId: _customerAId,
        businessDay: '20260910',
        deviceTime: _nowMs - 97 * 86400000,
        creditAmount: 30000,
      );
      await _insertCreditSale(
        db,
        id: '01J0000000SA7E000000000002',
        invoiceNo: 'INV-D1-00002',
        seq: 2,
        customerId: _customerAId,
        businessDay: '20261205',
        deviceTime: _nowMs - 11 * 86400000,
        creditAmount: 20000,
      );
      await _insertCreditSaleReturn(
        db,
        id: '01J0000000RET0000000000001',
        returnNo: 'RET-D1-00003',
        saleId: '01J0000000SA7E000000000002',
        seq: 3,
        customerId: _customerAId,
        businessDay: '20261208',
        deviceTime: _nowMs - 8 * 86400000,
        creditRefund: 5000,
      );
      await _insertVoucher(
        db,
        id: '01J0000000VCH0000000000001',
        voucherNo: 'RCV-D1-00004',
        seq: 4,
        kind: 'receipt',
        customerId: _customerAId,
        partyName: 'شركة النور للتجارة',
        businessDay: '20261210',
        deviceTime: _nowMs - 6 * 86400000,
        amount: 10000,
      );

      // Customer B: 45 days old sale of 120.00 EGP (12000) -> 31-60 bucket
      await _insertCreditSale(
        db,
        id: '01J0000000SA7E000000000003',
        invoiceNo: 'INV-D1-00005',
        seq: 5,
        customerId: _customerBId,
        businessDay: '20261101',
        deviceTime: _nowMs - 45 * 86400000,
        creditAmount: 12000,
      );

      // Supplier A:
      // - Credit purchase (20261010, 67d old): -500.00 (-50000)
      // - Payment voucher (20261212): +150.00 (+15000)
      // Net payable Supplier A = 350.00 EGP (-35000), aged 61-90 = 35000
      await _insertCreditPurchase(
        db,
        id: '01J0000000PVRCH00000000001',
        purchaseNo: 'PUR-D1-00006',
        seq: 6,
        supplierId: _supplierAId,
        businessDay: '20261010',
        deviceTime: _nowMs - 67 * 86400000,
        total: 50000,
      );
      await _insertVoucher(
        db,
        id: '01J0000000VCH0000000000002',
        voucherNo: 'PAY-D1-00007',
        seq: 7,
        kind: 'payment',
        supplierId: _supplierAId,
        partyName: 'مورد الجملة الرئيسي',
        businessDay: '20261212',
        deviceTime: _nowMs - 4 * 86400000,
        amount: 15000,
      );

      // Verify cloud deduplication: cloud returns SALE_01J...000001 (duplicate
      // of local) + a cloud-only entry from another device.
      final fakeCloud = _FakeServerEntriesFetcher(<AccountStatementEntry>[
        const AccountStatementEntry(
          entryId: 'SALE_01J0000000SA7E000000000001',
          sourceType: StatementSourceType.sale,
          sourceId: '01J0000000SA7E000000000001',
          referenceNo: 'CLOUD-DUP',
          descriptionAr: 'فاتورة بيع آجل',
          occurredAtMs: _nowMs - 97 * 86400000,
          businessDay: '20260910',
          debit: 30000,
          credit: 0,
          isFromCloud: true,
        ),
      ]);

      final service = AccountStatementService(db, serverFetcher: fakeCloud);

      // 1. Customer A company-wide statement for Dec 2026 (branchId: null)
      final stmtA = await service.loadPartyStatement(
        kind: PartyKind.customer,
        partyId: _customerAId,
        fromBusinessDay: '20261201',
        toBusinessDay: _asOfDay,
        companyId: _companyId,
      );
      expect(fakeCloud.callCount, 1);
      expect(fakeCloud.lastFromBusinessDay, '20261201');
      expect(fakeCloud.lastBranchId, isNull);
      expect(stmtA.includesCloudHistory, isTrue);
      expect(stmtA.isBranchScoped, isFalse);
      expect(stmtA.isHistoryIncomplete, isFalse);
      expect(stmtA.openingBalance, 30000);
      expect(stmtA.totalDebit, 20000);
      expect(stmtA.totalCredit, 15000);
      expect(stmtA.closingBalance, 35000);
      expect(stmtA.rows, hasLength(3));
      expect(stmtA.rows[0].entry.referenceNo, 'INV-D1-00002');
      expect(stmtA.rows[0].runningBalance, 50000);
      expect(stmtA.rows[1].runningBalance, 45000);
      expect(stmtA.rows[2].runningBalance, 35000);

      // 2. Supplier A statement across all time
      final stmtSupp = await service.loadPartyStatement(
        kind: PartyKind.supplier,
        partyId: _supplierAId,
        fromBusinessDay: '20260101',
        toBusinessDay: _asOfDay,
      );
      expect(stmtSupp.openingBalance, 0);
      expect(stmtSupp.totalDebit, 15000);
      expect(stmtSupp.totalCredit, 50000);
      expect(stmtSupp.closingBalance, -35000);
      expect(stmtSupp.rows, hasLength(2));

      // 3. Debt Aging Report + Receivable / Payable totals
      final report = await service.loadDebtAgingReport(
        asOfBusinessDay: _asOfDay,
      );
      expect(report.totalReceivablePiastres, 47000); // 35000 + 12000
      expect(report.totalPayablePiastres, 35000);
      expect(report.netCreditPositionPiastres, 12000);

      expect(report.customerTotals.days0to30, 20000);
      expect(report.customerTotals.days31to60, 12000);
      expect(report.customerTotals.days61to90, 0);
      expect(report.customerTotals.over90, 15000);
      expect(report.customerTotals.total, 47000);

      expect(report.supplierTotals.days61to90, 35000);
      expect(report.supplierTotals.total, 35000);

      // 4. 58mm Printer service (profile header, success & error paths)
      final renderer = _FakeRenderer();
      final printer = _FakePrinter();
      final printerSvc = PartyStatementPrinterService(
        renderer: renderer,
        printer: printer,
        settingsRepository: DriftLocalSettingsRepository(db),
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final doc = await printerSvc.buildDocument(stmtA, branchId: _branchId);
      expect(doc.storeName, 'متجر تسهيل');
      expect(doc.branchName, 'الفرع الرئيسي');
      expect(doc.storePhone, '01012345678');

      final printOk = await printerSvc.printStatement(
        stmtA,
        branchId: _branchId,
      );
      expect(printOk.succeeded, isTrue);
      expect(printer.printedCount, 1);

      printer.nextStatus = ReceiptPrinterStatus.outOfPaper;
      final notReady = await printerSvc.printStatement(
        stmtA,
        branchId: _branchId,
      );
      expect(notReady.succeeded, isFalse);

      printer
        ..nextStatus = ReceiptPrinterStatus.ready
        ..throwOnPrint = true;
      final printErr = await printerSvc.printStatement(
        stmtA,
        branchId: _branchId,
      );
      expect(printErr.succeeded, isFalse);
    });

    test(
      'bounds cloud query to fromBusinessDay with multi-page results, '
      'flags truncated cloud history, and isolates branch vs company scope',
      () async {
        // Seed company-wide cached balance for Customer B = 50000 (500.00 EGP):
        // - 500 historical pre-period entries totaling 15000 (before Dec 1)
        // - 20000 sale at Branch 1 on 2026-12-05 (local + synced)
        // - 15000 sale at Branch 2 on 2026-12-08 (cloud-only, other branch!)
        // Total company-wide balance = 15000 + 20000 + 15000 = 50000.
        await db
            .into(db.partyBalances)
            .insert(
              PartyBalancesCompanion.insert(
                id: 'customer_$_customerBId',
                partyType: 'customer',
                partyId: _customerBId,
                balance: const Value(50000),
                appliedSeq: const Value(20),
                revision: const Value(1),
                updatedAt: _nowMs,
              ),
            );
        await _insertCreditSale(
          db,
          id: '01J0000000SA7E000000000020',
          invoiceNo: 'INV-D1-00020',
          seq: 20,
          customerId: _customerBId,
          businessDay: '20261205',
          deviceTime: _nowMs - 11 * 86400000,
          creditAmount: 20000,
        );

        // Build >500 pre-period entries plus 3 in-period multi-branch entries
        // so an unbounded 500-doc query would have dropped the recent period.
        final cloudAll = <AccountStatementEntry>[
          for (var i = 1; i <= 520; i++)
            AccountStatementEntry(
              entryId: 'SALE_OLD_$i',
              sourceType: StatementSourceType.sale,
              sourceId: 'OLD_$i',
              referenceNo: 'OLD-$i',
              descriptionAr: 'فاتورة قديمة',
              occurredAtMs: _nowMs - (200 + i) * 86400000,
              businessDay: '20260601',
              debit: i == 1 ? 15000 : 0,
              credit: 0,
              isFromCloud: true,
            ),
          const AccountStatementEntry(
            entryId: 'SALE_01J0000000SA7E000000000020',
            sourceType: StatementSourceType.sale,
            sourceId: '01J0000000SA7E000000000020',
            referenceNo: 'INV-D1-00020',
            descriptionAr: 'فاتورة بيع آجل',
            occurredAtMs: _nowMs - 11 * 86400000,
            businessDay: '20261205',
            debit: 20000,
            credit: 0,
            isFromCloud: true,
          ),
          const AccountStatementEntry(
            entryId: 'SALE_BRANCH2_001',
            sourceType: StatementSourceType.sale,
            sourceId: 'BRANCH2_001',
            referenceNo: 'INV-B2-001',
            descriptionAr: 'فاتورة بيع آجل',
            occurredAtMs: _nowMs - 8 * 86400000,
            businessDay: '20261208',
            debit: 15000,
            credit: 0,
            isFromCloud: true,
          ),
        ];

        // 1. Company-wide statement (branchId: null):
        // Bounded to fromBusinessDay=20261201 -> gets BOTH Branch 1 + Branch 2
        // rows and exact opening balance = 50000 - (20000 + 15000) = 15000!
        final companyFetcher = _FakeServerEntriesFetcher(cloudAll);
        final companySvc = AccountStatementService(
          db,
          serverFetcher: companyFetcher,
        );
        final companyStmt = await companySvc.loadPartyStatement(
          kind: PartyKind.customer,
          partyId: _customerBId,
          fromBusinessDay: '20261201',
          toBusinessDay: _asOfDay,
          companyId: _companyId,
        );
        expect(companyFetcher.lastFromBusinessDay, '20261201');
        expect(companyFetcher.lastBranchId, isNull);
        expect(companyStmt.isBranchScoped, isFalse);
        expect(companyStmt.isHistoryIncomplete, isFalse);
        expect(companyStmt.openingBalance, 15000);
        expect(companyStmt.totalDebit, 35000);
        expect(companyStmt.closingBalance, 50000);
        expect(companyStmt.rows, hasLength(2));
        expect(companyStmt.rows[1].entry.entryId, 'SALE_BRANCH2_001');

        // 2. Branch-scoped statement (branchId: _branchId):
        // Queries Branch 1 cloud entries WITHOUT a lower date bound so a
        // same-branch pre-period cloud entry (2026-11-10, 8000) is included
        // in the branch opening balance, while Branch 2's 15000 is excluded
        // and NOT folded into openingBalance!
        final branchOnlyCloud = _FakeServerEntriesFetcher(
          <AccountStatementEntry>[
            const AccountStatementEntry(
              entryId: 'SALE_BRANCH1_PRIOR',
              sourceType: StatementSourceType.sale,
              sourceId: 'BRANCH1_PRIOR',
              referenceNo: 'INV-B1-001',
              descriptionAr: 'فاتورة بيع آجل',
              occurredAtMs: _nowMs - 36 * 86400000,
              businessDay: '20261110',
              debit: 8000,
              credit: 0,
              isFromCloud: true,
            ),
            const AccountStatementEntry(
              entryId: 'SALE_01J0000000SA7E000000000020',
              sourceType: StatementSourceType.sale,
              sourceId: '01J0000000SA7E000000000020',
              referenceNo: 'INV-D1-00020',
              descriptionAr: 'فاتورة بيع آجل',
              occurredAtMs: _nowMs - 11 * 86400000,
              businessDay: '20261205',
              debit: 20000,
              credit: 0,
              isFromCloud: true,
            ),
          ],
          isBranchScoped: true,
        );
        final branchSvc = AccountStatementService(
          db,
          serverFetcher: branchOnlyCloud,
        );
        final branchStmt = await branchSvc.loadPartyStatement(
          kind: PartyKind.customer,
          partyId: _customerBId,
          fromBusinessDay: '20261201',
          toBusinessDay: _asOfDay,
          companyId: _companyId,
          branchId: _branchId,
        );
        expect(branchOnlyCloud.lastBranchId, _branchId);
        expect(branchOnlyCloud.lastFromBusinessDay, isNull);
        expect(branchStmt.isBranchScoped, isTrue);
        expect(branchStmt.openingBalance, 8000);
        expect(branchStmt.totalDebit, 20000);
        expect(branchStmt.closingBalance, 28000);
        expect(branchStmt.currentEffectiveBalance, 50000);
        expect(branchStmt.rows, hasLength(1));
        expect(branchStmt.rows.first.runningBalance, 28000);

        // 3. Truncated cloud history sets isHistoryIncomplete and refuses to
        // fold missing recent entries into openingBalance.
        final truncatedFetcher = _FakeServerEntriesFetcher(
          <AccountStatementEntry>[
            const AccountStatementEntry(
              entryId: 'SALE_01J0000000SA7E000000000020',
              sourceType: StatementSourceType.sale,
              sourceId: '01J0000000SA7E000000000020',
              referenceNo: 'INV-D1-00020',
              descriptionAr: 'فاتورة بيع آجل',
              occurredAtMs: _nowMs - 11 * 86400000,
              businessDay: '20261205',
              debit: 20000,
              credit: 0,
              isFromCloud: true,
            ),
          ],
          isTruncated: true,
        );
        final truncatedStmt =
            await AccountStatementService(
              db,
              serverFetcher: truncatedFetcher,
            ).loadPartyStatement(
              kind: PartyKind.customer,
              partyId: _customerBId,
              fromBusinessDay: '20261201',
              toBusinessDay: _asOfDay,
              companyId: _companyId,
            );
        expect(truncatedStmt.isHistoryIncomplete, isTrue);
        expect(truncatedStmt.openingBalance, 0);
      },
    );
  });

  group('AccountStatementScreen widget tests (360dp RTL, TAS2-47)', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedBaseData(db);
      await _insertCreditSale(
        db,
        id: '01J0000000SA7E000000000010',
        invoiceNo: 'INV-D1-00010',
        seq: 10,
        customerId: _customerAId,
        businessDay: '20261205',
        deviceTime: _nowMs - 11 * 86400000,
        creditAmount: 25000,
      );
      await _insertCreditPurchase(
        db,
        id: '01J0000000PVRCH00000000010',
        purchaseNo: 'PUR-D1-00011',
        seq: 11,
        supplierId: _supplierAId,
        businessDay: '20261010',
        deviceTime: _nowMs - 67 * 86400000,
        total: 40000,
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> mountScreen(
      WidgetTester tester, {
      required Key scopeKey,
      required Member member,
      Role? role,
      Set<String> enabledModules = AppModule.all,
      _FakePrinter? printer,
    }) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final identity = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'SUNMI V3',
        activatedAtMs: _nowMs,
      );

      await tester.pumpWidget(
        ProviderScope(
          key: scopeKey,
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            serverAccountEntriesFetcherProvider.overrideWithValue(null),
            enabledModulesProvider.overrideWithValue(enabledModules),
            activeMemberRoleProvider.overrideWith((ref) async => role),
            deviceActivationProvider.overrideWith(
              () => _StaticActivationNotifier(
                DeviceActivationState.fromIdentity(identity),
              ),
            ),
            memberSessionProvider.overrideWith(
              () => _StaticSessionNotifier(
                MemberSessionState(activeMember: member),
              ),
            ),
            receiptRendererProvider.overrideWithValue(_FakeRenderer()),
            receiptPrinterProvider.overrideWithValue(printer ?? _FakePrinter()),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: AccountStatementScreen(asOfBusinessDayOverride: _asOfDay),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'displays receivable/payable totals, filters aging buckets, opens party '
      'statement, previews and prints 58mm statement, and enforces RBAC',
      (tester) async {
        const owner = Member(
          id: _ownerId,
          displayName: 'المالك',
          roleId: 'owner',
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        final printer = _FakePrinter();

        await mountScreen(
          tester,
          scopeKey: const Key('stmt_scope_owner'),
          member: owner,
          printer: printer,
        );

        // 1. Aging tab totals visible
        expect(
          find.byKey(const Key('account_statement_screen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('aging_total_receivable_value')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('aging_total_payable_value')),
          findsOneWidget,
        );
        expect(find.textContaining('250.00'), findsWidgets);
        expect(find.textContaining('400.00'), findsWidgets);

        // Filter to +90 (empty for customer A) -> shows empty state
        await tester.tap(find.byKey(const Key('aging_filter_over90')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('aging_empty_list')), findsOneWidget);

        // Filter back to 0-30 -> customer A card appears
        await tester.tap(find.byKey(const Key('aging_filter_days0to30')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('aging_party_card_$_customerAId')),
          findsOneWidget,
        );

        // Switch to suppliers -> supplier A appears
        await tester.tap(find.text('الموردون'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('aging_party_card_$_supplierAId')),
          findsOneWidget,
        );

        // Tap supplier card -> jumps directly to Statement tab for Supplier A
        await tester.tap(
          find.byKey(const Key('aging_party_card_$_supplierAId')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('statement_summary_card')), findsOneWidget);
        expect(find.text('مورد الجملة الرئيسي'), findsOneWidget);

        // Switch date range preset to "الكل" so 67d purchase is inside range
        await tester.tap(find.byKey(const Key('statement_preset_all')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const Key('statement_row_PURCHASE_01J0000000PVRCH00000000010'),
          ),
          findsOneWidget,
        );

        // Preview 58mm statement and print from preview sheet
        await tester.scrollUntilVisible(
          find.byKey(const Key('statement_preview_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('statement_preview_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('party_statement_preview')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('statement_preview_print_button')),
        );
        await tester.pumpAndSettle();
        expect(printer.printedCount, 1);
        expect(find.byKey(const Key('statement_print_banner')), findsOneWidget);

        // 2. Branch-restricted manager sees branch-scope banner & incomplete
        // history warning when cloud reports truncation.
        const branchManager = Member(
          id: '01J0000000MGR0000000000001',
          displayName: 'مدير الفرع',
          roleId: 'manager',
          branchIds: <String>[_branchId],
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        const managerRole = Role(
          id: 'manager',
          name: 'مدير',
          isSystem: true,
          permissions: <String>[AppPermission.creditCollect],
          maxDiscountBp: 1000,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        await tester.pumpWidget(
          ProviderScope(
            key: const Key('stmt_scope_branch_mgr'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              serverAccountEntriesFetcherProvider.overrideWithValue(
                _FakeServerEntriesFetcher(
                  const <AccountStatementEntry>[],
                  isTruncated: true,
                  isBranchScoped: true,
                ),
              ),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              activeMemberRoleProvider.overrideWith((ref) async => managerRole),
              deviceActivationProvider.overrideWith(
                () => _StaticActivationNotifier(
                  DeviceActivationState.fromIdentity(
                    DeviceIdentity(
                      companyId: _companyId,
                      branchId: _branchId,
                      deviceId: _deviceId,
                      invoicePrefix: 'D1',
                      label: 'SUNMI V3',
                      activatedAtMs: _nowMs,
                    ),
                  ),
                ),
              ),
              memberSessionProvider.overrideWith(
                () => _StaticSessionNotifier(
                  const MemberSessionState(activeMember: branchManager),
                ),
              ),
              receiptRendererProvider.overrideWithValue(_FakeRenderer()),
              receiptPrinterProvider.overrideWithValue(_FakePrinter()),
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: AccountStatementScreen(
                  initialTab: CreditReportTab.statement,
                  initialPartyId: _customerAId,
                  initialPartyName: 'شركة النور للتجارة',
                  asOfBusinessDayOverride: _asOfDay,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('statement_incomplete_history_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('statement_branch_scope_banner')),
          findsOneWidget,
        );

        // 3. RBAC: Cashier lacking credit permissions sees forbidden message
        const cashier = Member(
          id: _cashierId,
          displayName: 'كاشير',
          roleId: 'cashier',
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        const cashierRole = Role(
          id: 'cashier',
          name: 'كاشير',
          isSystem: true,
          permissions: <String>[
            AppPermission.posSell,
            AppPermission.partiesView,
          ],
          maxDiscountBp: 0,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        await mountScreen(
          tester,
          scopeKey: const Key('stmt_scope_cashier'),
          member: cashier,
          role: cashierRole,
        );
        expect(
          find.byKey(const Key('credit_statements_forbidden_message')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });
}
