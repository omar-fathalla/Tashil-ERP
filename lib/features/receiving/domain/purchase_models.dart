import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/money/money_math.dart';

/// Payment method recorded on a supplier receiving invoice (`TAS2-18`).
enum PurchasePaymentMethod {
  cash('cash', 'نقدي'),
  credit('credit', 'آجل');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static PurchasePaymentMethod parse(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'credit' => PurchasePaymentMethod.credit,
      _ => PurchasePaymentMethod.cash,
    };
  }
}

/// Typed Arabic domain exception thrown by `PurchaseService` (`TAS2-18`).
@immutable
class PurchaseException implements Exception {
  const new(this.messageAr);

  final String messageAr;

  @override
  String toString() => 'PurchaseException: $messageAr';
}

/// Caller input for a single receiving line (`TAS2-18`).
@immutable
class PurchaseLineInput {
  const new({
    required this.productId,
    required this.quantityMilli,
    required this.purchaseUnitCost,
    this.productUnitId,
    this.lineDiscount = 0,
    this.vatRateBp,
  });

  final String productId;

  /// Packaging unit ULID (`product_units.id`), or `null` for base unit.
  final String? productUnitId;

  /// Quantity in thousandths of the selected purchase unit (e.g. `2000` = 2
  /// cartons).
  final int quantityMilli;

  /// Unit cost in integer piastres per selected purchase unit
  /// (e.g. `12000` = 120.00 EGP per carton).
  final int purchaseUnitCost;

  /// Optional line-level discount in integer piastres (`>= 0`).
  final int lineDiscount;

  /// Optional explicit VAT rate in basis points (`1400` = 14%). When `null`,
  /// falls back to the product's `vatRateBp` or company default (or `0`).
  final int? vatRateBp;
}

/// Immutable printed & synced line snapshot on a `purchases` document
/// (`core-schema §1.4`, `§5.1`, `§5.3`, `AGENTS.md` Rule #11, `TAS2-18`).
@immutable
class PurchaseLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.baseQuantityMilli,
    required this.purchaseUnitCost,
    required this.unitCost,
    required this.lineDiscount,
    required this.vatRateBp,
    required this.lineGross,
    required this.lineNet,
    required this.lineTax,
    required this.lineTotal,
    this.productUnitId,
    this.trackStock = true,
  });

  factory fromJson(Map<String, Object?> json) {
    return PurchaseLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: (json['productName'] as String?) ?? '',
      productUnitId: json['productUnitId'] as String?,
      unitName: (json['unitName'] as String?) ?? '',
      unitFactorMilli: (json['unitFactorMilli'] as num?)?.toInt() ?? 1000,
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      baseQuantityMilli: (json['baseQuantityMilli']! as num).toInt(),
      purchaseUnitCost: (json['purchaseUnitCost']! as num).toInt(),
      unitCost: (json['unitCost']! as num).toInt(),
      lineDiscount: (json['lineDiscount'] as num?)?.toInt() ?? 0,
      vatRateBp: (json['vatRateBp'] as num?)?.toInt() ?? 0,
      lineGross: (json['lineGross']! as num).toInt(),
      lineNet: (json['lineNet']! as num).toInt(),
      lineTax: (json['lineTax']! as num).toInt(),
      lineTotal: (json['lineTotal']! as num).toInt(),
      trackStock: json['trackStock'] != false,
    );
  }

  final int lineNo;
  final String productId;
  final String productName;
  final String? productUnitId;
  final String unitName;

  /// Conversion factor snapshot in thousandths of base unit (1 carton of 12 =
  /// `12000`, base = `1000`).
  final int unitFactorMilli;

  /// Quantity in thousandths of the selected purchase unit.
  final int quantityMilli;

  /// Converted quantity in thousandths of the base unit
  /// (`roundMulDiv(quantityMilli, unitFactorMilli, 1000)`).
  final int baseQuantityMilli;

  /// Cost per selected purchase unit in integer piastres.
  final int purchaseUnitCost;

  /// Cost per **base** unit in integer piastres
  /// (`roundMulDiv(purchaseUnitCost, 1000, unitFactorMilli)`), used by the
  /// server projector for weighted-average `costPrice` (`§5.3`).
  final int unitCost;

  final int lineDiscount;
  final int vatRateBp;
  final int lineGross;
  final int lineNet;
  final int lineTax;
  final int lineTotal;
  final bool trackStock;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    'productUnitId': productUnitId,
    'unitName': unitName,
    'unitFactorMilli': unitFactorMilli,
    'quantityMilli': quantityMilli,
    'baseQuantityMilli': baseQuantityMilli,
    'purchaseUnitCost': purchaseUnitCost,
    'unitCost': unitCost,
    'lineDiscount': lineDiscount,
    'vatRateBp': vatRateBp,
    'lineGross': lineGross,
    'lineNet': lineNet,
    'lineTax': lineTax,
    'lineTotal': lineTotal,
    'trackStock': trackStock,
  };
}

