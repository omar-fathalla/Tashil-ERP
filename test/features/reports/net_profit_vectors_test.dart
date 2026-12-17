import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/expenses/data/expenses_report_service.dart';
import 'package:tashil_erp/features/reports/data/daily_sales_report_service.dart';

const String _deviceId = '01J0000000DEV1CE0000000001';
const String _cashierId = '01J0000000CASH1ER000000001';

void main() {
  final file = File('shared/test-vectors/net-profit.json');
  final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final cases = (raw['cases'] as List<dynamic>).cast<Map<String, dynamic>>();

  group('shared/test-vectors/net-profit.json in Dart (TAS2-48)', () {
    for (final tc in cases) {
      final name = tc['name'] as String;
      test('matches shared vector: $name', () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final branchId = tc['branchId'] as String;
        final fromDay = tc['fromBusinessDay'] as String;
        final toDay = tc['toBusinessDay'] as String;

        var seq = 0;

        for (final rawSale in (tc['sales'] as List<dynamic>)) {
          final s = rawSale as Map<String, dynamic>;
          seq++;
          await db
              .into(db.sales)
              .insert(
                SalesCompanion.insert(
                  id: s['id'] as String,
                  branchId: branchId,
                  deviceId: _deviceId,
                  deviceSeq: seq,
                  deviceTime: s['deviceTimeMs'] as int,
                  businessDay: s['businessDay'] as String,
                  createdBy: _cashierId,
                  payloadHash: 'h$seq',
                  invoiceNo: 'INV-D1-$seq',
                  customerName: 'عميل نقدي',
                  subTotal: s['subTotal'] as int,
                  discount: Value(s['discount'] as int),
                  tax: Value(s['tax'] as int),
                  total: s['total'] as int,
                  paidTotal: s['total'] as int,
                  lineCount: (s['items'] as List<dynamic>).length,
                  itemsJson: jsonEncode(s['items']),
                  paymentsJson: jsonEncode(s['payments']),
                ),
              );
        }

        for (final rawRet in (tc['saleReturns'] as List<dynamic>)) {
          final r = rawRet as Map<String, dynamic>;
          seq++;
          await db
              .into(db.saleReturns)
              .insert(
                SaleReturnsCompanion.insert(
                  id: r['id'] as String,
                  branchId: branchId,
                  deviceId: _deviceId,
                  deviceSeq: seq,
                  deviceTime: r['deviceTimeMs'] as int,
                  businessDay: r['businessDay'] as String,
                  createdBy: _cashierId,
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

        for (final rawExp in (tc['expenses'] as List<dynamic>)) {
          final e = rawExp as Map<String, dynamic>;
          seq++;
          await db
              .into(db.expenses)
              .insert(
                ExpensesCompanion.insert(
                  id: e['id'] as String,
                  branchId: branchId,
                  deviceId: _deviceId,
                  deviceSeq: seq,
                  deviceTime: e['deviceTimeMs'] as int,
                  businessDay: e['businessDay'] as String,
                  createdBy: _cashierId,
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

        final salesReport = await DailySalesReportService(db).getReport(
          branchId: branchId,
          fromBusinessDay: fromDay,
          toBusinessDay: toDay,
        );
        final expReport = await ExpensesReportService(db).getReport(
          branchId: branchId,
          fromBusinessDay: fromDay,
          toBusinessDay: toDay,
        );

        final expected = tc['expected'] as Map<String, dynamic>;
        expect(salesReport.salesCount, expected['salesCount']);
        expect(salesReport.returnsCount, expected['returnsCount']);
        expect(salesReport.salesTotal, expected['salesTotal']);
        expect(salesReport.returnsTotal, expected['returnsTotal']);
        expect(salesReport.netSalesTotal, expected['netSalesTotal']);
        expect(salesReport.taxTotal, expected['taxTotal']);
        expect(salesReport.netRevenueExVat, expected['netRevenueExVat']);
        expect(salesReport.costTotal, expected['costTotal']);
        expect(salesReport.grossProfit, expected['grossProfit']);
        expect(salesReport.expensesTotal, expected['expensesTotal']);
        expect(salesReport.netProfit, expected['netProfit']);

        expect(expReport.totalExpenses, expected['expensesTotal']);
        expect(expReport.drawerExpenses, expected['drawerExpenses']);
        expect(expReport.safeExpenses, expected['safeExpenses']);

        final expectedByCat =
            (expected['expensesByCategory'] as Map<String, dynamic>)
                .cast<String, int>();
        final actualByCat = <String, int>{
          for (final row in expReport.byCategory) row.categoryId: row.netAmount,
        };
        expect(actualByCat, expectedByCat);
      });
    }
  });
}
