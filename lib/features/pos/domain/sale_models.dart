import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/money/money_math.dart';

/// User-facing validation or authorization error thrown by `SalesService`
/// (`TAS2-21`).
class SaleException implements Exception {
  const new(this.messageAr, {this.code = 'sale_invalid'});

  final String messageAr;
  final String code;

  @override
  String toString() => messageAr;
}

/// Tender method recorded on `sales.payments[]` and `saleReturns.refundMethod`
/// (`tashil-erp.dbml`).
enum SalePaymentMethod {
  cash('cash', 'نقدي'),
  card('card', 'بطاقة'),
  wallet('wallet', 'محفظة'),
  credit('credit', 'آجل');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static SalePaymentMethod parse(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'card' => SalePaymentMethod.card,
      'wallet' => SalePaymentMethod.wallet,
      'credit' => SalePaymentMethod.credit,
      _ => SalePaymentMethod.cash,
    };
  }
}

/// Kind of immutable `saleReturns/{id}` document (`core-schema §0.3`,
/// `tashil-erp.dbml`).
enum SaleReturnKind {
  voidSale('void', 'إلغاء فاتورة'),
  partialReturn('return', 'مرتجع مبيعات');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static SaleReturnKind parse(String raw) {
    return raw.trim().toLowerCase() == 'void'
        ? SaleReturnKind.voidSale
        : SaleReturnKind.partialReturn;
  }
}

/// Formats a printed POS invoice number per `sync-strategy §2.1` and `TAS2-21`:
/// `{prefix}-{yyyyMMdd}-{seq}` where `seq` is the monotonic device sequence
/// that never resets per day (zero-padded to at least 4 digits, e.g.
/// `POS1-20261216-0001`).
String formatSaleInvoiceNo({
  required String prefix,
  required String businessDay,
  required int deviceSeq,
}) {
  final cleanPrefix = prefix.trim().isEmpty
      ? 'POS1'
      : prefix.trim().toUpperCase();
  final paddedSeq = deviceSeq.toString().padLeft(4, '0');
  return '$cleanPrefix-$businessDay-$paddedSeq';
}

/// Formats a printed POS void/return number per `tashil-erp.dbml`:
/// `{prefix}-{yyyyMMdd}-R-{seq}` using the same monotonic device sequence.
String formatSaleReturnNo({
  required String prefix,
  required String businessDay,
  required int deviceSeq,
}) {
  final cleanPrefix = prefix.trim().isEmpty
      ? 'POS1'
      : prefix.trim().toUpperCase();
  final paddedSeq = deviceSeq.toString().padLeft(4, '0');
  return '$cleanPrefix-$businessDay-R-$paddedSeq';
}

/// Input line for committing a POS sale (`TAS2-21`).
@immutable
class SaleLineInput {
  const new({
    required this.productId,
    required this.quantityMilli,
    this.productUnitId,
    this.barcode,
    this.unitPriceOverride,
    this.lineDiscount = 0,
    this.scaleLabelPricePiastres,
    this.scaleLabelCount,
  });

  final String productId;

  /// Quantity in thousandths of the selected sale unit (`*Milli`, `> 0`).
  final int quantityMilli;

  /// Optional packaging unit ULID from `product_units` (`null` = base unit).
  final String? productUnitId;

  /// Optional scanned barcode snapshot for audit/receipt reference (required
  /// when [scaleLabelPricePiastres] is set).
  final String? barcode;

  /// Optional overridden selling price in integer piastres per sale unit.
  /// Requires `pos.price_override` on `createdBy` or `approvedBy` when it
  /// differs from the resolved catalog price.
  final int? unitPriceOverride;

  /// Line-level discount in integer piastres (`>= 0`). Requires `pos.discount`
  /// on `createdBy` or `approvedBy` when `> 0`.
  final int lineDiscount;

  /// Optional exact total sticker price in integer piastres for price-embedded
  /// EAN-13 scale barcode lines (`core-schema §3.5`). Verified against
  /// [barcode] so cashiers can sell weighed stickers at the exact label price
  /// without `pos.price_override`, while [quantityMilli] carries the derived
  /// weight for accurate stock deduction.
  final int? scaleLabelPricePiastres;