/// Immutable committed supplier receiving invoice (`purchases`, `TAS2-18`).
@immutable
class CommittedPurchase {
  const new({
    required this.id,
    required this.purchaseNo,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.supplierName,
    required this.paymentMethod,
    required this.subTotal,
    required this.discount,
    required this.tax,
    required this.total,
    required this.lines,
    required this.syncStatus,
    this.supplierId,
    this.supplierInvoiceNo,
    this.notes,
    this.voidId,
    this.voidReason,
    this.voidedAtMs,
  });

  final String id;
  final String purchaseNo;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String? supplierId;
  final String supplierName;
  final String? supplierInvoiceNo;
  final PurchasePaymentMethod paymentMethod;
  final int subTotal;
  final int discount;
  final int tax;
  final int total;
  final String? notes;
  final List<PurchaseLineSnapshot> lines;
  final String syncStatus;

  /// Non-null when an immutable `purchase_voids` document exists for this
  /// purchase (`TAS2-20`). The original `purchases` row is never mutated.
  final String? voidId;
  final String? voidReason;
  final int? voidedAtMs;

  bool get isVoided => voidId != null && voidId!.isNotEmpty;
}

/// Immutable line snapshot stored inside a `purchaseVoids/{id}` document
/// (`TAS2-20`).
@immutable
class PurchaseVoidLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.baseQuantityMilli,
    required this.unitCost,
    required this.lineTotal,
    required this.trackStock,
    this.productUnitId,
  });

  factory fromJson(Map<String, Object?> json) {
    return PurchaseVoidLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: json['productName']! as String,
      productUnitId: json['productUnitId'] as String?,
      unitName: json['unitName']! as String,
      unitFactorMilli: (json['unitFactorMilli']! as num).toInt(),
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      baseQuantityMilli: (json['baseQuantityMilli']! as num).toInt(),
      unitCost: (json['unitCost']! as num).toInt(),
      lineTotal: (json['lineTotal']! as num).toInt(),
      trackStock: (json['trackStock'] as bool?) ?? true,
    );
  }

  final int lineNo;
  final String productId;
  final String productName;
  final String? productUnitId;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int baseQuantityMilli;
  final int unitCost;
  final int lineTotal;
  final bool trackStock;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    if (productUnitId != null) 'productUnitId': productUnitId,
    'unitName': unitName,
    'unitFactorMilli': unitFactorMilli,
    'quantityMilli': quantityMilli,
    'baseQuantityMilli': baseQuantityMilli,
    'unitCost': unitCost,
    'lineTotal': lineTotal,
    'trackStock': trackStock,
  };
}

/// Immutable committed purchase-void document (`purchaseVoids/{id}`, `TAS2-20`).
@immutable
class CommittedPurchaseVoid {
  const new({
    required this.id,
    required this.purchaseId,
    required this.purchaseNo,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.supplierName,
    required this.reason,
    required this.total,
    required this.lines,
    required this.syncStatus,
    this.supplierId,
    this.negativeStockProductIds = const <String>[],
  });

  final String id;
  final String purchaseId;
  final String purchaseNo;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String? supplierId;
  final String supplierName;
  final String reason;
  final int total;
  final List<PurchaseVoidLineSnapshot> lines;
  final String syncStatus;

  /// Tracked product IDs whose available balance went negative on void because
  /// part of the received stock had already been sold while
  /// `allowNegativeStock` was enabled (`TAS2-20`).
  final List<String> negativeStockProductIds;
}

