import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/role.dart' show cairoBusinessDay;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/reports/data/daily_sales_report_service.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';

const String _deviceId = '01J0000000DEV1CE0000000001';

void _expectPaymentBreakdown(
  DailySalesPaymentBreakdown actual,
  Map<String, dynamic> expected,
) {
  expect(actual.cash, expected['cash']);
  expect(actual.card, expected['card']);
  expect(actual.wallet, expected['wallet']);
  expect(actual.credit, expected['credit']);
}

void _expectReportMatches(
  DailySalesReportData actual,
  Map<String, dynamic> expected,
) {
  expect(actual.salesCount, expected['salesCount']);
  expect(actual.returnsCount, expected['returnsCount']);
  expect(actual.voidsCount, expected['voidsCount']);
  expect(actual.partialReturnsCount, expected['partialReturnsCount']);
  expect(actual.grossTotal, expected['grossTotal']);
  expect(actual.discountsTotal, expected['discountsTotal']);
  expect(actual.salesTaxTotal, expected['salesTaxTotal']);
  expect(actual.returnsTaxTotal, expected['returnsTaxTotal']);
  expect(actual.taxTotal, expected['taxTotal']);
  expect(actual.salesTotal, expected['salesTotal']);
  expect(actual.returnsTotal, expected['returnsTotal']);
  expect(actual.voidsTotal, expected['voidsTotal']);
  expect(actual.partialReturnsTotal, expected['partialReturnsTotal']);
  expect(actual.netSalesTotal, expected['netSalesTotal']);
  expect(actual.netRevenueExVat, expected['netRevenueExVat']);
  expect(actual.salesCostTotal, expected['salesCostTotal']);
  expect(actual.returnsCostTotal, expected['returnsCostTotal']);
  expect(actual.costTotal, expected['costTotal']);
  expect(actual.grossProfit, expected['grossProfit']);
  expect(actual.expensesTotal, expected['expensesTotal']);
  expect(actual.netProfit, expected['netProfit']);

  _expectPaymentBreakdown(
    actual.salesByPayment,
    expected['salesByPayment'] as Map<String, dynamic>,
  );
  _expectPaymentBreakdown(
    actual.refundsByPayment,
    expected['refundsByPayment'] as Map<String, dynamic>,
  );
  _expectPaymentBreakdown(
    actual.byPayment,
    expected['byPayment'] as Map<String, dynamic>,
  );

  final expectedCashiers = expected['byCashier'] as Map<String, dynamic>;
  expect(actual.byCashier, hasLength(expectedCashiers.length));
  final actualByCashier = <String, DailySalesCashierBreakdown>{
    for (final row in actual.byCashier) row.memberId: row,
  };
  for (final entry in expectedCashiers.entries) {
    final row = actualByCashier[entry.key];
    expect(row, isNotNull, reason: 'Missing cashier ${entry.key}');
    final exp = entry.value as Map<String, dynamic>;
    expect(row!.salesCount, exp['salesCount']);
    expect(row.salesTotal, exp['salesTotal']);
    expect(row.discountsTotal, exp['discountsTotal']);
    expect(row.returnsCount, exp['returnsCount']);
    expect(row.returnsTotal, exp['returnsTotal']);
    expect(row.netSalesTotal, exp['netSalesTotal']);
  }
}

