import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/reports/domain/best_sellers_models.dart';
import 'package:tashil_erp/features/reports/domain/stock_report_models.dart'
    show kUncategorizedKey;

const List<String> _rejectedSyncStatuses = <String>[
  'failed',
  'conflict',
  'poison',
];

/// Proportionally allocates an integer [delta] across [weights] using exact
/// `roundMulDiv` with deterministic remainder assignment to the largest weight
/// (identical to `allocateIntegerDelta` in
/// `functions/src/projector/dailyProductSales.ts`).
List<int> allocateIntegerDelta(int delta, List<int> weights) {
  final n = weights.length;
  if (n == 0) return const <int>[];
  if (delta == 0) return List<int>.filled(n, 0);

  var totalWeight = 0;
  var maxIdx = 0;
  var maxWeight = -1;
  for (var i = 0; i < n; i++) {
    final w = weights[i] > 0 ? weights[i] : 0;
    totalWeight += w;
    if (w > maxWeight) {
      maxWeight = w;
      maxIdx = i;
    }
  }

  final effectiveWeights = totalWeight > 0
      ? List<int>.generate(n, (i) => weights[i] > 0 ? weights[i] : 0)
      : List<int>.filled(n, 1);
  final denom = totalWeight > 0 ? totalWeight : n;
  final targetMaxIdx = totalWeight > 0 ? maxIdx : 0;

  final shares = List<int>.filled(n, 0);
  var assigned = 0;
  for (var i = 0; i < n; i++) {
    final share = roundMulDiv(delta, effectiveWeights[i], denom);
    shares[i] = share;
    assigned += share;
  }
  final remainder = delta - assigned;
  if (remainder != 0) {
    shares[targetMaxIdx] += remainder;
  }
  return shares;
}

/// Offline-first Best Sellers & Profit by Product/Category report service
/// (`TAS2-28`, `docs/plan/steps/15-reports-bigquery.md`).
///
/// Aggregates bounded local Drift `sales` and `sale_returns` rows for
/// `[fromBusinessDay, toBusinessDay]` using exact integer math matching
/// Cloud Functions `dailyProductSales` to the last piastre.
class BestSellersReportService {
  new(this._db);

  final AppDatabase _db;