/// Pre-void stock check summary so the UI can block or warn before voiding
/// (`TAS2-20`).
@immutable
class PurchaseVoidPrecheck {
  const new({
    required this.alreadyVoided,
    required this.blockedProductNames,
    required this.negativeStockProductNames,
    this.hasReturns = false,
  });

  final bool alreadyVoided;

  /// `true` when at least one committed `purchase_returns` document already
  /// exists for this purchase (`TAS2-43`), blocking a full void.
  final bool hasReturns;

  /// Products with insufficient stock AND `allowNegativeStock == false`.
  final List<String> blockedProductNames;

  /// Products with insufficient stock AND `allowNegativeStock == true`.
  final List<String> negativeStockProductNames;

  bool get canProceed =>
      !alreadyVoided && !hasReturns && blockedProductNames.isEmpty;
}

/// Caller input describing one line quantity to return from an existing
/// committed purchase invoice (`TAS2-43`).
@immutable
class PurchaseReturnLineInput {
  const new({required this.lineNo, required this.quantityMilli});

  /// Matches `PurchaseLineSnapshot.lineNo` on the original purchase.
  final int lineNo;

  /// Returned quantity in thousandths of the original line's purchase unit.
  final int quantityMilli;
}

/// Immutable line snapshot stored inside a `purchaseReturns/{id}` document
/// (`TAS2-43`).
@immutable
class PurchaseReturnLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.baseQuantityMilli,
    required this.unitCost,
    required this.vatRateBp,
    required this.lineNet,
    required this.lineTax,
    required this.lineTotal,
    required this.trackStock,
    this.productUnitId,
  });

  factory fromJson(Map<String, Object?> json) {
    return PurchaseReturnLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: json['productName']! as String,
      productUnitId: json['productUnitId'] as String?,
      unitName: json['unitName']! as String,
      unitFactorMilli: (json['unitFactorMilli']! as num).toInt(),
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      baseQuantityMilli: (json['baseQuantityMilli']! as num).toInt(),
      unitCost: (json['unitCost']! as num).toInt(),
      vatRateBp: (json['vatRateBp'] as num?)?.toInt() ?? 0,
      lineNet: (json['lineNet']! as num).toInt(),
      lineTax: (json['lineTax'] as num?)?.toInt() ?? 0,
      lineTotal: (json['lineTotal']! as num).toInt(),
      trackStock: (json['trackStock'] as bool?) ?? true,
    );
  }

  final int lineNo;
  final String productId;
  final String productName;
  final String? productUnitId;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int baseQuantityMilli;

  /// Exact original purchase line base-unit cost in integer piastres.
  final int unitCost;
  final int vatRateBp;
  final int lineNet;
  final int lineTax;
  final int lineTotal;
  final bool trackStock;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    if (productUnitId != null) 'productUnitId': productUnitId,
    'unitName': unitName,
    'unitFactorMilli': unitFactorMilli,
    'quantityMilli': quantityMilli,
    'baseQuantityMilli': baseQuantityMilli,
    'unitCost': unitCost,
    'vatRateBp': vatRateBp,
    'lineNet': lineNet,
    'lineTax': lineTax,
    'lineTotal': lineTotal,
    'trackStock': trackStock,
  };
}

/// Immutable committed supplier purchase return (`purchaseReturns/{id}`,
/// `TAS2-43`).
@immutable
class CommittedPurchaseReturn {
  const new({
    required this.id,
    required this.returnNo,
    required this.purchaseId,
    required this.purchaseNo,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.supplierName,
    required this.paymentMethod,
    required this.pricesIncludeVat,
    required this.reason,
    required this.subTotal,
    required this.tax,
    required this.total,
    required this.lines,
    required this.syncStatus,
    this.supplierId,
    this.negativeStockProductIds = const <String>[],
    this.syncErrorReason,
  });

  final String id;
  final String returnNo;
  final String purchaseId;
  final String purchaseNo;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String? supplierId;
  final String supplierName;
  final PurchasePaymentMethod paymentMethod;
  final bool pricesIncludeVat;
  final String reason;
  final int subTotal;
  final int tax;
  final int total;
  final List<PurchaseReturnLineSnapshot> lines;
  final String syncStatus;

