import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/features/reports/domain/stock_report_models.dart'
    show kUncategorizedKey;

/// Default max ranked items in the Best Sellers report (`TAS2-28` AC #2).
const int kBestSellersTopLimit = 20;

/// Ranking criteria for the Best Sellers report (`TAS2-28` AC #1).
enum BestSellersSortBy {
  quantity('quantity', 'بالكمية'),
  revenue('revenue', 'بالقيمة'),
  profit('profit', 'بالربح');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;
}

/// One product's aggregated sales performance over a business-day range
/// (`TAS2-28`). All money fields are integer piastres and quantities are
/// integer thousandths (`*Milli`).
@immutable
class BestSellerProductRow {
  const new({
    required this.productId,
    required this.productName,
    required this.categoryName,
    required this.unitName,
    required this.unitDecimals,
    required this.soldQuantityMilli,
    required this.returnedQuantityMilli,
    required this.netQuantityMilli,
    required this.salesLineCount,
    required this.netSalesTotal,
    required this.taxTotal,
    required this.netRevenueExVat,
    required this.costTotal,
    required this.grossProfit,
    this.sku,
    this.categoryId,
  });

  final String productId;
  final String productName;
  final String? sku;
  final String? categoryId;
  final String categoryName;
  final String unitName;
  final int unitDecimals;
  final int soldQuantityMilli;
  final int returnedQuantityMilli;
  final int netQuantityMilli;
  final int salesLineCount;

  /// Net sales value (including VAT) in integer piastres (`sales - returns`).
  final int netSalesTotal;
  final int taxTotal;

  /// Net revenue excluding VAT (`netSalesTotal - taxTotal`).
  final int netRevenueExVat;
  final int costTotal;

  /// Gross profit in integer piastres (`netRevenueExVat - costTotal`).
  final int grossProfit;
}

/// Aggregated sales & gross profit per category over a date range
/// (`docs/plan/steps/15-reports-bigquery.md`).
@immutable
class CategoryProfitRow {
  const new({
    required this.categoryName,
    required this.productCount,
    required this.netQuantityMilli,
    required this.netSalesTotal,
    required this.netRevenueExVat,
    required this.costTotal,
    required this.grossProfit,
    this.categoryId,
  });

  final String? categoryId;
  final String categoryName;
  final int productCount;
  final int netQuantityMilli;
  final int netSalesTotal;
  final int netRevenueExVat;
  final int costTotal;
  final int grossProfit;
}

/// Complete offline-first Best Sellers & Profit by Product/Category report
/// (`TAS2-28`).
@immutable
class BestSellersReportData {
  const new({
    required this.branchId,
    required this.fromBusinessDay,
    required this.toBusinessDay,
    required this.totalNetSales,
    required this.totalTax,
    required this.totalNetRevenueExVat,
    required this.totalCost,
    required this.totalGrossProfit,
    required this.byCategory,
    required this.items,
  });

  factory empty({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) => BestSellersReportData(
    branchId: branchId,
    fromBusinessDay: fromBusinessDay,
    toBusinessDay: toBusinessDay,
    totalNetSales: 0,
    totalTax: 0,
    totalNetRevenueExVat: 0,
    totalCost: 0,
    totalGrossProfit: 0,
    byCategory: const <CategoryProfitRow>[],
    items: const <BestSellerProductRow>[],
  );

  final String branchId;
  final String fromBusinessDay;
  final String toBusinessDay;
  final int totalNetSales;
  final int totalTax;
  final int totalNetRevenueExVat;
  final int totalCost;
  final int totalGrossProfit;
  final List<CategoryProfitRow> byCategory;
  final List<BestSellerProductRow> items;

  bool get isEmpty => items.isEmpty;

  /// Returns up to [limit] (default 20) products filtered by optional
  /// [categoryId] (use [kUncategorizedKey] for uncategorized) and sorted by
  /// [sortBy].
  List<BestSellerProductRow> topItems({
    BestSellersSortBy sortBy = BestSellersSortBy.quantity,
    String? categoryId,
    int limit = kBestSellersTopLimit,
  }) {
    final filtered =
        items
            .where((item) {
              if (categoryId == null) return true;
              if (categoryId == kUncategorizedKey) {
                return item.categoryId == null || item.categoryId!.isEmpty;
              }
              return item.categoryId == categoryId;
            })
            .toList(growable: true)
          ..sort((a, b) {
            final primary = switch (sortBy) {
              BestSellersSortBy.quantity => b.netQuantityMilli.compareTo(
                a.netQuantityMilli,
              ),
              BestSellersSortBy.revenue => b.netSalesTotal.compareTo(
                a.netSalesTotal,
              ),
              BestSellersSortBy.profit => b.grossProfit.compareTo(
                a.grossProfit,
              ),
            };
            if (primary != 0) return primary;
            final revTie = b.netSalesTotal.compareTo(a.netSalesTotal);
            if (revTie != 0) return revTie;
            return a.productName.compareTo(b.productName);
          });

    if (limit > 0 && filtered.length > limit) {
      return filtered.sublist(0, limit);
    }
    return List<BestSellerProductRow>.unmodifiable(filtered);
  }
}