  /// Number of identical price-embedded scale labels aggregated on this line
  /// (defaults to `1` when [scaleLabelPricePiastres] is non-null).
  final int? scaleLabelCount;
}

/// Payment tender input for a POS sale (`sales.payments[]`).
@immutable
class SalePaymentInput {
  const new({required this.method, required this.amount, this.reference});

  final SalePaymentMethod method;

  /// Tendered amount in integer piastres (`> 0`).
  final int amount;

  /// Optional card/wallet terminal reference.
  final String? reference;
}

/// Immutable buyer/ETA receiver snapshot captured at sale commit time
/// (`tashil-erp.dbml`, `AGENTS.md` Rule #11).
@immutable
class SaleBuyerSnapshot {
  const new({
    required this.buyerType,
    required this.name,
    this.phone,
    this.taxId,
    this.nationalId,
    this.addressJson,
  });

  factory fromJson(Map<String, Object?> json) {
    return SaleBuyerSnapshot(
      buyerType: (json['buyerType'] as String?) ?? 'P',
      name: (json['name'] as String?) ?? '',
      phone: json['phone'] as String?,
      taxId: json['taxId'] as String?,
      nationalId: json['nationalId'] as String?,
      addressJson: json['addressJson'] as String?,
    );
  }

  final String buyerType;
  final String name;
  final String? phone;
  final String? taxId;
  final String? nationalId;
  final String? addressJson;

  Map<String, Object?> toJson() => <String, Object?>{
    'buyerType': buyerType,
    'name': name,
    'phone': phone,
    'taxId': taxId,
    'nationalId': nationalId,
    'addressJson': addressJson,
  };
}

