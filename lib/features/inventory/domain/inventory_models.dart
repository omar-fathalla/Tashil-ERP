import 'package:flutter/foundation.dart' show immutable;

/// Canonical stock movement source types (`core-schema §5.1`).
///
/// Never change the meaning of an existing code.
enum StockMovementSourceType {
  opening('OPENING', 'رصيد أول المدة'),
  purchase('PURCHASE', 'استلام بضاعة'),
  purchaseReturn('PURCHASE_RETURN', 'مرتجع مشتريات'),
  sale('SALE', 'مبيعات'),
  saleReturn('SALE_RETURN', 'مرتجع مبيعات'),
  transferOut('TRANSFER_OUT', 'تحويل صادر'),
  transferIn('TRANSFER_IN', 'تحويل وارد'),
  count('COUNT', 'جرد وتسوية'),
  waste('WASTE', 'تالف وهالك');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static StockMovementSourceType? tryFromCode(String? code) {
    for (final v in values) {
      if (v.code == code) return v;
    }
    return null;
  }
}

/// Canonical reasons for stock waste / shrinkage documents (`Step 09`,
/// `TAS2-37`).
enum WasteReason {
  damaged('damaged', 'تالف'),
  expired('expired', 'منتهي الصلاحية'),
  spoilage('spoilage', 'هالك'),
  theft('theft', 'عجز / سرقة'),
  other('other', 'سبب آخر');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static WasteReason fromCode(String? code) {
    for (final v in values) {
      if (v.code == code) return v;
    }
    return WasteReason.other;
  }
}

/// Input line for committing an opening-balance document (`openingBalances`).
@immutable
class OpeningBalanceLineInput {
  const new({
    required this.productId,
    required this.quantityMilli,
    this.unitCost,
  });

  final String productId;

  /// Positive quantity in base-unit thousandths (`> 0`).
  final int quantityMilli;

  /// Optional unit cost override in integer piastres (`>= 0`). When `null`,
  /// defaults to the product's current `costPrice` snapshot.
  final int? unitCost;
}

/// Immutable line snapshot stored in `opening_balances.lines_json` and pushed
/// in the `openingBalances` outbox payload (`AGENTS.md` Rule #11).
@immutable
class OpeningBalanceLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.quantityMilli,
    required this.unitCost,
  });

  factory fromJson(Map<String, Object?> json) {
    return OpeningBalanceLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: (json['productName'] as String?) ?? '',
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      unitCost: (json['unitCost'] as num?)?.toInt() ?? 0,
    );
  }

  final int lineNo;
  final String productId;
  final String productName;
  final int quantityMilli;
  final int unitCost;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    'quantityMilli': quantityMilli,
    'unitCost': unitCost,
  };
}

/// Committed immutable opening-balance document.
@immutable
class CommittedOpeningBalance {
  const new({
    required this.id,
    required this.branchId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.lines,
    this.notes,
  });

  final String id;
  final String branchId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final List<OpeningBalanceLineSnapshot> lines;
  final String? notes;
}

/// One counted item inside a local stock-count draft (`stock_count_drafts`).
@immutable
class StockCountDraftItem {
  const new({
    required this.productId,
    required this.productName,
    required this.countedMilli,
    required this.expectedMilli,
    required this.unitCost,
    required this.updatedAtMs,
  });

  factory fromJson(Map<String, Object?> json) {
    return StockCountDraftItem(
      productId: json['productId']! as String,
      productName: (json['productName'] as String?) ?? '',
      countedMilli: (json['countedMilli']! as num).toInt(),
      expectedMilli: (json['expectedMilli']! as num).toInt(),
      unitCost: (json['unitCost'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  final String productId;
  final String productName;
  final int countedMilli;
  final int expectedMilli;
  final int unitCost;
  final int updatedAtMs;

  int get diffMilli => countedMilli - expectedMilli;

  Map<String, Object?> toJson() => <String, Object?>{
    'productId': productId,
    'productName': productName,
    'countedMilli': countedMilli,
    'expectedMilli': expectedMilli,
    'unitCost': unitCost,
    'updatedAtMs': updatedAtMs,
  };
}

/// Local-only mutable stock-count draft (`stock_count_drafts`). Never synced.
@immutable
class StockCountDraft {
  const new({
    required this.id,
    required this.branchId,
    required this.createdBy,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.items,
    this.categoryId,
    this.notes,
  });

  final String id;
  final String branchId;
  final String? categoryId;
  final String? notes;
  final String createdBy;
  final int createdAtMs;
  final int updatedAtMs;
  final List<StockCountDraftItem> items;
}

/// Direct input line for committing a stock count without a saved draft.
@immutable
class StockCountLineInput {
  const new({required this.productId, required this.countedMilli});

  final String productId;

  /// Physical counted quantity in base-unit thousandths (`>= 0`).
  final int countedMilli;
}

/// Immutable line snapshot stored in `stock_counts.lines_json` and pushed in
/// the `stockCounts` outbox payload (`core-schema §5.1`, `09-inventory.md`).
@immutable
class StockCountLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.expectedMilli,
    required this.countedMilli,
    required this.diffMilli,
    required this.unitCost,
    required this.diffValuePiastres,
  });

  factory fromJson(Map<String, Object?> json) {
    return StockCountLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: (json['productName'] as String?) ?? '',
      expectedMilli: (json['expectedMilli']! as num).toInt(),
      countedMilli: (json['countedMilli']! as num).toInt(),
      diffMilli: (json['diffMilli']! as num).toInt(),
      unitCost: (json['unitCost'] as num?)?.toInt() ?? 0,
      diffValuePiastres: (json['diffValuePiastres'] as num?)?.toInt() ?? 0,
    );
  }