  /// Tracked product IDs whose available balance went negative on return
  /// because `allowNegativeStock` was enabled.
  final List<String> negativeStockProductIds;

  /// Raw server rejection reason recorded on `sync_outbox.last_error` when
  /// [syncStatus] is `'failed'` or `'poison'`. Always format through
  /// [formatPurchaseReturnSyncErrorAr] before showing to users.
  final String? syncErrorReason;

  bool get hasSyncError => syncStatus == 'failed' || syncStatus == 'poison';
}

/// Fixed Arabic message displayed when `syncPush` rejects a supplier purchase
/// return because another device's return for the same invoice has not synced
/// to this device yet (`TAS2-43` follow-up).
const String kPurchaseReturnStaleSyncMessageAr =
    'تم رفض المرتجع من الخادم لوجود مرتجع آخر على نفس الفاتورة لم يتزامن بعد. '
    'يرجى تشغيل المزامنة ثم إعادة المحاولة.';

/// Maps a server `syncPush` rejection reason for `purchaseReturns` to a fixed,
/// user-safe Arabic message (never exposing raw codes or exceptions).
String formatPurchaseReturnSyncErrorAr(String? serverReason) {
  switch (serverReason?.trim()) {
    case 'purchase_return_line_net_mismatch':
    case 'purchase_return_line_tax_mismatch':
    case 'purchase_return_qty_exceeded':
      return kPurchaseReturnStaleSyncMessageAr;
    case 'purchase_already_voided':
      return 'تم رفض المرتجع لأن فاتورة الاستلام الأصلية تم إلغاؤها من جهاز '
          'آخر. يرجى تشغيل المزامنة لمراجعة الحالة.';
    default:
      return 'تعذّرت مزامنة مرتجع المشتريات مع الخادم. يرجى تشغيل المزامنة ثم '
          'إعادة المحاولة.';
  }
}

/// Pre-return stock and eligibility check summary (`TAS2-43`).
@immutable
class PurchaseReturnPrecheck {
  const new({
    required this.purchaseVoided,
    required this.blockedProductNames,
    required this.negativeStockProductNames,
  });

  final bool purchaseVoided;
  final List<String> blockedProductNames;
  final List<String> negativeStockProductNames;

  bool get canProceed => !purchaseVoided && blockedProductNames.isEmpty;
}

/// Infers whether a committed purchase used VAT-inclusive pricing from its
/// stored line snapshots (falls back to `false` when all lines are 0% VAT).
bool inferPurchasePricesIncludeVat(List<PurchaseLineSnapshot> lines) {
  for (final line in lines) {
    if (line.lineTax > 0) {
      return line.lineTotal == line.lineNet;
    }
  }
  return false;
}

/// Cumulative already-returned quantities and amounts for one original
/// purchase line across prior `purchase_returns` documents (`TAS2-43`).
@immutable
class PurchaseLineReturnProgress {
  const new({
    this.baseQuantityMilli = 0,
    this.netPiastres = 0,
    this.taxPiastres = 0,
  });

  final int baseQuantityMilli;
  final int netPiastres;
  final int taxPiastres;
}

