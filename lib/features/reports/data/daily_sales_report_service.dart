import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';

const List<String> _rejectedSyncStatuses = <String>[
  'failed',
  'conflict',
  'poison',
];

/// Abstraction for fetching server-projected `dailySummaries` documents when
/// online so unit and widget tests can inject deterministic fakes without
/// requiring a live Firestore connection.
abstract interface class ServerDailySummaryFetcher {
  Future<ServerDailySummarySnapshot> fetchRange({
    required String companyId,
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  });
}

/// Default Firestore implementation reading
/// `companies/{companyId}/dailySummaries/{branchId}_{yyyyMMdd}` for each day in
/// the selected range (max 31 days per fetch).
///
/// Fails gracefully to [ServerDailySummarySnapshot.unavailable] whenever
/// offline, when `reports` module is disabled, or when Firestore Security Rules
/// deny the read (e.g. POS device custom token).
class FirestoreDailySummaryFetcher implements ServerDailySummaryFetcher {
  const new({required this.firestore});

  final FirebaseFirestore firestore;

  @override
  Future<ServerDailySummarySnapshot> fetchRange({
    required String companyId,
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) async {
    if (companyId.trim().isEmpty || branchId.trim().isEmpty) {
      return const ServerDailySummarySnapshot.unavailable();
    }
    final days = enumerateBusinessDays(
      fromBusinessDay,
      toBusinessDay,
      maxDays: 31,
    );
    if (days.isEmpty) {
      return const ServerDailySummarySnapshot.empty();
    }

    try {
      final col = firestore
          .collection('companies')
          .doc(companyId)
          .collection('dailySummaries');
      final snaps = await Future.wait(
        days.map((day) => col.doc('${branchId}_$day').get()),
      );

      var foundDocs = 0;
      var salesCount = 0;
      var returnsCount = 0;
      var grossTotal = 0;
      var discountsTotal = 0;
      var taxTotal = 0;
      var salesTotal = 0;
      var returnsTotal = 0;
      var netSalesTotal = 0;
      var costTotal = 0;
      var grossProfit = 0;
      var expensesTotal = 0;
      var cash = 0;
      var card = 0;
      var wallet = 0;
      var credit = 0;

      for (final snap in snaps) {
        if (!snap.exists) continue;
        final data = snap.data();
        if (data == null) continue;
        foundDocs++;
        salesCount += _readInt(data['salesCount']);
        returnsCount += _readInt(data['returnsCount']);
        grossTotal += _readInt(data['grossTotal']);
        discountsTotal += _readInt(data['discountsTotal']);
        taxTotal += _readInt(data['taxTotal']);
        salesTotal += _readInt(data['salesTotal']);
        returnsTotal += _readInt(data['returnsTotal']);
        netSalesTotal += _readInt(
          data['netSalesTotal'],
          fallback:
              _readInt(data['salesTotal']) - _readInt(data['returnsTotal']),
        );
        costTotal += _readInt(data['costTotal']);
        grossProfit += _readInt(data['grossProfit']);
        expensesTotal += _readInt(data['expensesTotal']);
        final byPayment = data['byPayment'];
        if (byPayment is Map) {
          cash += _readInt(byPayment['cash']);
          card += _readInt(byPayment['card']);
          wallet += _readInt(byPayment['wallet']);
          credit += _readInt(byPayment['credit']);
        }
      }

      if (foundDocs == 0) {
        return const ServerDailySummarySnapshot.empty();
      }

      return ServerDailySummarySnapshot(
        status: ServerDailySummaryStatus.loaded,
        daysCount: foundDocs,
        salesCount: salesCount,
        returnsCount: returnsCount,
        grossTotal: grossTotal,
        discountsTotal: discountsTotal,
        taxTotal: taxTotal,
        salesTotal: salesTotal,
        returnsTotal: returnsTotal,
        netSalesTotal: netSalesTotal,
        costTotal: costTotal,
        grossProfit: grossProfit,
        expensesTotal: expensesTotal,
        byPayment: DailySalesPaymentBreakdown(
          cash: cash,
          card: card,
          wallet: wallet,
          credit: credit,
        ),
      );
    } on FirebaseException catch (e) {
      debugPrint('FirestoreDailySummaryFetcher(${e.code}): ${e.message}');
      return const ServerDailySummarySnapshot.unavailable();
    } on Object {
      return const ServerDailySummarySnapshot.unavailable();
    }
  }
}

/// Offline-first service aggregating local Drift `sales` and `sale_returns`
/// into [DailySalesReportData] (`TAS2-26`, Step 12).
///
/// Works 100% offline using integer piastre arithmetic that mirrors
/// `functions/src/projector/dailySummary.ts` to the single piastre.
class DailySalesReportService {
  const new(this._db);