/// Immutable line snapshot persisted on `sales.itemsJson` and pushed in the
/// `sales/{id}` Firestore payload (`core-schema §1.4`, `§5.1`, `AGENTS.md`
/// Rule #11, `TAS2-21`).
@immutable
class SaleLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.baseQuantityMilli,
    required this.unitPrice,
    required this.unitCost,
    required this.costPrice,
    required this.priceOverridden,
    required this.lineDiscount,
    required this.vatRateBp,
    required this.lineGross,
    required this.lineNet,
    required this.lineTax,
    required this.lineTotal,
    required this.trackStock,
    this.offerId,
    this.offerRevision,
    this.offerName,
    this.offerDiscount = 0,
    this.barcode,
    this.productUnitId,
    this.scaleLabelPricePiastres,
    this.scaleLabelCount,
    this.etaUnitCode,
    this.etaItemType,
    this.etaItemCode,
    this.etaTaxType,
    this.etaTaxSubtype,
  });

  factory fromJson(Map<String, Object?> json) {
    return SaleLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: json['productName']! as String,
      barcode: json['barcode'] as String?,
      productUnitId: json['productUnitId'] as String?,
      scaleLabelPricePiastres: (json['scaleLabelPricePiastres'] as num?)
          ?.toInt(),
      scaleLabelCount: (json['scaleLabelCount'] as num?)?.toInt(),
      unitName: json['unitName']! as String,
      unitFactorMilli: (json['unitFactorMilli']! as num).toInt(),
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      baseQuantityMilli: (json['baseQuantityMilli']! as num).toInt(),
      unitPrice: (json['unitPrice']! as num).toInt(),
      unitCost: (json['unitCost']! as num).toInt(),
      costPrice: (json['costPrice']! as num).toInt(),
      priceOverridden: (json['priceOverridden'] as bool?) ?? false,
      lineDiscount: (json['lineDiscount'] as num?)?.toInt() ?? 0,
      offerId: json['offerId'] as String?,
      offerRevision: (json['offerRevision'] as num?)?.toInt(),
      offerName: json['offerName'] as String?,
      offerDiscount: (json['offerDiscount'] as num?)?.toInt() ?? 0,
      vatRateBp: (json['vatRateBp'] as num?)?.toInt() ?? 0,
      lineGross: (json['lineGross']! as num).toInt(),
      lineNet: (json['lineNet']! as num).toInt(),
      lineTax: (json['lineTax'] as num?)?.toInt() ?? 0,
      lineTotal: (json['lineTotal']! as num).toInt(),
      trackStock: (json['trackStock'] as bool?) ?? true,
      etaUnitCode: json['etaUnitCode'] as String?,
      etaItemType: json['etaItemType'] as String?,
      etaItemCode: json['etaItemCode'] as String?,
      etaTaxType: json['etaTaxType'] as String?,
      etaTaxSubtype: json['etaTaxSubtype'] as String?,
    );
  }

  final int lineNo;
  final String productId;
  final String productName;
  final String? barcode;
  final String? productUnitId;
  final int? scaleLabelPricePiastres;
  final int? scaleLabelCount;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int baseQuantityMilli;

  /// Selling price in integer piastres per sale unit.
  final int unitPrice;

  /// Base-unit weighted-average cost snapshot in integer piastres (used by
  /// `stockMovements.unitCost` per `core-schema §5.1`).
  final int unitCost;

  /// Sale-unit cost snapshot (`roundMulDiv(unitCost, unitFactorMilli, 1000)`)
  /// in integer piastres (`tashil-erp.dbml`).
  final int costPrice;

  /// `true` if `unitPrice` differed from the resolved catalog selling price.
  final bool priceOverridden;

  /// Effective discount on this line (scheduled offer + manual line + allocated
  /// invoice discount) in integer piastres.
  final int lineDiscount;

  /// Optional ULID of the scheduled offer automatically applied to this line
  /// (`TAS2-38`).
  final String? offerId;

  /// Immutable revision integer of [offerId] in effect on the device when this
  /// sale was committed (`offers/{id}/revisions/{rev}`, `TAS2-38`).
  final int? offerRevision;

  /// Immutable display name snapshot of the applied offer for receipts
  /// (`AGENTS.md` Rule #11, `TAS2-38`).
  final String? offerName;

  /// Portion of [lineDiscount] granted automatically by [offerId] in integer
  /// piastres (`0 <= offerDiscount <= lineDiscount`).
  final int offerDiscount;

  final int vatRateBp;
  final int lineGross;
  final int lineNet;
  final int lineTax;
  final int lineTotal;
  final bool trackStock;
  final String? etaUnitCode;
  final String? etaItemType;
  final String? etaItemCode;
  final String? etaTaxType;
  final String? etaTaxSubtype;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    'barcode': barcode,
    'productUnitId': productUnitId,
    if (scaleLabelPricePiastres != null)
      'scaleLabelPricePiastres': scaleLabelPricePiastres,
    if (scaleLabelCount != null) 'scaleLabelCount': scaleLabelCount,
    'unitName': unitName,
    'unitFactorMilli': unitFactorMilli,
    'quantityMilli': quantityMilli,
    'baseQuantityMilli': baseQuantityMilli,
    'unitPrice': unitPrice,
    'unitCost': unitCost,
    'costPrice': costPrice,
    'priceOverridden': priceOverridden,
    'lineDiscount': lineDiscount,
    if (offerId != null) 'offerId': offerId,
    if (offerRevision != null) 'offerRevision': offerRevision,
    if (offerName != null) 'offerName': offerName,
    if (offerDiscount > 0) 'offerDiscount': offerDiscount,
    'vatRateBp': vatRateBp,
    'lineGross': lineGross,
    'lineNet': lineNet,
    'lineTax': lineTax,
    'lineTotal': lineTotal,
    'trackStock': trackStock,
    'etaUnitCode': etaUnitCode,
    'etaItemType': etaItemType,
    'etaItemCode': etaItemCode,
    'etaTaxType': etaTaxType,
    'etaTaxSubtype': etaTaxSubtype,
  };
}

/// Immutable payment tender snapshot persisted in `sales.paymentsJson`.
@immutable
class SalePaymentSnapshot {
  const new({
    required this.lineNo,
    required this.method,
    required this.amount,
    this.reference,
  });

  factory fromJson(Map<String, Object?> json) {
    return SalePaymentSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      method: SalePaymentMethod.parse((json['method'] as String?) ?? 'cash'),
      amount: (json['amount']! as num).toInt(),
      reference: json['reference'] as String?,
    );
  }

  final int lineNo;
  final SalePaymentMethod method;
  final int amount;
  final String? reference;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'method': method.code,
    'amount': amount,
    'reference': reference,
  };
}