void main() {
  final file = File('shared/test-vectors/daily-summary.json');
  final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final dayVectors = (raw['cairoBusinessDayVectors'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
  final cases = (raw['cases'] as List<dynamic>).cast<Map<String, dynamic>>();

  group('shared/test-vectors/daily-summary.json in Dart (TAS2-104)', () {
    for (final v in dayVectors) {
      final name = v['name'] as String;
      test('cairoBusinessDay matches vector: $name', () {
        final utc = DateTime.fromMillisecondsSinceEpoch(
          v['epochMs'] as int,
          isUtc: true,
        );
        expect(cairoBusinessDay(utc), v['expectedBusinessDay']);
      });
    }

    for (final tc in cases) {
      final name = tc['name'] as String;
      test('DailySalesReportService matches vector: $name', () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final branchId = tc['branchId'] as String;
        final fromDay = tc['fromBusinessDay'] as String;
        final toDay = tc['toBusinessDay'] as String;

        var seq = 0;

        for (final rawSale in tc['sales'] as List<dynamic>) {
          final s = rawSale as Map<String, dynamic>;
          seq++;
          final deviceTimeMs = s['deviceTimeMs'] as int;
          final businessDay = cairoBusinessDay(
            DateTime.fromMillisecondsSinceEpoch(deviceTimeMs, isUtc: true),
          );
          final payments = (s['payments'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
          final paidTotal = payments.fold<int>(
            0,
            (sum, p) => sum + (p['amount'] as int),
          );
          await db
              .into(db.sales)
              .insert(
                SalesCompanion.insert(
                  id: s['id'] as String,
                  branchId: branchId,
                  deviceId: _deviceId,
                  deviceSeq: seq,
                  deviceTime: deviceTimeMs,
                  businessDay: businessDay,
                  createdBy: s['createdBy'] as String,
                  payloadHash: 'h$seq',
                  invoiceNo: 'INV-D1-$seq',
                  customerName: 'عميل نقدي',
                  subTotal: s['subTotal'] as int,
                  discount: Value(s['discount'] as int),
                  tax: Value(s['tax'] as int),
                  total: s['total'] as int,
                  paidTotal: paidTotal,
                  changeDue: Value(s['changeDue'] as int? ?? 0),
                  lineCount: (s['items'] as List<dynamic>).length,
                  itemsJson: jsonEncode(s['items']),
                  paymentsJson: jsonEncode(payments),
                ),
              );
        }

        for (final rawRet in tc['saleReturns'] as List<dynamic>) {
          final r = rawRet as Map<String, dynamic>;
          seq++;
          final deviceTimeMs = r['deviceTimeMs'] as int;
          final businessDay = cairoBusinessDay(
            DateTime.fromMillisecondsSinceEpoch(deviceTimeMs, isUtc: true),
          );
          await db
              .into(db.saleReturns)
              .insert(
                SaleReturnsCompanion.insert(
                  id: r['id'] as String,
                  branchId: branchId,
                  deviceId: _deviceId,
                  deviceSeq: seq,
                  deviceTime: deviceTimeMs,
                  businessDay: businessDay,
                  createdBy: r['createdBy'] as String,
                  payloadHash: 'h$seq',
                  returnNo: 'RET-D1-$seq',
                  saleId: r['saleId'] as String,
                  invoiceNo: 'INV-D1-1',
                  customerName: 'عميل نقدي',
                  kind: r['kind'] as String,
                  reason: 'مرتجع اختبار',
                  restock: Value(r['restock'] as bool),
                  subTotal: r['subTotal'] as int,
                  tax: Value(r['tax'] as int),
                  total: r['total'] as int,
                  refundMethod: Value(r['refundMethod'] as String),
                  refundsJson: Value(jsonEncode(r['refunds'])),
                  lineCount: (r['items'] as List<dynamic>).length,
                  itemsJson: jsonEncode(r['items']),
                ),
              );
        }

        for (final rawExp in tc['expenses'] as List<dynamic>) {
          final e = rawExp as Map<String, dynamic>;
          seq++;
          final deviceTimeMs = e['deviceTimeMs'] as int;
          final businessDay = cairoBusinessDay(
            DateTime.fromMillisecondsSinceEpoch(deviceTimeMs, isUtc: true),
          );
          await db
              .into(db.expenses)
              .insert(
                ExpensesCompanion.insert(
                  id: e['id'] as String,
                  branchId: branchId,
                  deviceId: _deviceId,
                  deviceSeq: seq,
                  deviceTime: deviceTimeMs,
                  businessDay: businessDay,
                  createdBy: e['createdBy'] as String,
                  payloadHash: 'h$seq',
                  expenseNo: 'EXP-D1-$seq',
                  categoryId: e['categoryId'] as String,
                  categoryName: e['categoryName'] as String,
                  source: e['source'] as String,
                  amount: e['amount'] as int,
                  voidOfId: Value(e['voidOfId'] as String?),
                  cashierName: 'كاشير',
                ),
              );
        }

        final service = DailySalesReportService(db);

        // 1) Verify combined range report.
        final rangeReport = await service.getReport(
          branchId: branchId,
          fromBusinessDay: fromDay,
          toBusinessDay: toDay,
        );
        _expectReportMatches(
          rangeReport,
          tc['expectedRange'] as Map<String, dynamic>,
        );

        // 2) Verify each individual business day report.
        final expectedByDay = tc['expectedByDay'] as Map<String, dynamic>;
        for (final dayEntry in expectedByDay.entries) {
          final dayReport = await service.getReport(
            branchId: branchId,
            fromBusinessDay: dayEntry.key,
            toBusinessDay: dayEntry.key,
          );
          _expectReportMatches(
            dayReport,
            dayEntry.value as Map<String, dynamic>,
          );
        }
      });
    }
  });
}