/// Computes exact pro-rata return amounts for returning [quantityMilli] of
/// [originalLine] at the original purchase's `unitCost` and VAT mode
/// (`core-schema §1.4`, `TAS2-43`).
///
/// Tracks cumulative [prior] returns so partial returns can never over-credit
/// the supplier across rounding boundaries (e.g. `lineNet = 200` for 3 units
/// returned `1 + 1 + 1` → `67 + 67 + 66 = 200`, never `201`): when a return
/// completes the full original quantity, exact remaining net & tax are used;
/// intermediate partial returns are capped at the remaining unreturned amounts.
PurchaseReturnLineSnapshot computeProRataReturnLine({
  required PurchaseLineSnapshot originalLine,
  required int quantityMilli,
  required bool pricesIncludeVat,
  PurchaseLineReturnProgress prior = const PurchaseLineReturnProgress(),
}) {
  final baseQtyMilli = computeBaseQuantityMilli(
    quantityMilli: quantityMilli,
    unitFactorMilli: originalLine.unitFactorMilli,
  );
  final remainingNet = originalLine.lineNet - prior.netPiastres;
  final safeRemainingNet = remainingNet < 0 ? 0 : remainingNet;
  final remainingTax = originalLine.lineTax - prior.taxPiastres;
  final safeRemainingTax = remainingTax < 0 ? 0 : remainingTax;

  final int lineNet;
  final int lineTax;
  if (prior.baseQuantityMilli + baseQtyMilli ==
      originalLine.baseQuantityMilli) {
    lineNet = safeRemainingNet;
    lineTax = safeRemainingTax;
  } else {
    final rawNet = roundMulDiv(
      originalLine.lineNet,
      baseQtyMilli,
      originalLine.baseQuantityMilli,
    );
    lineNet = rawNet > safeRemainingNet ? safeRemainingNet : rawNet;
    final rawTax = pricesIncludeVat
        ? roundMulDiv(
            lineNet,
            originalLine.vatRateBp,
            10000 + originalLine.vatRateBp,
          )
        : roundMulDiv(lineNet, originalLine.vatRateBp, 10000);
    lineTax = rawTax > safeRemainingTax ? safeRemainingTax : rawTax;
  }
  final lineTotal = pricesIncludeVat ? lineNet : lineNet + lineTax;

  return PurchaseReturnLineSnapshot(
    lineNo: originalLine.lineNo,
    productId: originalLine.productId,
    productName: originalLine.productName,
    productUnitId: originalLine.productUnitId,
    unitName: originalLine.unitName,
    unitFactorMilli: originalLine.unitFactorMilli,
    quantityMilli: quantityMilli,
    baseQuantityMilli: baseQtyMilli,
    unitCost: originalLine.unitCost,
    vatRateBp: originalLine.vatRateBp,
    lineNet: lineNet,
    lineTax: lineTax,
    lineTotal: lineTotal,
    trackStock: originalLine.trackStock,
  );
}

/// Local-only mutable draft line for an in-progress receiving invoice
/// (`AGENTS.md` Rule #7, `TAS2-18` / `TAS2-19`).
@immutable
class PurchaseDraftLine {
  const new({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.purchaseUnitCost,
    this.productUnitId,
    this.lineDiscount = 0,
    this.vatRateBp = 0,
  });

  factory fromJson(Map<String, Object?> json) {
    return PurchaseDraftLine(
      productId: json['productId']! as String,
      productName: (json['productName'] as String?) ?? '',
      productUnitId: json['productUnitId'] as String?,
      unitName: (json['unitName'] as String?) ?? '',
      unitFactorMilli: (json['unitFactorMilli'] as num?)?.toInt() ?? 1000,
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      purchaseUnitCost: (json['purchaseUnitCost']! as num).toInt(),
      lineDiscount: (json['lineDiscount'] as num?)?.toInt() ?? 0,
      vatRateBp: (json['vatRateBp'] as num?)?.toInt() ?? 0,
    );
  }

  final String productId;
  final String productName;
  final String? productUnitId;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int purchaseUnitCost;
  final int lineDiscount;
  final int vatRateBp;

  Map<String, Object?> toJson() => <String, Object?>{
    'productId': productId,
    'productName': productName,
    'productUnitId': productUnitId,
    'unitName': unitName,
    'unitFactorMilli': unitFactorMilli,
    'quantityMilli': quantityMilli,
    'purchaseUnitCost': purchaseUnitCost,
    'lineDiscount': lineDiscount,
    'vatRateBp': vatRateBp,
  };
}

/// Local-only mutable receiving invoice draft (never syncs).
@immutable
class PurchaseDraft {
  const new({
    required this.id,
    required this.branchId,
    required this.supplierName,
    required this.paymentMethod,
    required this.invoiceDiscount,
    required this.createdBy,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.lines,
    this.supplierId,
    this.supplierInvoiceNo,
    this.notes,
  });

  final String id;
  final String branchId;
  final String? supplierId;
  final String supplierName;
  final String? supplierInvoiceNo;
  final PurchasePaymentMethod paymentMethod;
  final int invoiceDiscount;
  final String? notes;
  final String createdBy;
  final int createdAtMs;
  final int updatedAtMs;
  final List<PurchaseDraftLine> lines;
}