/// Immutable committed POS sale invoice (`sales/{id}`, `TAS2-21`).
@immutable
class CommittedSale {
  const new({
    required this.id,
    required this.invoiceNo,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.customerName,
    required this.pricesIncludeVat,
    required this.subTotal,
    required this.discount,
    required this.invoiceDiscount,
    required this.tax,
    required this.total,
    required this.paidTotal,
    required this.changeDue,
    required this.items,
    required this.payments,
    required this.syncStatus,
    this.shiftId,
    this.customerId,
    this.buyerSnapshot,
    this.approvedBy,
    this.notes,
    this.voidId,
    this.voidReason,
    this.voidedAtMs,
    this.negativeStockProductIds = const <String>[],
  });

  final String id;
  final String invoiceNo;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String? shiftId;
  final String? customerId;
  final String customerName;
  final SaleBuyerSnapshot? buyerSnapshot;
  final bool pricesIncludeVat;
  final int subTotal;
  final int discount;
  final int invoiceDiscount;
  final int tax;
  final int total;
  final int paidTotal;
  final int changeDue;
  final String? approvedBy;
  final String? notes;
  final List<SaleLineSnapshot> items;
  final List<SalePaymentSnapshot> payments;
  final String syncStatus;

  /// Derived from `sale_returns` (`kind == 'void'`, non-failed/non-poison)
  /// without ever mutating `sales`.
  final String? voidId;
  final String? voidReason;
  final int? voidedAtMs;

  /// Tracked product IDs whose available stock went negative on commit because
  /// `allowNegativeStock` was enabled (UI displays a warning; server flags
  /// `oversold`).
  final List<String> negativeStockProductIds;

  bool get isVoided => voidId != null;
}

/// Line-level quantity input for a partial or full POS sale return
/// (`SalesService.createPartialReturn`, `TAS2-34`).
@immutable
class SaleReturnLineInput {
  const new({required this.saleLineNo, required this.quantityMilli});

  /// 1-based `lineNo` on the original `CommittedSale.items`.
  final int saleLineNo;

  /// Returned quantity in thousandths of the original line's sale unit
  /// (`*Milli`, `> 0`).
  final int quantityMilli;
}

/// Immutable line snapshot persisted on `sale_returns.itemsJson`.
@immutable
class SaleReturnLineSnapshot {
  const new({
    required this.lineNo,
    required this.saleLineNo,
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.baseQuantityMilli,
    required this.unitPrice,
    required this.unitCost,
    required this.costPrice,
    required this.vatRateBp,
    required this.lineNet,
    required this.lineTax,
    required this.lineTotal,
    required this.trackStock,
    required this.restock,
    this.productUnitId,
  });

  factory fromJson(Map<String, Object?> json) {
    return SaleReturnLineSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      saleLineNo: (json['saleLineNo']! as num).toInt(),
      productId: json['productId']! as String,
      productName: json['productName']! as String,
      productUnitId: json['productUnitId'] as String?,
      unitName: json['unitName']! as String,
      unitFactorMilli: (json['unitFactorMilli']! as num).toInt(),
      quantityMilli: (json['quantityMilli']! as num).toInt(),
      baseQuantityMilli: (json['baseQuantityMilli']! as num).toInt(),
      unitPrice: (json['unitPrice']! as num).toInt(),
      unitCost: (json['unitCost']! as num).toInt(),
      costPrice: (json['costPrice']! as num).toInt(),
      vatRateBp: (json['vatRateBp'] as num?)?.toInt() ?? 0,
      lineNet: (json['lineNet']! as num).toInt(),
      lineTax: (json['lineTax'] as num?)?.toInt() ?? 0,
      lineTotal: (json['lineTotal']! as num).toInt(),
      trackStock: (json['trackStock'] as bool?) ?? true,
      restock: (json['restock'] as bool?) ?? true,
    );
  }

  final int lineNo;
  final int saleLineNo;
  final String productId;
  final String productName;
  final String? productUnitId;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int baseQuantityMilli;
  final int unitPrice;
  final int unitCost;
  final int costPrice;
  final int vatRateBp;
  final int lineNet;
  final int lineTax;
  final int lineTotal;
  final bool trackStock;
  final bool restock;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'saleLineNo': saleLineNo,
    'productId': productId,
    'productName': productName,
    'productUnitId': productUnitId,
    'unitName': unitName,
    'unitFactorMilli': unitFactorMilli,
    'quantityMilli': quantityMilli,
    'baseQuantityMilli': baseQuantityMilli,
    'unitPrice': unitPrice,
    'unitCost': unitCost,
    'costPrice': costPrice,
    'vatRateBp': vatRateBp,
    'lineNet': lineNet,
    'lineTax': lineTax,
    'lineTotal': lineTotal,
    'trackStock': trackStock,
    'restock': restock,
  };
}