  final AppDatabase _db;

  /// Computes [DailySalesReportData] for [branchId] across inclusive Cairo
  /// business days `[fromBusinessDay, toBusinessDay]`.
  Future<DailySalesReportData> getReport({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) async {
    if (branchId.trim().isEmpty) {
      return DailySalesReportData.empty(
        branchId: branchId,
        fromBusinessDay: fromBusinessDay,
        toBusinessDay: toBusinessDay,
      );
    }

    final normalizedFrom = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? fromBusinessDay
        : toBusinessDay;
    final normalizedTo = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? toBusinessDay
        : fromBusinessDay;

    final saleRows =
        await (_db.select(_db.sales)..where(
              (t) =>
                  t.branchId.equals(branchId) &
                  t.businessDay.isBiggerOrEqualValue(normalizedFrom) &
                  t.businessDay.isSmallerOrEqualValue(normalizedTo) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();

    final returnRows =
        await (_db.select(_db.saleReturns)..where(
              (t) =>
                  t.branchId.equals(branchId) &
                  t.businessDay.isBiggerOrEqualValue(normalizedFrom) &
                  t.businessDay.isSmallerOrEqualValue(normalizedTo) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();

    final expenseRows =
        await (_db.select(_db.expenses)..where(
              (t) =>
                  t.branchId.equals(branchId) &
                  t.businessDay.isBiggerOrEqualValue(normalizedFrom) &
                  t.businessDay.isSmallerOrEqualValue(normalizedTo) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();

    final memberIds = <String>{
      for (final s in saleRows)
        if (s.createdBy.trim().isNotEmpty) s.createdBy.trim(),
      for (final r in returnRows)
        if (r.createdBy.trim().isNotEmpty) r.createdBy.trim(),
    };

    final memberNames = <String, String>{};
    if (memberIds.isNotEmpty) {
      final memberRows = await (_db.select(
        _db.members,
      )..where((t) => t.id.isIn(memberIds.toList()))).get();
      for (final m in memberRows) {
        final name = m.displayName.trim();
        if (name.isNotEmpty) {
          memberNames[m.id] = name;
        }
      }
    }

    var grossTotal = 0;
    var discountsTotal = 0;
    var salesTaxTotal = 0;
    var salesTotal = 0;
    var salesCostTotal = 0;
    var cashSales = 0;
    var cardSales = 0;
    var walletSales = 0;
    var creditSales = 0;
    var pendingSyncCount = 0;

    final cashierAcc = <String, _CashierAcc>{};

    for (final s in saleRows) {
      if (s.syncStatus == 'pending') pendingSyncCount++;
      grossTotal += s.subTotal;
      discountsTotal += s.discount;
      salesTaxTotal += s.tax;
      salesTotal += s.total;
      salesCostTotal += _sumLineSnapshotCost(s.itemsJson, restockOnly: false);

      final pay = _decodeSalePayments(
        s.paymentsJson,
        total: s.total,
        changeDue: s.changeDue,
      );
      cashSales += pay.cash;
      cardSales += pay.card;
      walletSales += pay.wallet;
      creditSales += pay.credit;

      final cashierId = s.createdBy.trim().isNotEmpty
          ? s.createdBy.trim()
          : 'unknown';
      cashierAcc.putIfAbsent(cashierId, _CashierAcc.new)
        ..salesCount += 1
        ..salesTotal += s.total
        ..discountsTotal += s.discount;
    }

    var returnsTaxTotal = 0;
    var returnsTotal = 0;
    var voidsCount = 0;
    var partialReturnsCount = 0;
    var voidsTotal = 0;
    var partialReturnsTotal = 0;
    var returnsCostTotal = 0;
    var cashRefunds = 0;
    var cardRefunds = 0;
    var walletRefunds = 0;
    var creditRefunds = 0;

    for (final r in returnRows) {
      if (r.syncStatus == 'pending') pendingSyncCount++;
      returnsTaxTotal += r.tax;
      returnsTotal += r.total;
      if (r.kind == 'void') {
        voidsCount++;
        voidsTotal += r.total;
      } else {
        partialReturnsCount++;
        partialReturnsTotal += r.total;
      }
      if (r.restock) {
        returnsCostTotal += _sumLineSnapshotCost(
          r.itemsJson,
          restockOnly: true,
        );
      }

      final ref = _decodeReturnRefunds(
        r.refundsJson,
        fallbackMethod: r.refundMethod,
        total: r.total,
      );
      cashRefunds += ref.cash;
      cardRefunds += ref.card;
      walletRefunds += ref.wallet;
      creditRefunds += ref.credit;

      final cashierId = r.createdBy.trim().isNotEmpty
          ? r.createdBy.trim()
          : 'unknown';
      final acc = cashierAcc.putIfAbsent(cashierId, _CashierAcc.new);
      acc.returnsCount++;
      acc.returnsTotal += r.total;
    }

    final byCashier =
        cashierAcc.entries
            .map(
              (e) => DailySalesCashierBreakdown(
                memberId: e.key,
                memberName: memberNames[e.key] ?? 'مستخدم غير محدد',
                salesCount: e.value.salesCount,
                salesTotal: e.value.salesTotal,
                discountsTotal: e.value.discountsTotal,
                returnsCount: e.value.returnsCount,
                returnsTotal: e.value.returnsTotal,
              ),
            )
            .toList()
          ..sort((a, b) {
            final netCmp = b.netSalesTotal.compareTo(a.netSalesTotal);
            if (netCmp != 0) return netCmp;
            return a.memberName.compareTo(b.memberName);
          });

    var expensesTotal = 0;
    for (final e in expenseRows) {
      if (e.syncStatus == 'pending') pendingSyncCount++;
      expensesTotal += e.amount;
    }

    return DailySalesReportData(
      branchId: branchId,
      fromBusinessDay: normalizedFrom,
      toBusinessDay: normalizedTo,
      salesCount: saleRows.length,
      returnsCount: returnRows.length,
      voidsCount: voidsCount,
      partialReturnsCount: partialReturnsCount,
      grossTotal: grossTotal,
      discountsTotal: discountsTotal,
      salesTaxTotal: salesTaxTotal,
      returnsTaxTotal: returnsTaxTotal,
      salesTotal: salesTotal,
      returnsTotal: returnsTotal,
      voidsTotal: voidsTotal,
      partialReturnsTotal: partialReturnsTotal,
      salesCostTotal: salesCostTotal,
      returnsCostTotal: returnsCostTotal,
      salesByPayment: DailySalesPaymentBreakdown(
        cash: cashSales,
        card: cardSales,
        wallet: walletSales,
        credit: creditSales,
      ),
      refundsByPayment: DailySalesPaymentBreakdown(
        cash: cashRefunds,
        card: cardRefunds,
        wallet: walletRefunds,
        credit: creditRefunds,
      ),
      byCashier: byCashier,
      expensesTotal: expensesTotal,
      pendingSyncCount: pendingSyncCount,
    );
  }

  /// Watches [DailySalesReportData] reactively whenever local `sales`,
  /// `sale_returns`, or `members` rows change.
  Stream<DailySalesReportData> watchReport({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) {
    final normalizedFrom = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? fromBusinessDay
        : toBusinessDay;
    final normalizedTo = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? toBusinessDay
        : fromBusinessDay;

    return _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM ( '
          'SELECT id FROM sales WHERE branch_id = ? '
          'AND business_day >= ? AND business_day <= ? '
          'UNION ALL '
          'SELECT id FROM sale_returns WHERE branch_id = ? '
          'AND business_day >= ? AND business_day <= ? '
          'UNION ALL '
          'SELECT id FROM expenses WHERE branch_id = ? '
          'AND business_day >= ? AND business_day <= ? '
          ')',
          variables: <Variable<Object>>[
            Variable.withString(branchId),
            Variable.withString(normalizedFrom),
            Variable.withString(normalizedTo),
            Variable.withString(branchId),
            Variable.withString(normalizedFrom),
            Variable.withString(normalizedTo),
            Variable.withString(branchId),
            Variable.withString(normalizedFrom),
            Variable.withString(normalizedTo),
          ],
          readsFrom: <TableInfo<Table, Object?>>{
            _db.sales,
            _db.saleReturns,
            _db.expenses,
            _db.members,
          },
        )
        .watch()
        .asyncMap(
          (_) => getReport(
            branchId: branchId,
            fromBusinessDay: normalizedFrom,
            toBusinessDay: normalizedTo,
          ),
        );
  }
}

class _CashierAcc {
  int salesCount = 0;
  int salesTotal = 0;
  int discountsTotal = 0;
  int returnsCount = 0;
  int returnsTotal = 0;
}

int _readInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.truncate();
  return fallback;
}

int _sumLineSnapshotCost(String itemsJson, {required bool restockOnly}) {
  if (itemsJson.trim().isEmpty) return 0;
  try {
    final decoded = jsonDecode(itemsJson);
    if (decoded is! List) return 0;
    var sum = 0;
    for (final entry in decoded) {
      if (entry is! Map) continue;
      if (restockOnly && entry['restock'] == false) continue;
      final baseQty = _readInt(
        entry['baseQuantityMilli'],
        fallback: _readInt(entry['quantityMilli']),
      );
      if (baseQty <= 0) continue;
      final unitCostRaw = entry['unitCost'];
      if (unitCostRaw is int && unitCostRaw >= 0) {
        sum += roundMulDiv(baseQty, unitCostRaw, 1000);
        continue;
      }
      final saleQty = _readInt(entry['quantityMilli'], fallback: baseQty);
      final costPriceRaw = entry['costPrice'];
      if (costPriceRaw is int && costPriceRaw >= 0 && saleQty > 0) {
        sum += roundMulDiv(saleQty, costPriceRaw, 1000);
      }
    }
    return sum;
  } on Object {
    return 0;
  }
}

DailySalesPaymentBreakdown _decodeSalePayments(
  String paymentsJson, {
  required int total,
  required int changeDue,
}) {
  var cash = 0;
  var card = 0;
  var wallet = 0;
  var credit = 0;
  var remainingChange = changeDue;
  var sawValid = false;

  try {
    final decoded = jsonDecode(paymentsJson);
    if (decoded is List) {
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final method = entry['method'] as String?;
        final amount = _readInt(entry['amount']);
        if (method == null || amount < 0) continue;
        sawValid = true;
        var net = amount;
        if (method == 'cash' && remainingChange > 0) {
          final deduction = net < remainingChange ? net : remainingChange;
          net -= deduction;
          remainingChange -= deduction;
        }
        if (net <= 0) continue;
        switch (method) {
          case 'cash':
            cash += net;
          case 'card':
            card += net;
          case 'wallet':
            wallet += net;
          case 'credit':
            credit += net;
        }
      }
    }
  } on Object {
    // Fallback below if malformed.
  }

  if (!sawValid && total > 0) {
    cash = total;
  }

  return DailySalesPaymentBreakdown(
    cash: cash,
    card: card,
    wallet: wallet,
    credit: credit,
  );
}

DailySalesPaymentBreakdown _decodeReturnRefunds(
  String refundsJson, {
  required String fallbackMethod,
  required int total,
}) {
  var cash = 0;
  var card = 0;
  var wallet = 0;
  var credit = 0;
  var sawValid = false;

  try {
    final decoded = jsonDecode(refundsJson);
    if (decoded is List) {
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final method = entry['method'] as String?;
        final amount = _readInt(entry['amount']);
        if (method == null || amount < 0) continue;
        sawValid = true;
        if (amount == 0) continue;
        switch (method) {
          case 'cash':
            cash += amount;
          case 'card':
            card += amount;
          case 'wallet':
            wallet += amount;
          case 'credit':
            credit += amount;
        }
      }
    }
  } on Object {
    // Fallback below.
  }

  if (!sawValid && total > 0) {
    switch (fallbackMethod) {
      case 'card':
        card = total;
      case 'wallet':
        wallet = total;
      case 'credit':
        credit = total;
      default:
        cash = total;
    }
  }

  return DailySalesPaymentBreakdown(
    cash: cash,
    card: card,
    wallet: wallet,
    credit: credit,
  );
}