  final int lineNo;
  final String productId;
  final String productName;
  final int expectedMilli;
  final int countedMilli;

  /// Exact signed variance: `countedMilli - expectedMilli`.
  final int diffMilli;
  final int unitCost;

  /// Signed valuation of this line's variance in integer piastres.
  final int diffValuePiastres;

  bool get hasDifference => diffMilli != 0;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    'expectedMilli': expectedMilli,
    'countedMilli': countedMilli,
    'diffMilli': diffMilli,
    'unitCost': unitCost,
    'diffValuePiastres': diffValuePiastres,
  };
}

/// Committed immutable stock-count document (`stockCounts`).
@immutable
class CommittedStockCount {
  const new({
    required this.id,
    required this.branchId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.lines,
    required this.diffLineCount,
    required this.totalDiffValuePiastres,
    this.categoryId,
    this.notes,
  });

  final String id;
  final String branchId;
  final String? categoryId;
  final String? notes;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final List<StockCountLineSnapshot> lines;
  final int diffLineCount;
  final int totalDiffValuePiastres;
}

/// Input line for committing a stock waste / shrinkage document (`stockWaste`).
@immutable
class StockWasteLineInput {
  const new({
    required this.productId,
    required this.quantityMilli,
    this.reason,
  });

  final String productId;

  /// Positive wasted quantity in base-unit thousandths (`> 0`).
  final int quantityMilli;

  /// Optional per-line reason overriding the document's top-level reason.
  final WasteReason? reason;
}

/// Immutable line snapshot stored in `stock_waste.lines_json` and pushed in
/// the `stockWaste` outbox payload.
@immutable
class StockWasteLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.quantityMilli,
    required this.unitCost,
    required this.lineCostPiastres,
    required this.reason,
  });

  factory fromJson(Map<String, Object?> json) {
    return StockWasteLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: (json['productName'] as String?) ?? '',
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      unitCost: (json['unitCost'] as num?)?.toInt() ?? 0,
      lineCostPiastres: (json['lineCostPiastres'] as num?)?.toInt() ?? 0,
      reason: WasteReason.fromCode(json['reason'] as String?),
    );
  }

  final int lineNo;
  final String productId;
  final String productName;
  final int quantityMilli;
  final int unitCost;
  final int lineCostPiastres;
  final WasteReason reason;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    'quantityMilli': quantityMilli,
    'unitCost': unitCost,
    'lineCostPiastres': lineCostPiastres,
    'reason': reason.code,
  };
}

/// Committed immutable stock-waste document (`stockWaste`).
@immutable
class CommittedStockWaste {
  const new({
    required this.id,
    required this.branchId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.reason,
    required this.lines,
    required this.totalCostPiastres,
    this.notes,
  });

  final String id;
  final String branchId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final WasteReason reason;
  final String? notes;
  final List<StockWasteLineSnapshot> lines;
  final int totalCostPiastres;
}

/// Read model for a cached server stock alert (`stock_alerts`).
@immutable
class StockAlertView {
  const new({
    required this.id,
    required this.branchId,
    required this.productId,
    required this.productName,
    required this.type,
    required this.flag,
    required this.quantityMilli,
    required this.resolved,
    required this.updatedAtMs,
    this.triggeredByDocId,
    this.resolvedAtMs,
  });

  final String id;
  final String branchId;
  final String productId;
  final String productName;
  final String type;
  final String flag;
  final int quantityMilli;
  final bool resolved;
  final int updatedAtMs;
  final String? triggeredByDocId;
  final int? resolvedAtMs;
}

/// Validation / business-rule error raised by `InventoryService`.
class InventoryException implements Exception {
  const new(this.messageAr);

  final String messageAr;

  @override
  String toString() => 'InventoryException: $messageAr';
}