/// Immutable refund tender snapshot persisted in `sale_returns.refundsJson`
/// and `saleReturns.refunds[]` (`TAS2-21`, `TAS2-34`).
@immutable
class SaleRefundSnapshot {
  const new({
    required this.lineNo,
    required this.method,
    required this.amount,
    this.reference,
  });

  factory fromJson(Map<String, Object?> json) {
    return SaleRefundSnapshot(
      lineNo: (json['lineNo']! as num).toInt(),
      method: SalePaymentMethod.parse((json['method'] as String?) ?? 'cash'),
      amount: (json['amount']! as num).toInt(),
      reference: json['reference'] as String?,
    );
  }

  final int lineNo;
  final SalePaymentMethod method;
  final int amount;
  final String? reference;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'method': method.code,
    'amount': amount,
    'reference': reference,
  };
}

/// Builds the exact refund split for a full void of [sale] by mirroring
/// `sale.payments` and subtracting `sale.changeDue` from cash tenders so the
/// refund total equals `sale.total` (`TAS2-21`).
List<SaleRefundSnapshot> buildVoidRefundsFromSale(CommittedSale sale) {
  var remainingChange = sale.changeDue;
  final refunds = <SaleRefundSnapshot>[];
  var lineNo = 0;

  for (final payment in sale.payments) {
    var netAmount = payment.amount;
    if (payment.method == SalePaymentMethod.cash && remainingChange > 0) {
      final deduction = netAmount < remainingChange
          ? netAmount
          : remainingChange;
      netAmount -= deduction;
      remainingChange -= deduction;
    }
    if (netAmount <= 0) continue;
    lineNo++;
    refunds.add(
      SaleRefundSnapshot(
        lineNo: lineNo,
        method: payment.method,
        amount: netAmount,
        reference: payment.reference,
      ),
    );
  }
  return List<SaleRefundSnapshot>.unmodifiable(refunds);
}

/// Allocates [refundTotal] piastres across the original sale's net payment
/// tenders (after subtracting `sale.changeDue` from cash tenders and
/// [priorRefundedByMethod] from earlier active partial returns on the same
/// sale), mirroring the `TAS2-21` void refund rule (`TAS2-34`).
///
/// Cash-paid amounts refund from the drawer (`cash`), while card/wallet
/// amounts refund against their original method so drawer expected cash stays
/// accurate for shifts and Z-reports (`TAS2-35`, `TAS2-45`).
List<SaleRefundSnapshot> buildPartialRefundsFromSale({
  required CommittedSale sale,
  required int refundTotal,
  Map<SalePaymentMethod, int> priorRefundedByMethod =
      const <SalePaymentMethod, int>{},
}) {
  final netTenders = buildVoidRefundsFromSale(sale);
  if (refundTotal <= 0) {
    final fallbackMethod = netTenders.isNotEmpty
        ? netTenders.first.method
        : SalePaymentMethod.cash;
    return List<SaleRefundSnapshot>.unmodifiable(<SaleRefundSnapshot>[
      SaleRefundSnapshot(lineNo: 1, method: fallbackMethod, amount: 0),
    ]);
  }

  final remainingPrior = <SalePaymentMethod, int>{...priorRefundedByMethod};
  final refunds = <SaleRefundSnapshot>[];
  var remainingToRefund = refundTotal;
  var lineNo = 0;

  for (final tender in netTenders) {
    if (remainingToRefund <= 0) break;
    var available = tender.amount;
    final priorUsed = remainingPrior[tender.method] ?? 0;
    if (priorUsed > 0) {
      final consumed = available < priorUsed ? available : priorUsed;
      available -= consumed;
      remainingPrior[tender.method] = priorUsed - consumed;
    }
    if (available <= 0) continue;

    final allocate = available < remainingToRefund
        ? available
        : remainingToRefund;
    lineNo++;
    refunds.add(
      SaleRefundSnapshot(
        lineNo: lineNo,
        method: tender.method,
        amount: allocate,
        reference: tender.reference,
      ),
    );
    remainingToRefund -= allocate;
  }

  // Fallback safeguard for malformed legacy fixtures without payments.
  if (remainingToRefund > 0) {
    final fallbackMethod = netTenders.isNotEmpty
        ? netTenders.first.method
        : SalePaymentMethod.cash;
    lineNo++;
    refunds.add(
      SaleRefundSnapshot(
        lineNo: lineNo,
        method: fallbackMethod,
        amount: remainingToRefund,
      ),
    );
  }

  return List<SaleRefundSnapshot>.unmodifiable(refunds);
}

