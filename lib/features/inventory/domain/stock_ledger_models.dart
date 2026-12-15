import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';

/// Filter mode for the branch stock-balance list (`TAS2-16`).
enum StockListFilter {
  all('الكل'),
  low('تحت الحد الأدنى'),
  outOrNegative('نفد أو سالب');

  new(this.labelAr);

  final String labelAr;
}

/// Date preset filter for a product's movement history (`TAS2-16`).
enum StockDatePreset {
  all('الكل'),
  today('اليوم'),
  last7Days('آخر 7 أيام'),
  last30Days('آخر 30 يوماً'),
  custom('فترة مخصصة');

  new(this.labelAr);

  final String labelAr;
}

/// Read model for one stock-tracked product with its live available balance
/// (`core-schema §5.4`) and exact integer cost valuation (`TAS2-16`).
@immutable
class ProductStockItem {
  const new({
    required this.productId,
    required this.name,
    required this.unitName,
    required this.availableMilli,
    required this.minStockMilli,
    required this.costPricePiastres,
    required this.costValuePiastres,
    this.sku,
    this.categoryId,
  });

  final String productId;
  final String name;
  final String? sku;
  final String? categoryId;
  final String unitName;

  /// Live available stock in base-unit thousandths (`StockReader.available`).
  final int availableMilli;

  /// Low-stock alert threshold in base-unit thousandths.
  final int minStockMilli;

  /// Weighted-average cost per base unit in integer piastres.
  final int costPricePiastres;

  /// Exact integer stock value:
  /// `roundMulDiv(costPricePiastres, availableMilli, 1000)`.
  final int costValuePiastres;

  bool get isOutOrNegative => availableMilli <= 0;
  bool get isLowStock => minStockMilli > 0 && availableMilli <= minStockMilli;
}

/// Aggregated summary + filtered items for the branch stock screen.
@immutable
class BranchStockSnapshot {
  const new({
    required this.items,
    required this.totalTrackedProducts,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.totalCostValuePiastres,
  });

  final List<ProductStockItem> items;
  final int totalTrackedProducts;
  final int lowStockCount;
  final int outOfStockCount;
  final int totalCostValuePiastres;
}

/// One stock movement entry in a product's ledger — merged from local
/// `local_stock_movements` (pending projection) and server `stockMovements`
/// (`core-schema §5.1`, `09-inventory.md Task 4`, `TAS2-16`, Decision #22).
@immutable
class StockMovementEntry {
  const new({
    required this.id,
    required this.branchId,
    required this.productId,
    required this.quantityMilli,
    required this.unitCostPiastres,
    required this.sourceTypeCode,
    required this.sourceId,
    required this.lineNo,
    required this.deviceSeq,
    required this.occurredAtMs,
    required this.isLocalPending,
    this.businessDay,
    this.createdBy,
    this.actorDisplayName,
  });

  /// Deterministic movement ID: `{SOURCE}_{sourceId}_{lineNo}`.
  final String id;
  final String branchId;
  final String productId;

  /// Signed base-unit thousandths (`+` in, `-` out).
  final int quantityMilli;

  /// Unit cost at movement time in integer piastres.
  final int unitCostPiastres;

  /// Canonical `sourceType` code (`OPENING`, `SALE`, `COUNT`, `WASTE`, etc.).
  final String sourceTypeCode;
  final String sourceId;
  final int lineNo;
  final int deviceSeq;

  /// Epoch ms UTC (`deviceTime` / `occurredAt`).
  final int occurredAtMs;

  /// `true` when sourced from `local_stock_movements` not yet projected on the
  /// server.
  final bool isLocalPending;
  final String? businessDay;

  /// Actor `memberId` from the originating document (`core-schema §5.1` / `§5.4`).
  /// Nullable for legacy rows created before Decision #22.
  final String? createdBy;

  /// Display name resolved strictly from the locally synced `members` table
  /// using [createdBy]; `null` when unknown or legacy (UI renders `'—'`).
  final String? actorDisplayName;

  StockMovementSourceType? get sourceType =>
      StockMovementSourceType.tryFromCode(sourceTypeCode);

  String get sourceTypeLabelAr => sourceType?.labelAr ?? sourceTypeCode;

  /// Short suffix of [sourceId] suitable for compact 58mm/360dp display.
  String get shortSourceId {
    final trimmed = sourceId.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length <= 8) return trimmed;
    return trimmed.substring(trimmed.length - 8);
  }

  /// Non-empty reference derived strictly from source document fields
  /// (`sourceType` + `sourceId`, Decision #22).
  String get referenceLabel {
    final shortId = shortSourceId;
    if (shortId.isEmpty) return sourceTypeLabelAr;
    return '$sourceTypeLabelAr #$shortId';
  }
}

/// Filter parameters for querying a product's movement history (`TAS2-16`).
@immutable
class StockMovementFilter {
  const new({this.sourceTypeCode, this.fromMs, this.toMs});

  /// Optional canonical `sourceType` code (`null` = all types).
  final String? sourceTypeCode;

  /// Inclusive lower bound in epoch ms UTC (`null` = unbounded).
  final int? fromMs;

  /// Inclusive upper bound in epoch ms UTC (`null` = unbounded).
  final int? toMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StockMovementFilter &&
          sourceTypeCode == other.sourceTypeCode &&
          fromMs == other.fromMs &&
          toMs == other.toMs;

  @override
  int get hashCode => Object.hash(sourceTypeCode, fromMs, toMs);
}

/// One paginated page returned by `StockMovementsRemoteSource`.
@immutable
class RemoteMovementsPage {
  const new({required this.entries, required this.hasMore, this.nextCursor});

  final List<StockMovementEntry> entries;
  final bool hasMore;
  final Object? nextCursor;
}

/// Result of loading a product's merged movement history.
@immutable
class ProductMovementsResult {
  const new({
    required this.movements,
    required this.loadedRemote,
    this.remoteLoadFailed = false,
    this.hasMoreRemote = false,
    this.nextRemoteCursor,
  });

  final List<StockMovementEntry> movements;

  /// `true` if server `stockMovements` were successfully fetched and merged.
  final bool loadedRemote;

  /// `true` if the remote server fetch failed and only local rows are shown.
  final bool remoteLoadFailed;

  /// `true` when additional older server movements can be fetched with
  /// [nextRemoteCursor].
  final bool hasMoreRemote;

  /// Opaque pagination cursor for the next remote page.
  final Object? nextRemoteCursor;
}
