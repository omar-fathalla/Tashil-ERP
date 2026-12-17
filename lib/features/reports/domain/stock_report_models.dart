import 'package:flutter/foundation.dart' show immutable;

/// Default inactivity threshold in days for classifying positive-stock items
/// as stagnant (`الأصناف الراكدة — متباعتش من 30 يوم`, `TAS2-27`).
const int kDefaultStagnantDays = 30;

/// Status filter tabs on the Stock & Shortages report (`TAS2-27`).
enum StockReportFilter {
  all('all', 'الكل'),
  lowStock('low_stock', 'تحت الحد'),
  outOfStock('out_of_stock', 'خلصانة'),
  stagnant('stagnant', 'راكدة');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;
}

/// One tracked product row in the offline Stock & Shortages report (`TAS2-27`).
///
/// All monetary fields are integer piastres (`core-schema §1.1`) and all
/// quantities are integer thousandths (`*Milli`).
@immutable
class StockReportItem {
  const new({
    required this.productId,
    required this.productName,
    required this.categoryName,
    required this.unitName,
    required this.unitDecimals,
    required this.quantityMilli,
    required this.minStockMilli,
    required this.costPrice,
    required this.sellingPrice,
    required this.costValue,
    required this.sellingValue,
    required this.productCreatedAtMs,
    required this.isOutOfStock,
    required this.isLowStock,
    required this.isStagnant,
    this.sku,
    this.categoryId,
    this.lastSoldAtMs,
  });

  final String productId;
  final String productName;
  final String? sku;
  final String? categoryId;
  final String categoryName;
  final String unitName;
  final int unitDecimals;

  /// Effective available quantity (`stock_snapshot + unprojected local
  /// movements`) in thousandths of the base unit (`*Milli`).
  final int quantityMilli;
  final int minStockMilli;

  /// Weighted-average cost per base unit in integer piastres.
  final int costPrice;

  /// Effective branch selling price per base unit in integer piastres.
  final int sellingPrice;

  /// Positive stock valuation at cost (`roundMulDiv(qty, costPrice, 1000)`).
  final int costValue;

  /// Positive stock valuation at selling price
  /// (`roundMulDiv(qty, sellingPrice, 1000)`).
  final int sellingValue;

  final int productCreatedAtMs;
  final int? lastSoldAtMs;

  /// `quantityMilli <= 0`.
  final bool isOutOfStock;

  /// Positive stock at or below minimum threshold
  /// (`0 < quantityMilli <= minStockMilli`).
  final bool isLowStock;

  /// `quantityMilli > 0` and not sold within the stagnant window (30 days).
  final bool isStagnant;

  /// Days elapsed since last sale (or product creation when never sold).
  int daysSinceLastSale(int asOfMs) {
    final refMs = lastSoldAtMs ?? productCreatedAtMs;
    final diff = asOfMs - refMs;
    if (diff <= 0) return 0;
    return diff ~/ Duration.millisecondsPerDay;
  }
}

/// Per-category valuation & shortage summary in exact integer piastres
/// (`TAS2-27` AC #1).
@immutable
class StockCategoryValuation {
  const new({
    required this.categoryName,
    required this.productCount,
    required this.totalQuantityMilli,
    required this.costValue,
    required this.sellingValue,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.stagnantCount,
    this.categoryId,
  });

  final String? categoryId;
  final String categoryName;
  final int productCount;
  final int totalQuantityMilli;
  final int costValue;
  final int sellingValue;
  final int lowStockCount;
  final int outOfStockCount;
  final int stagnantCount;
}

/// Complete offline-first branch Stock & Shortages report (`TAS2-27`).
@immutable
class StockReportData {
  const new({
    required this.branchId,
    required this.asOfMs,
    required this.stagnantDays,
    required this.totalProducts,
    required this.totalCostValue,
    required this.totalSellingValue,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.stagnantCount,
    required this.byCategory,
    required this.items,
  });

  factory empty({
    required String branchId,
    required int asOfMs,
    int stagnantDays = kDefaultStagnantDays,
  }) => StockReportData(
    branchId: branchId,
    asOfMs: asOfMs,
    stagnantDays: stagnantDays,
    totalProducts: 0,
    totalCostValue: 0,
    totalSellingValue: 0,
    lowStockCount: 0,
    outOfStockCount: 0,
    stagnantCount: 0,
    byCategory: const <StockCategoryValuation>[],
    items: const <StockReportItem>[],
  );

  final String branchId;
  final int asOfMs;
  final int stagnantDays;
  final int totalProducts;
  final int totalCostValue;
  final int totalSellingValue;
  final int lowStockCount;
  final int outOfStockCount;
  final int stagnantCount;
  final List<StockCategoryValuation> byCategory;
  final List<StockReportItem> items;

  bool get isEmpty => items.isEmpty;

  /// Filters [items] by [filter] and optional [categoryId] (use `'__NONE__'`
  /// for uncategorized items).
  List<StockReportItem> filterItems({
    StockReportFilter filter = StockReportFilter.all,
    String? categoryId,
  }) {
    return items
        .where((item) {
          if (categoryId != null) {
            if (categoryId == kUncategorizedKey) {
              if (item.categoryId != null && item.categoryId!.isNotEmpty) {
                return false;
              }
            } else if (item.categoryId != categoryId) {
              return false;
            }
          }
          return switch (filter) {
            StockReportFilter.all => true,
            StockReportFilter.lowStock => item.isLowStock,
            StockReportFilter.outOfStock => item.isOutOfStock,
            StockReportFilter.stagnant => item.isStagnant,
          };
        })
        .toList(growable: false);
  }
}

/// Sentinel key matching items without a category (`categoryId == null`).
const String kUncategorizedKey = '__UNCATEGORIZED__';