/// Immutable committed POS void or partial return (`saleReturns/{id}`,
/// `TAS2-21`, `TAS2-34`).
@immutable
class CommittedSaleReturn {
  const new({
    required this.id,
    required this.returnNo,
    required this.saleId,
    required this.invoiceNo,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.kind,
    required this.restock,
    required this.customerName,
    required this.pricesIncludeVat,
    required this.reason,
    required this.refundMethod,
    required this.refunds,
    required this.subTotal,
    required this.tax,
    required this.total,
    required this.items,
    required this.syncStatus,
    this.shiftId,
    this.customerId,
    this.approvedBy,
    this.syncErrorReason,
  });

  final String id;
  final String returnNo;
  final String saleId;
  final String invoiceNo;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String? shiftId;
  final SaleReturnKind kind;
  final bool restock;
  final String? customerId;
  final String customerName;
  final bool pricesIncludeVat;
  final String reason;
  final SalePaymentMethod refundMethod;
  final List<SaleRefundSnapshot> refunds;
  final String? approvedBy;
  final int subTotal;
  final int tax;
  final int total;
  final List<SaleReturnLineSnapshot> items;
  final String syncStatus;
  final String? syncErrorReason;

  bool get hasSyncError => syncStatus == 'failed' || syncStatus == 'poison';
}

/// Cumulative already-returned quantities and amounts for one original sale
/// line across active `sale_returns` (`TAS2-21`, `TAS2-34`).
@immutable
class SaleLineReturnProgress {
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
/// [originalLine] (`core-schema §1.4`). Final partial return uses exact
/// remaining net & tax so cumulative partial returns never over-refund.
SaleReturnLineSnapshot computeProRataSaleReturnLine({
  required int lineNo,
  required SaleLineSnapshot originalLine,
  required int quantityMilli,
  required bool pricesIncludeVat,
  required bool restock,
  SaleLineReturnProgress prior = const SaleLineReturnProgress(),
}) {
  final baseQtyMilli = roundMulDiv(
    quantityMilli,
    originalLine.unitFactorMilli,
    1000,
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

  return SaleReturnLineSnapshot(
    lineNo: lineNo,
    saleLineNo: originalLine.lineNo,
    productId: originalLine.productId,
    productName: originalLine.productName,
    productUnitId: originalLine.productUnitId,
    unitName: originalLine.unitName,
    unitFactorMilli: originalLine.unitFactorMilli,
    quantityMilli: quantityMilli,
    baseQuantityMilli: baseQtyMilli,
    unitPrice: originalLine.unitPrice,
    unitCost: originalLine.unitCost,
    costPrice: originalLine.costPrice,
    vatRateBp: originalLine.vatRateBp,
    lineNet: lineNet,
    lineTax: lineTax,
    lineTotal: lineTotal,
    trackStock: originalLine.trackStock,
    restock: restock,
  );
}
