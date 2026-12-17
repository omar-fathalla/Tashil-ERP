import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/reports/domain/stock_report_models.dart';

const List<String> _rejectedSyncStatuses = <String>[
  'failed',
  'conflict',
  'poison',
];

/// Offline-first Stock Valuation, Shortages & Stagnant Stock report service
/// (`TAS2-27`, `docs/plan/steps/15-reports-bigquery.md`).
///
/// Computes:
/// - Effective branch quantity (`stock_snapshot + unprojected local movements`)
///   via [StockReader] (`core-schema §5.4`).
/// - Valuation at weighted-average cost AND effective branch selling price
///   using exact integer `roundMulDiv` (zero `double`), rolled up by category.
/// - Low-stock (`0 < qty <= minStockMilli`), out-of-stock (`qty <= 0`), and
///   stagnant (`qty > 0` and no sale for `>= stagnantDays` days, default 30).
class StockReportService {
  new(this._db, {DateTime Function()? now})
    : _stockReader = StockReader(_db),
      _now = now ?? DateTime.now;

  final AppDatabase _db;
  final StockReader _stockReader;
  final DateTime Function() _now;

  /// Computes [StockReportData] for [branchId] as of [asOfMs] (defaults to
  /// current UTC epoch ms).
  Future<StockReportData> getReport({
    required String branchId,
    int? asOfMs,
    int stagnantDays = kDefaultStagnantDays,
  }) async {
    final effectiveAsOfMs = asOfMs ?? _now().toUtc().millisecondsSinceEpoch;
    if (branchId.trim().isEmpty) {
      return StockReportData.empty(
        branchId: branchId,
        asOfMs: effectiveAsOfMs,
        stagnantDays: stagnantDays,
      );
    }

    final products =
        await (_db.select(_db.products)
              ..where(
                (t) =>
                    t.deletedAt.isNull() &
                    t.isActive.equals(true) &
                    t.trackStock.equals(true),
              )
              ..orderBy(<OrderingTerm Function(Products)>[
                (t) => OrderingTerm.asc(t.name),
              ]))
            .get();

    if (products.isEmpty) {
      return StockReportData.empty(
        branchId: branchId,
        asOfMs: effectiveAsOfMs,
        stagnantDays: stagnantDays,
      );
    }

    final productIds = products.map((p) => p.id).toList(growable: false);
    final qtyMap = await _stockReader.availableMany(
      branchId: branchId,
      productIds: productIds,
    );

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

    final branchPriceRows =
        await (_db.select(_db.productBranchPrices)..where(
              (t) =>
                  t.branchId.equals(branchId) &
                  t.productUnitId.isNull() &
                  t.deletedAt.isNull(),
            ))
            .get();
    final branchPriceByProduct = <String, int>{
      for (final p in branchPriceRows) p.productId: p.sellingPrice,
    };

    // Derive branch-wide last sale timestamp per product (`TAS2-27` AC #3):
    // 1) Seed from `stock_snapshot.last_sale_at_ms` pulled from server
    //    `stockLevels.lastSaleAt` so sales from other devices in the branch
    //    (and across device reinstalls) are respected.
    // 2) Fold local non-rejected, non-voided sales within the stagnant window
    //    (`device_time >= asOfMs - stagnantWindowMs`) using `max(...)` so
    //    unprojected local sales update stagnation immediately without
    //    scanning unbounded historical sales on SUNMI V3.
    final stagnantWindowMs = stagnantDays * Duration.millisecondsPerDay;
    final cutoffMs = effectiveAsOfMs - stagnantWindowMs;

    final snapshotRows = await (_db.select(
      _db.stockSnapshot,
    )..where((t) => t.branchId.equals(branchId))).get();
    final lastSoldByProduct = <String, int>{};
    for (final row in snapshotRows) {
      final serverLastSale = row.lastSaleAtMs;
      if (serverLastSale != null) {
        lastSoldByProduct[row.productId] = serverLastSale;
      }
    }

    final saleRows =
        await (_db.select(_db.sales)..where(
              (t) =>
                  t.branchId.equals(branchId) &
                  t.deviceTime.isBiggerOrEqualValue(cutoffMs) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();

    final voidedSaleIds = <String>{};
    if (saleRows.isNotEmpty) {
      final recentSaleIds = saleRows.map((s) => s.id).toList(growable: false);
      for (var i = 0; i < recentSaleIds.length; i += 500) {
        final end = i + 500 > recentSaleIds.length
            ? recentSaleIds.length
            : i + 500;
        final chunk = recentSaleIds.sublist(i, end);
        final returns =
            await (_db.select(_db.saleReturns)..where(
                  (t) =>
                      t.branchId.equals(branchId) &
                      t.kind.equals('void') &
                      t.saleId.isIn(chunk) &
                      t.syncStatus.isNotIn(_rejectedSyncStatuses),
                ))
                .get();
        for (final r in returns) {
          voidedSaleIds.add(r.saleId);
        }
      }
    }

    for (final s in saleRows) {
      if (voidedSaleIds.contains(s.id)) continue;
      for (final pid in _extractSoldProductIds(s.itemsJson)) {
        final prev = lastSoldByProduct[pid];
        if (prev == null || s.deviceTime > prev) {
          lastSoldByProduct[pid] = s.deviceTime;
        }
      }
    }

    var totalCostValue = 0;
    var totalSellingValue = 0;
    var lowStockCount = 0;
    var outOfStockCount = 0;
    var stagnantCount = 0;

    final catAccMap = <String, _CategoryAcc>{};
    final items = <StockReportItem>[];

    for (final p in products) {
      final qtyMilli = qtyMap[p.id] ?? 0;
      final effectiveSellingPrice =
          branchPriceByProduct[p.id] ?? p.sellingPrice;
      final costPrice = p.costPrice > 0 ? p.costPrice : 0;
      final costValue = qtyMilli > 0
          ? roundMulDiv(qtyMilli, costPrice, 1000)
          : 0;
      final sellingValue = qtyMilli > 0
          ? roundMulDiv(qtyMilli, effectiveSellingPrice, 1000)
          : 0;

      final isOutOfStock = qtyMilli <= 0;
      final isLowStock =
          qtyMilli > 0 && p.minStockMilli > 0 && qtyMilli <= p.minStockMilli;
      final lastSoldAtMs = lastSoldByProduct[p.id];
      final referenceMs = lastSoldAtMs ?? p.createdAt;
      final isStagnant =
          qtyMilli > 0 && (effectiveAsOfMs - referenceMs) >= stagnantWindowMs;

      totalCostValue += costValue;
      totalSellingValue += sellingValue;
      if (isOutOfStock) outOfStockCount++;
      if (isLowStock) lowStockCount++;
      if (isStagnant) stagnantCount++;

      final cleanCatId = (p.categoryId?.trim().isEmpty ?? true)
          ? null
          : p.categoryId!.trim();
      final catKey = cleanCatId ?? kUncategorizedKey;
      final catName = cleanCatId == null
          ? 'بدون تصنيف'
          : (categoryNames[cleanCatId] ?? 'بدون تصنيف');
      final unit = unitById[p.baseUnitId];

      final acc =
          catAccMap.putIfAbsent(
              catKey,
              () => _CategoryAcc(categoryId: cleanCatId, categoryName: catName),
            )
            ..productCount += 1
            ..costValue += costValue
            ..sellingValue += sellingValue;
      if (qtyMilli > 0) acc.totalQuantityMilli += qtyMilli;
      if (isLowStock) acc.lowStockCount += 1;
      if (isOutOfStock) acc.outOfStockCount += 1;
      if (isStagnant) acc.stagnantCount += 1;

      items.add(
        StockReportItem(
          productId: p.id,
          productName: p.name,
          sku: p.sku,
          categoryId: cleanCatId,
          categoryName: catName,
          unitName: unit?.name ?? 'قطعة',
          unitDecimals: unit?.decimals ?? 0,
          quantityMilli: qtyMilli,
          minStockMilli: p.minStockMilli,
          costPrice: costPrice,
          sellingPrice: effectiveSellingPrice,
          costValue: costValue,
          sellingValue: sellingValue,
          productCreatedAtMs: p.createdAt,
          lastSoldAtMs: lastSoldAtMs,
          isOutOfStock: isOutOfStock,
          isLowStock: isLowStock,
          isStagnant: isStagnant,
        ),
      );
    }

    final byCategory =
        catAccMap.values
            .map(
              (a) => StockCategoryValuation(
                categoryId: a.categoryId,
                categoryName: a.categoryName,
                productCount: a.productCount,
                totalQuantityMilli: a.totalQuantityMilli,
                costValue: a.costValue,
                sellingValue: a.sellingValue,
                lowStockCount: a.lowStockCount,
                outOfStockCount: a.outOfStockCount,
                stagnantCount: a.stagnantCount,
              ),
            )
            .toList(growable: false)
          ..sort((a, b) {
            final valCmp = b.costValue.compareTo(a.costValue);
            if (valCmp != 0) return valCmp;
            final sellCmp = b.sellingValue.compareTo(a.sellingValue);
            if (sellCmp != 0) return sellCmp;
            return a.categoryName.compareTo(b.categoryName);
          });

    return StockReportData(
      branchId: branchId,
      asOfMs: effectiveAsOfMs,
      stagnantDays: stagnantDays,
      totalProducts: items.length,
      totalCostValue: totalCostValue,
      totalSellingValue: totalSellingValue,
      lowStockCount: lowStockCount,
      outOfStockCount: outOfStockCount,
      stagnantCount: stagnantCount,
      byCategory: byCategory,
      items: items,
    );
  }

  /// Reactively watches [StockReportData] whenever products, stock snapshots,
  /// local movements, branch prices, or sales change.
  Stream<StockReportData> watchReport({
    required String branchId,
    int? asOfMs,
    int stagnantDays = kDefaultStagnantDays,
  }) {
    return _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM products WHERE deleted_at IS NULL',
          readsFrom: <TableInfo<Table, Object?>>{
            _db.products,
            _db.categories,
            _db.units,
            _db.stockSnapshot,
            _db.localStockMovements,
            _db.productBranchPrices,
            _db.sales,
            _db.saleReturns,
          },
        )
        .watch()
        .asyncMap(
          (_) => getReport(
            branchId: branchId,
            asOfMs: asOfMs,
            stagnantDays: stagnantDays,
          ),
        );
  }
}

class _CategoryAcc {
  new({required this.categoryId, required this.categoryName});

  final String? categoryId;
  final String categoryName;
  int productCount = 0;
  int totalQuantityMilli = 0;
  int costValue = 0;
  int sellingValue = 0;
  int lowStockCount = 0;
  int outOfStockCount = 0;
  int stagnantCount = 0;
}

Iterable<String> _extractSoldProductIds(String itemsJson) {
  if (itemsJson.trim().isEmpty) return const <String>[];
  try {
    final decoded = jsonDecode(itemsJson);
    if (decoded is! List) return const <String>[];
    final ids = <String>[];
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final pid = entry['productId'];
      if (pid is String && pid.trim().isNotEmpty) {
        ids.add(pid.trim());
      }
    }
    return ids;
  } on Object {
    return const <String>[];
  }
}