  Future<BestSellersReportData> getReport({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) async {
    final fromDay = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? fromBusinessDay
        : toBusinessDay;
    final toDay = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? toBusinessDay
        : fromBusinessDay;

    if (branchId.trim().isEmpty) {
      return BestSellersReportData.empty(
        branchId: branchId,
        fromBusinessDay: fromDay,
        toBusinessDay: toDay,
      );
    }

    final salesRows =
        await (_db.select(_db.sales)..where(
              (t) =>
                  t.branchId.equals(branchId) &
                  t.businessDay.isBiggerOrEqualValue(fromDay) &
                  t.businessDay.isSmallerOrEqualValue(toDay) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();

    final returnRows =
        await (_db.select(_db.saleReturns)..where(
              (t) =>
                  t.branchId.equals(branchId) &
                  t.businessDay.isBiggerOrEqualValue(fromDay) &
                  t.businessDay.isSmallerOrEqualValue(toDay) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();

    if (salesRows.isEmpty && returnRows.isEmpty) {
      return BestSellersReportData.empty(
        branchId: branchId,
        fromBusinessDay: fromDay,
        toBusinessDay: toDay,
      );
    }

    final accMap = <String, _ProductAcc>{};

    for (final s in salesRows) {
      _foldDocumentLines(
        accMap: accMap,
        itemsJson: s.itemsJson,
        docTotal: s.total,
        docTax: s.tax,
        isSale: true,
      );
    }

    for (final r in returnRows) {
      _foldDocumentLines(
        accMap: accMap,
        itemsJson: r.itemsJson,
        docTotal: r.total,
        docTax: r.tax,
        isSale: false,
      );
    }

    if (accMap.isEmpty) {
      return BestSellersReportData.empty(
        branchId: branchId,
        fromBusinessDay: fromDay,
        toBusinessDay: toDay,
      );
    }

    final productRows = await (_db.select(
      _db.products,
    )..where((t) => t.id.isIn(accMap.keys))).get();
    final productById = <String, ProductRow>{
      for (final p in productRows) p.id: p,
    };

    final categoryRows = await (_db.select(
      _db.categories,
    )..where((t) => t.deletedAt.isNull())).get();
    final categoryNames = <String, String>{
      for (final c in categoryRows) c.id: c.name,
    };

    final unitRows = await (_db.select(
      _db.units,
    )..where((t) => t.deletedAt.isNull())).get();
    final unitById = <String, UnitRow>{for (final u in unitRows) u.id: u};

    var totalNetSales = 0;
    var totalTax = 0;
    var totalNetRevenueExVat = 0;
    var totalCost = 0;
    var totalGrossProfit = 0;

    final catAccMap = <String, _CategoryAcc>{};
    final items = <BestSellerProductRow>[];

    for (final a in accMap.values) {
      final netQty = a.soldQtyMilli - a.returnedQtyMilli;
      final netSales = a.salesTotal - a.returnsTotal;
      final netTax = a.salesTax - a.returnsTax;
      final netRevExVat = netSales - netTax;
      final netCost = a.salesCost - a.returnsCost;
      final grossProfit = netRevExVat - netCost;

      totalNetSales += netSales;
      totalTax += netTax;
      totalNetRevenueExVat += netRevExVat;
      totalCost += netCost;
      totalGrossProfit += grossProfit;

      final prod = productById[a.productId];
      final cleanCatId = (prod?.categoryId?.trim().isEmpty ?? true)
          ? null
          : prod!.categoryId!.trim();
      final catKey = cleanCatId ?? kUncategorizedKey;
      final catName = cleanCatId == null
          ? 'بدون تصنيف'
          : (categoryNames[cleanCatId] ?? 'بدون تصنيف');
      final unit = prod != null ? unitById[prod.baseUnitId] : null;
      final displayName = (prod?.name.trim().isNotEmpty ?? false)
          ? prod!.name.trim()
          : a.productName;

      catAccMap.putIfAbsent(
          catKey,
          () => _CategoryAcc(categoryId: cleanCatId, categoryName: catName),
        )
        ..productCount += 1
        ..netQuantityMilli += netQty
        ..netSalesTotal += netSales
        ..netRevenueExVat += netRevExVat
        ..costTotal += netCost
        ..grossProfit += grossProfit;

      items.add(
        BestSellerProductRow(
          productId: a.productId,
          productName: displayName,
          sku: prod?.sku,
          categoryId: cleanCatId,
          categoryName: catName,
          unitName: unit?.name ?? 'قطعة',
          unitDecimals: unit?.decimals ?? 0,
          soldQuantityMilli: a.soldQtyMilli,
          returnedQuantityMilli: a.returnedQtyMilli,
          netQuantityMilli: netQty,
          salesLineCount: a.salesLineCount,
          netSalesTotal: netSales,
          taxTotal: netTax,
          netRevenueExVat: netRevExVat,
          costTotal: netCost,
          grossProfit: grossProfit,
        ),
      );
    }

    final byCategory =
        catAccMap.values
            .map(
              (c) => CategoryProfitRow(
                categoryId: c.categoryId,
                categoryName: c.categoryName,
                productCount: c.productCount,
                netQuantityMilli: c.netQuantityMilli,
                netSalesTotal: c.netSalesTotal,
                netRevenueExVat: c.netRevenueExVat,
                costTotal: c.costTotal,
                grossProfit: c.grossProfit,
              ),
            )
            .toList(growable: false)
          ..sort((a, b) {
            final revCmp = b.netSalesTotal.compareTo(a.netSalesTotal);
            if (revCmp != 0) return revCmp;
            return a.categoryName.compareTo(b.categoryName);
          });

    return BestSellersReportData(
      branchId: branchId,
      fromBusinessDay: fromDay,
      toBusinessDay: toDay,
      totalNetSales: totalNetSales,
      totalTax: totalTax,
      totalNetRevenueExVat: totalNetRevenueExVat,
      totalCost: totalCost,
      totalGrossProfit: totalGrossProfit,
      byCategory: byCategory,
      items: List<BestSellerProductRow>.unmodifiable(items),
    );
  }

  /// Reactively watches [BestSellersReportData] for the given range.
  Stream<BestSellersReportData> watchReport({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) {
    return _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM sales WHERE branch_id = ?',
          variables: <Variable<Object>>[Variable.withString(branchId)],
          readsFrom: <TableInfo<Table, Object?>>{
            _db.sales,
            _db.saleReturns,
            _db.products,
            _db.categories,
            _db.units,
          },
        )
        .watch()
        .asyncMap(
          (_) => getReport(
            branchId: branchId,
            fromBusinessDay: fromBusinessDay,
            toBusinessDay: toBusinessDay,
          ),
        );
  }
}

void _foldDocumentLines({
  required Map<String, _ProductAcc> accMap,
  required String itemsJson,
  required int docTotal,
  required int docTax,
  required bool isSale,
}) {
  if (itemsJson.trim().isEmpty) return;
  final Object? decoded;
  try {
    decoded = jsonDecode(itemsJson);
  } on Object {
    return;
  }
  if (decoded is! List) return;

  final parsed = <_ParsedLine>[];
  var skippedTotalSum = 0;
  var skippedTaxSum = 0;
  for (final entry in decoded) {
    if (entry is! Map) continue;
    final lineTax = _readNonNegInt(entry['lineTax']);
    final lineTotal = _readNonNegInt(
      entry['lineTotal'],
      fallback: _readNonNegInt(entry['lineNet']) + lineTax,
    );
    final pid = entry['productId'];
    if (pid is! String || pid.trim().isEmpty) {
      skippedTotalSum += lineTotal;
      skippedTaxSum += lineTax;
      continue;
    }
    final cleanPid = pid.trim();
    final rawName = entry['productName'];
    final name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : cleanPid;
    final baseQty = _readNonNegInt(
      entry['baseQuantityMilli'],
      fallback: _readNonNegInt(entry['quantityMilli']),
    );
    final lineCost = _computeLineCost(entry, baseQty);
    parsed.add(
      _ParsedLine(
        productId: cleanPid,
        productName: name,
        baseQtyMilli: baseQty,
        lineTotal: lineTotal,
        lineTax: lineTax,
        lineCost: lineCost,
      ),
    );
  }

  if (parsed.isEmpty) return;

  var rawTotalSum = 0;
  var rawTaxSum = 0;
  final weights = <int>[];
  for (final l in parsed) {
    rawTotalSum += l.lineTotal;
    rawTaxSum += l.lineTax;
    weights.add(l.lineTotal);
  }

  final effectiveDocTotal = docTotal - skippedTotalSum;
  final effectiveDocTax = docTax - skippedTaxSum;
  final totalAdj = allocateIntegerDelta(
    effectiveDocTotal - rawTotalSum,
    weights,
  );
  final taxAdj = allocateIntegerDelta(effectiveDocTax - rawTaxSum, weights);

  for (var i = 0; i < parsed.length; i++) {
    final l = parsed[i];
    final adjTotal = l.lineTotal + totalAdj[i];
    final adjTax = l.lineTax + taxAdj[i];
    final acc = accMap.putIfAbsent(
      l.productId,
      () => _ProductAcc(productId: l.productId, productName: l.productName),
    );
    if (l.productName != l.productId) {
      acc.productName = l.productName;
    }
    if (isSale) {
      acc
        ..soldQtyMilli += l.baseQtyMilli
        ..salesLineCount += 1
        ..salesTotal += adjTotal
        ..salesTax += adjTax
        ..salesCost += l.lineCost;
    } else {
      acc
        ..returnedQtyMilli += l.baseQtyMilli
        ..returnsLineCount += 1
        ..returnsTotal += adjTotal
        ..returnsTax += adjTax
        ..returnsCost += l.lineCost;
    }
  }
}

int _readNonNegInt(Object? raw, {int fallback = 0}) {
  if (raw is int && raw >= 0) return raw;
  return fallback;
}

int _computeLineCost(Map<dynamic, dynamic> line, int baseQty) {
  if (baseQty <= 0) return 0;
  final unitCost = line['unitCost'];
  if (unitCost is int && unitCost >= 0) {
    return roundMulDiv(baseQty, unitCost, 1000);
  }
  final saleQty = _readNonNegInt(line['quantityMilli'], fallback: baseQty);
  final costPrice = line['costPrice'];
  if (costPrice is int && costPrice >= 0) {
    return roundMulDiv(saleQty, costPrice, 1000);
  }
  return 0;
}

class _ParsedLine {
  const new({
    required this.productId,
    required this.productName,
    required this.baseQtyMilli,
    required this.lineTotal,
    required this.lineTax,
    required this.lineCost,
  });

  final String productId;
  final String productName;
  final int baseQtyMilli;
  final int lineTotal;
  final int lineTax;
  final int lineCost;
}

class _ProductAcc {
  new({required this.productId, required this.productName});

  final String productId;
  String productName;
  int soldQtyMilli = 0;
  int returnedQtyMilli = 0;
  int salesLineCount = 0;
  int returnsLineCount = 0;
  int salesTotal = 0;
  int returnsTotal = 0;
  int salesTax = 0;
  int returnsTax = 0;
  int salesCost = 0;
  int returnsCost = 0;
}

class _CategoryAcc {
  new({required this.categoryId, required this.categoryName});

  final String? categoryId;
  final String categoryName;
  int productCount = 0;
  int netQuantityMilli = 0;
  int netSalesTotal = 0;
  int netRevenueExVat = 0;
  int costTotal = 0;
  int grossProfit = 0;
}