/// Converts a purchase-unit quantity (`*Milli`) into base-unit quantity
/// (`*Milli`) using exact half-away-from-zero integer rounding (§1.4, §5.1).
///
/// Example: 2 cartons (`2000`) × factor 12 (`12000`) = 24 base units (`24000`).
int computeBaseQuantityMilli({
  required int quantityMilli,
  required int unitFactorMilli,
}) {
  if (quantityMilli <= 0) {
    throw RangeError.value(quantityMilli, 'quantityMilli', 'must be > 0');
  }
  if (unitFactorMilli <= 0) {
    throw RangeError.value(unitFactorMilli, 'unitFactorMilli', 'must be > 0');
  }
  return roundMulDiv(quantityMilli, unitFactorMilli, 1000);
}

/// Converts a purchase-unit cost (integer piastres per purchase unit) into
/// integer piastres per **base** unit using half-away-from-zero rounding
/// (`§1.4`, `§5.3`).
///
/// Example: 120.00 EGP/carton (`12000`) ÷ factor 12 (`12000`) = 10.00 EGP/unit
/// (`1000`).
int computeBaseUnitCost({
  required int purchaseUnitCost,
  required int unitFactorMilli,
}) {
  if (purchaseUnitCost < 0) {
    throw RangeError.value(
      purchaseUnitCost,
      'purchaseUnitCost',
      'must be >= 0',
    );
  }
  if (unitFactorMilli <= 0) {
    throw RangeError.value(unitFactorMilli, 'unitFactorMilli', 'must be > 0');
  }
  return roundMulDiv(purchaseUnitCost, 1000, unitFactorMilli);
}

/// Computes the effective base-unit cost in integer piastres from the line's
/// net amount ([lineNet], after line discount and allocated invoice discount,
/// excluding recoverable exclusive VAT) divided by [baseQuantityMilli]
/// (`§1.4`, `§5.3`, `TAS2-18`).
///
/// Example: 3 units (`3000`) × 10.00 EGP − 1.00 EGP discount = `lineNet` 29.00
/// (`2900`) → `roundMulDiv(2900, 1000, 3000) = 967` (9.67 EGP/unit).
int computeNetBaseUnitCost({
  required int lineNet,
  required int baseQuantityMilli,
}) {
  if (lineNet < 0) {
    throw RangeError.value(lineNet, 'lineNet', 'must be >= 0');
  }
  if (baseQuantityMilli <= 0) {
    throw RangeError.value(
      baseQuantityMilli,
      'baseQuantityMilli',
      'must be > 0',
    );
  }
  return roundMulDiv(lineNet, 1000, baseQuantityMilli);
}

/// Computes company-wide weighted average cost per `core-schema §5.3` using
/// exact BigInt half-away-from-zero integer division (mirrors
/// `functions/src/projector/registry.ts#computeWeightedAverageCost` 1-to-1):
///
/// - When `inQtyMilli <= 0`: returns `oldCostPiastres`.
/// - When `oldQtyMilli <= 0`: returns `inCostPiastres`.
/// - Otherwise: `roundDiv(oldQty * oldCost + inQty * inCost, oldQty + inQty)`.
int computeWeightedAverageCost({
  required int oldQtyMilli,
  required int oldCostPiastres,
  required int inQtyMilli,
  required int inCostPiastres,
}) {
  if (inQtyMilli <= 0) return oldCostPiastres;
  if (oldQtyMilli <= 0) return inCostPiastres;

  final oldQty = BigInt.from(oldQtyMilli);
  final oldCost = BigInt.from(oldCostPiastres);
  final inQty = BigInt.from(inQtyMilli);
  final inCost = BigInt.from(inCostPiastres);

  final numerator = oldQty * oldCost + inQty * inCost;
  final denominator = oldQty + inQty;

  final negative = numerator.isNegative;
  final absNum = numerator.abs();
  final two = BigInt.two;
  final quotient = (absNum * two + denominator) ~/ (denominator * two);
  return (negative ? -quotient : quotient).toInt();
}
