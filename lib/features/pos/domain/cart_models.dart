import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';

/// Deterministic line key grouping identical `(productId, productUnitId)` rows
/// in the POS cart so scanning or tapping the same item increments quantity
/// (`TAS2-22`).
///
/// Price-embedded scale barcode lines include [scaleUnitLabelPricePiastres] in
/// their key so two labels of the same weighed product with different printed
/// sticker prices remain distinct exact-price rows, while scanning the exact
/// same sticker price twice increments quantity and label sum.
String buildPosCartLineKey(
  String productId,
  String? productUnitId, {
  int? scaleUnitLabelPricePiastres,
}) {
  if (scaleUnitLabelPricePiastres != null) {
    return '$productId::scale_price::$scaleUnitLabelPricePiastres';
  }
  final unitPart = (productUnitId == null || productUnitId.isEmpty)
      ? 'base'
      : productUnitId;
  return '$productId::$unitPart';
}

/// How the cashier chooses to enter a line or invoice discount on the POS
/// screen (`TAS2-22`). All computations stay strictly in integer piastres and
/// basis points (`0..10000`) — never `double`.
enum PosDiscountMode {
  amount('مبلغ'),
  percent('نسبة %');

  new(this.labelAr);

  final String labelAr;
}

/// Converts a basis-point percentage (`0..10000`, e.g. `1000` = 10%) against
/// [basePiastres] into integer piastres using canonical half-away-from-zero
/// rounding (`core-schema §1.4`).
int discountPiastresFromBp({required int basePiastres, required int rateBp}) {
  if (basePiastres <= 0 || rateBp <= 0) return 0;
  final clampedBp = rateBp > 10000 ? 10000 : rateBp;
  final computed = roundMulDiv(basePiastres, clampedBp, 10000);
  return computed > basePiastres ? basePiastres : computed;
}

/// Computes effective discount rate in basis points (`0..10000`) for
/// [discountPiastres] over [grossPiastres], matching `SalesService` and Cloud
/// Functions (`TAS2-21`).
int discountBpFromPiastres({
  required int grossPiastres,
  required int discountPiastres,
}) {
  if (grossPiastres <= 0 || discountPiastres <= 0) return 0;
  if (discountPiastres >= grossPiastres) return 10000;
  return roundMulDiv(discountPiastres, 10000, grossPiastres);
}

/// Parses a non-negative percentage string (`0`..`100`, up to 2 decimal
/// places, Western or Arabic-Indic digits) into integer basis points
/// (`0..10000`) without `double`.
///
/// Examples: `'10'` -> `1000`, `'7.5'` -> `750`, `'١٢٫٢٥'` -> `1225`,
/// `''` -> `0`, `'105'` -> `null`.
int? parsePercentToBp(String raw) {
  final normalized = normalizeDigitsToAscii(raw)
      .replaceAll('\u066B', '.')
      .replaceAll('\u066C', '')
      .replaceAll(',', '')
      .trim();
  if (normalized.isEmpty) return 0;
  final match = RegExp(r'^(\d{0,3})(?:\.(\d{0,2}))?$').firstMatch(normalized);
  if (match == null) return null;
  final wholeStr = match.group(1)!;
  final fracStr = match.group(2) ?? '';
  if (wholeStr.isEmpty && fracStr.isEmpty) return null;
  final whole = wholeStr.isEmpty ? 0 : int.tryParse(wholeStr);
  if (whole == null) return null;
  final frac = fracStr.isEmpty ? 0 : int.parse(fracStr.padRight(2, '0'));
  final bp = whole * 100 + frac;
  if (bp < 0 || bp > 10000) return null;
  return bp;
}

/// Customer selected on the active POS cart (defaults to Cash Customer
/// `عميل نقدي` per `core-schema §4.1` and `docs/plan/steps/11-pos-shifts.md`).
@immutable
class PosCartCustomer {
  const new({
    required this.id,
    required this.name,
    this.phone = '',
    this.buyerType = EtaBuyerType.person,
    this.balancePiastres = 0,
    this.creditLimit = 0,
  });

  factory fromCustomerView(CustomerView view) => PosCartCustomer(
    id: view.id,
    name: view.name,
    phone: view.phone,
    buyerType: view.buyerType,
    balancePiastres: view.balancePiastres,
    creditLimit: view.creditLimit,
  );

  factory fromJson(Map<String, Object?> json) => PosCartCustomer(
    id: (json['id'] as String?) ?? kCashCustomerId,
    name: (json['name'] as String?) ?? kCashCustomerName,
    phone: (json['phone'] as String?) ?? '',
    buyerType: EtaBuyerType.fromCode(json['buyerType'] as String?),
    balancePiastres: (json['balancePiastres'] as num?)?.toInt() ?? 0,
    creditLimit: (json['creditLimit'] as num?)?.toInt() ?? 0,
  );

  static const PosCartCustomer cashCustomer = PosCartCustomer(
    id: kCashCustomerId,
    name: kCashCustomerName,
  );

  final String id;
  final String name;
  final String phone;
  final EtaBuyerType buyerType;
  final int balancePiastres;
  final int creditLimit;

  bool get isCashCustomer => id == kCashCustomerId;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'phone': phone,
    'buyerType': buyerType.code,
    'balancePiastres': balancePiastres,
    'creditLimit': creditLimit,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PosCartCustomer &&
          id == other.id &&
          name == other.name &&
          phone == other.phone &&
          buyerType == other.buyerType &&
          balancePiastres == other.balancePiastres &&
          creditLimit == other.creditLimit;

  @override
  int get hashCode =>
      Object.hash(id, name, phone, buyerType, balancePiastres, creditLimit);
}

/// Mutable-in-cart (pre-commit) line item held in `PosCartState` (`TAS2-22`).
///
/// Money is strictly integer piastres (`unitPrice`, `catalogUnitPrice`,
/// `lineDiscount`), quantity is integer thousandths (`quantityMilli`), and VAT
/// rate is basis points (`vatRateBp`).
@immutable
class PosCartLine {
  const new({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.catalogUnitPrice,
    required this.unitPrice,
    required this.vatRateBp,
    this.categoryId,
    this.productUnitId,
    this.barcode,
    this.lineDiscount = 0,
    this.offerId,
    this.offerName,
    this.offerDiscount = 0,
    this.scaleLabelPricePiastres,
    this.scaleLabelCount,
    this.allowsFractional = false,
    this.isWeighed = false,
    this.trackStock = true,
    this.allowNegativeStock = true,
    this.availableStockMilli,
    this.minStockMilli = 0,
  });

  factory fromJson(Map<String, Object?> json) => PosCartLine(
    productId: json['productId']! as String,
    productName: json['productName']! as String,
    categoryId: json['categoryId'] as String?,
    productUnitId: json['productUnitId'] as String?,
    barcode: json['barcode'] as String?,
    unitName: (json['unitName'] as String?) ?? '',
    unitFactorMilli: (json['unitFactorMilli'] as num?)?.toInt() ?? 1000,
    quantityMilli: (json['quantityMilli'] as num?)?.toInt() ?? 1000,
    catalogUnitPrice: (json['catalogUnitPrice'] as num?)?.toInt() ?? 0,
    unitPrice: (json['unitPrice'] as num?)?.toInt() ?? 0,
    lineDiscount: (json['lineDiscount'] as num?)?.toInt() ?? 0,
    offerId: json['offerId'] as String?,
    offerName: json['offerName'] as String?,
    offerDiscount: (json['offerDiscount'] as num?)?.toInt() ?? 0,
    scaleLabelPricePiastres: (json['scaleLabelPricePiastres'] as num?)?.toInt(),
    scaleLabelCount: (json['scaleLabelCount'] as num?)?.toInt(),
    vatRateBp: (json['vatRateBp'] as num?)?.toInt() ?? 0,
    allowsFractional: (json['allowsFractional'] as bool?) ?? false,
    isWeighed: (json['isWeighed'] as bool?) ?? false,
    trackStock: (json['trackStock'] as bool?) ?? true,
    allowNegativeStock: (json['allowNegativeStock'] as bool?) ?? true,
    availableStockMilli: (json['availableStockMilli'] as num?)?.toInt(),
    minStockMilli: (json['minStockMilli'] as num?)?.toInt() ?? 0,
  );

  final String productId;
  final String productName;
  final String? categoryId;
  final String? productUnitId;
  final String? barcode;
  final String unitName;
  final int unitFactorMilli;

  /// Quantity in thousandths of the selected sale unit (`*Milli`, `> 0`).
  final int quantityMilli;

  /// Resolved catalog selling price in integer piastres per sale unit.
  final int catalogUnitPrice;

  /// Active selling price in integer piastres per sale unit.
  final int unitPrice;

  /// Manual line-level discount in integer piastres (`>= 0`,
  /// `<= lineGross - offerDiscount`).
  final int lineDiscount;

  /// Optional ULID of the automatically applied scheduled offer (`TAS2-38`).
  final String? offerId;

  /// Display name of the automatically applied scheduled offer (`TAS2-38`).
  final String? offerName;

  /// Automatic scheduled offer discount in integer piastres (`>= 0`).
  final int offerDiscount;

  /// Non-null when this line originated from a price-embedded EAN-13 scale
  /// barcode (`ScaleValueType.price`, `core-schema §3.5`), storing the exact
  /// total printed sticker price in integer piastres while [unitPrice] stays
  /// at the per-kg catalog price and [quantityMilli] holds the derived weight.
  final int? scaleLabelPricePiastres;

  /// Number of identical price-embedded scale stickers aggregated on this line
  /// (defaults to `1` when [scaleLabelPricePiastres] is non-null).
  final int? scaleLabelCount;

  /// Effective VAT rate in basis points for live cart preview (server &
  /// `SalesService` recompute authoritatively from the catalog on commit).
  final int vatRateBp;

  final bool allowsFractional;
  final bool isWeighed;
  final bool trackStock;
  final bool allowNegativeStock;
  final int? availableStockMilli;
  final int minStockMilli;

  bool get isScalePriceLabel => scaleLabelPricePiastres != null;

  int? get scaleUnitLabelPricePiastres {
    final total = scaleLabelPricePiastres;
    if (total == null) return null;
    final count = (scaleLabelCount == null || scaleLabelCount! <= 0)
        ? 1
        : scaleLabelCount!;
    return total ~/ count;
  }

  String get lineKey => buildPosCartLineKey(
    productId,
    productUnitId,
    scaleUnitLabelPricePiastres: scaleUnitLabelPricePiastres,
  );

  bool get priceOverridden => unitPrice != catalogUnitPrice;

  int get lineGross =>
      scaleLabelPricePiastres ?? roundMulDiv(unitPrice, quantityMilli, 1000);

  bool get hasOffer => offerId != null && offerDiscount > 0;

  /// Combined automatic offer + manual line discount capped at [lineGross].
  int get totalLineDiscount {
    final sum = offerDiscount + lineDiscount;
    if (sum <= 0) return 0;
    return sum > lineGross ? lineGross : sum;
  }

  int get baseQuantityMilli =>
      roundMulDiv(quantityMilli, unitFactorMilli, 1000);

  bool get exceedsAvailableStock =>
      trackStock &&
      availableStockMilli != null &&
      baseQuantityMilli > availableStockMilli!;

  LinePriceInput toLinePriceInput() => LinePriceInput(
    unitPrice: unitPrice,
    quantityMilli: quantityMilli,
    lineDiscount: totalLineDiscount,
    vatRateBp: vatRateBp,
    lineGrossOverride: scaleLabelPricePiastres,
  );

  SaleLineInput toSaleLineInput() => SaleLineInput(
    productId: productId,
    quantityMilli: quantityMilli,
    productUnitId: productUnitId,
    barcode: barcode,
    unitPriceOverride: priceOverridden ? unitPrice : null,
    lineDiscount: lineDiscount,
    scaleLabelPricePiastres: scaleLabelPricePiastres,
    scaleLabelCount: scaleLabelPricePiastres != null
        ? (scaleLabelCount ?? 1)
        : null,
  );

  PosCartLine copyWith({
    String? productName,
    String? categoryId,
    String? productUnitId,
    bool clearProductUnitId = false,
    String? barcode,
    String? unitName,
    int? unitFactorMilli,
    int? quantityMilli,
    int? catalogUnitPrice,
    int? unitPrice,
    int? lineDiscount,
    String? offerId,
    String? offerName,
    int? offerDiscount,
    bool clearOffer = false,
    int? scaleLabelPricePiastres,
    int? scaleLabelCount,
    bool clearScaleLabel = false,
    int? vatRateBp,
    bool? allowsFractional,
    bool? isWeighed,
    bool? trackStock,
    bool? allowNegativeStock,
    int? availableStockMilli,
    int? minStockMilli,
  }) {
    return PosCartLine(
      productId: productId,
      productName: productName ?? this.productName,
      categoryId: categoryId ?? this.categoryId,
      productUnitId: clearProductUnitId
          ? null
          : (productUnitId ?? this.productUnitId),
      barcode: barcode ?? this.barcode,
      unitName: unitName ?? this.unitName,
      unitFactorMilli: unitFactorMilli ?? this.unitFactorMilli,
      quantityMilli: quantityMilli ?? this.quantityMilli,
      catalogUnitPrice: catalogUnitPrice ?? this.catalogUnitPrice,
      unitPrice: unitPrice ?? this.unitPrice,
      lineDiscount: lineDiscount ?? this.lineDiscount,
      offerId: clearOffer ? null : (offerId ?? this.offerId),
      offerName: clearOffer ? null : (offerName ?? this.offerName),
      offerDiscount: clearOffer ? 0 : (offerDiscount ?? this.offerDiscount),
      scaleLabelPricePiastres: clearScaleLabel
          ? null
          : (scaleLabelPricePiastres ?? this.scaleLabelPricePiastres),
      scaleLabelCount: clearScaleLabel
          ? null
          : (scaleLabelCount ?? this.scaleLabelCount),
      vatRateBp: vatRateBp ?? this.vatRateBp,
      allowsFractional: allowsFractional ?? this.allowsFractional,
      isWeighed: isWeighed ?? this.isWeighed,
      trackStock: trackStock ?? this.trackStock,
      allowNegativeStock: allowNegativeStock ?? this.allowNegativeStock,
      availableStockMilli: availableStockMilli ?? this.availableStockMilli,
      minStockMilli: minStockMilli ?? this.minStockMilli,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'productId': productId,
    'productName': productName,
    'categoryId': categoryId,
    'productUnitId': productUnitId,
    'barcode': barcode,
    'unitName': unitName,
    'unitFactorMilli': unitFactorMilli,
    'quantityMilli': quantityMilli,
    'catalogUnitPrice': catalogUnitPrice,
    'unitPrice': unitPrice,
    'lineDiscount': lineDiscount,
    if (offerId != null) 'offerId': offerId,
    if (offerName != null) 'offerName': offerName,
    if (offerDiscount > 0) 'offerDiscount': offerDiscount,
    'scaleLabelPricePiastres': scaleLabelPricePiastres,
    'scaleLabelCount': scaleLabelCount,
    'vatRateBp': vatRateBp,
    'allowsFractional': allowsFractional,
    'isWeighed': isWeighed,
    'trackStock': trackStock,
    'allowNegativeStock': allowNegativeStock,
    'availableStockMilli': availableStockMilli,
    'minStockMilli': minStockMilli,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PosCartLine &&
          productId == other.productId &&
          productName == other.productName &&
          categoryId == other.categoryId &&
          productUnitId == other.productUnitId &&
          barcode == other.barcode &&
          unitName == other.unitName &&
          unitFactorMilli == other.unitFactorMilli &&
          quantityMilli == other.quantityMilli &&
          catalogUnitPrice == other.catalogUnitPrice &&
          unitPrice == other.unitPrice &&
          lineDiscount == other.lineDiscount &&
          offerId == other.offerId &&
          offerName == other.offerName &&
          offerDiscount == other.offerDiscount &&
          scaleLabelPricePiastres == other.scaleLabelPricePiastres &&
          scaleLabelCount == other.scaleLabelCount &&
          vatRateBp == other.vatRateBp &&
          allowsFractional == other.allowsFractional &&
          isWeighed == other.isWeighed &&
          trackStock == other.trackStock &&
          allowNegativeStock == other.allowNegativeStock &&
          availableStockMilli == other.availableStockMilli &&
          minStockMilli == other.minStockMilli;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    productId,
    productName,
    categoryId,
    productUnitId,
    barcode,
    unitName,
    unitFactorMilli,
    quantityMilli,
    catalogUnitPrice,
    unitPrice,
    lineDiscount,
    offerId,
    offerName,
    offerDiscount,
    scaleLabelPricePiastres,
    scaleLabelCount,
    vatRateBp,
    allowsFractional,
    isWeighed,
    trackStock,
    allowNegativeStock,
    availableStockMilli,
    minStockMilli,
  ]);
}

/// Complete live state of the cashier's POS cart (`TAS2-22`).
///
/// Totals are ALWAYS computed via canonical [computeInvoice]
/// (`lib/core/money/money_math.dart`, `core-schema §1.4`).
@immutable
class PosCartState {
  const new({
    this.lines = const <PosCartLine>[],
    this.customer = PosCartCustomer.cashCustomer,
    this.invoiceDiscount = 0,
    this.pricesIncludeVat = true,
    this.defaultVatRateBp = 1400,
    this.approvedBy,
    this.approvedByName,
    this.notes,
  });

  final List<PosCartLine> lines;
  final PosCartCustomer customer;

  /// Invoice-level discount in integer piastres (`>= 0`, clamped to
  /// [preNetTotal] during calculation).
  final int invoiceDiscount;

  final bool pricesIncludeVat;
  final int defaultVatRateBp;

  /// Authorizing manager member ULID when Manager PIN Override granted a
  /// discount or price override on this cart (`TAS2-36`).
  final String? approvedBy;
  final String? approvedByName;
  final String? notes;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;
  int get lineCount => lines.length;

  /// Sum of line pre-nets (`SUM(lineGross - totalLineDiscount)`) in piastres.
  int get preNetTotal {
    var sum = 0;
    for (final line in lines) {
      final preNet = line.lineGross - line.totalLineDiscount;
      if (preNet > 0) sum += preNet;
    }
    return sum;
  }

  /// Total automatic scheduled offer savings across all lines (`TAS2-38`).
  int get totalOfferDiscount {
    var sum = 0;
    for (final line in lines) {
      sum += line.offerDiscount;
    }
    return sum;
  }

  /// Total manual line-level discounts entered by staff/manager.
  int get totalManualLineDiscount {
    var sum = 0;
    for (final line in lines) {
      sum += line.lineDiscount;
    }
    return sum;
  }

  /// Combined manual discounts (manual line + invoice discount), excluding
  /// automatic scheduled offers (`TAS2-38` AC #4).
  int get totalManualDiscount =>
      totalManualLineDiscount + clampedInvoiceDiscount;

  bool get hasOfferDiscount => totalOfferDiscount > 0;

  bool get hasManualDiscount => totalManualDiscount > 0;

  /// Safe invoice discount clamped to `0..preNetTotal`.
  int get clampedInvoiceDiscount {
    if (invoiceDiscount <= 0 || preNetTotal <= 0) return 0;
    return invoiceDiscount > preNetTotal ? preNetTotal : invoiceDiscount;
  }

  /// Canonical invoice calculation (`core-schema §1.4`).
  InvoicePriceResult get totals {
    if (lines.isEmpty) {
      return const InvoicePriceResult(
        lines: <LinePriceResult>[],
        allocatedInvoiceDiscounts: <int>[],
        subTotal: 0,
        discount: 0,
        tax: 0,
        total: 0,
      );
    }
    final safeInvDiscount = clampedInvoiceDiscount;
    return computeInvoice(
      lines: [for (final line in lines) line.toLinePriceInput()],
      pricesIncludeVat: pricesIncludeVat,
      invoiceDiscount: safeInvDiscount,
    );
  }

  bool get hasPriceOverride => lines.any((line) => line.priceOverridden);

  bool get hasLineDiscount => lines.any((line) => line.lineDiscount > 0);

  bool get hasDiscount => totals.discount > 0;

  /// Effective total discount percentage in basis points (`0..10000`).
  int get effectiveDiscountBp {
    final t = totals;
    return discountBpFromPiastres(
      grossPiastres: t.subTotal,
      discountPiastres: t.discount,
    );
  }

  /// Effective manual discount percentage in basis points (`0..10000`) over
  /// the post-offer subtotal (`subTotal - totalOfferDiscount`), used to
  /// enforce `role.maxDiscountBp` (`TAS2-38` AC #4).
  int get effectiveManualDiscountBp {
    final t = totals;
    final manualBase = t.subTotal - totalOfferDiscount;
    return discountBpFromPiastres(
      grossPiastres: manualBase,
      discountPiastres: totalManualDiscount,
    );
  }

  /// Total quantity in cart for a specific product (across all its units, in
  /// sale-unit `*Milli` for single-unit display or base-unit `*Milli`).
  int quantityMilliForProduct(String productId) {
    var sum = 0;
    for (final line in lines) {
      if (line.productId == productId) {
        sum += line.quantityMilli;
      }
    }
    return sum;
  }

  /// Converts active cart lines to [SaleLineInput] ready for `SalesService`.
  List<SaleLineInput> toSaleLineInputs() => List<SaleLineInput>.unmodifiable([
    for (final line in lines) line.toSaleLineInput(),
  ]);

  PosCartState copyWith({
    List<PosCartLine>? lines,
    PosCartCustomer? customer,
    int? invoiceDiscount,
    bool? pricesIncludeVat,
    int? defaultVatRateBp,
    String? approvedBy,
    String? approvedByName,
    bool clearApproval = false,
    String? notes,
    bool clearNotes = false,
  }) {
    return PosCartState(
      lines: lines ?? this.lines,
      customer: customer ?? this.customer,
      invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
      pricesIncludeVat: pricesIncludeVat ?? this.pricesIncludeVat,
      defaultVatRateBp: defaultVatRateBp ?? this.defaultVatRateBp,
      approvedBy: clearApproval ? null : (approvedBy ?? this.approvedBy),
      approvedByName: clearApproval
          ? null
          : (approvedByName ?? this.approvedByName),
      notes: clearNotes ? null : (notes ?? this.notes),
    );
  }
}

/// Device-local parked/held cart (`docs/plan/steps/11-pos-shifts.md`,
/// `TAS2-22`). Never synced to Firestore.
@immutable
class PosHeldCart {
  const new({
    required this.id,
    required this.branchId,
    required this.createdAtMs,
    required this.customer,
    required this.lines,
    required this.pricesIncludeVat,
    required this.defaultVatRateBp,
    this.invoiceDiscount = 0,
    this.approvedBy,
    this.approvedByName,
    this.notes,
  });

  factory fromJson(Map<String, Object?> json) {
    final rawLines = json['lines'];
    final parsedLines = rawLines is List
        ? [
            for (final item in rawLines)
              if (item is Map)
                PosCartLine.fromJson(
                  item.map((k, v) => MapEntry(k.toString(), v)),
                ),
          ]
        : const <PosCartLine>[];
    final rawCustomer = json['customer'];
    final customer = rawCustomer is Map
        ? PosCartCustomer.fromJson(
            rawCustomer.map((k, v) => MapEntry(k.toString(), v)),
          )
        : PosCartCustomer.cashCustomer;
    return PosHeldCart(
      id: json['id']! as String,
      branchId: (json['branchId'] as String?) ?? '',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      customer: customer,
      lines: List<PosCartLine>.unmodifiable(parsedLines),
      pricesIncludeVat: (json['pricesIncludeVat'] as bool?) ?? true,
      defaultVatRateBp: (json['defaultVatRateBp'] as num?)?.toInt() ?? 1400,
      invoiceDiscount: (json['invoiceDiscount'] as num?)?.toInt() ?? 0,
      approvedBy: json['approvedBy'] as String?,
      approvedByName: json['approvedByName'] as String?,
      notes: json['notes'] as String?,
    );
  }

  final String id;
  final String branchId;
  final int createdAtMs;
  final PosCartCustomer customer;
  final List<PosCartLine> lines;
  final bool pricesIncludeVat;
  final int defaultVatRateBp;
  final int invoiceDiscount;
  final String? approvedBy;
  final String? approvedByName;
  final String? notes;

  int get lineCount => lines.length;

  int get totalPiastres => PosCartState(
    lines: lines,
    customer: customer,
    invoiceDiscount: invoiceDiscount,
    pricesIncludeVat: pricesIncludeVat,
    defaultVatRateBp: defaultVatRateBp,
  ).totals.total;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'branchId': branchId,
    'createdAtMs': createdAtMs,
    'customer': customer.toJson(),
    'lines': [for (final l in lines) l.toJson()],
    'pricesIncludeVat': pricesIncludeVat,
    'defaultVatRateBp': defaultVatRateBp,
    'invoiceDiscount': invoiceDiscount,
    'approvedBy': approvedBy,
    'approvedByName': approvedByName,
    'notes': notes,
  };
}

/// Outcome returned when adding a product to the POS cart.
@immutable
class PosCartAddResult {
  const new({
    required this.line,
    required this.incrementedExisting,
    this.stockWarning = false,
  });

  final PosCartLine line;
  final bool incrementedExisting;
  final bool stockWarning;
}

/// Outcome returned when resolving a scanned barcode onto the POS cart.
@immutable
class PosBarcodeScanResult {
  const new _({
    required this.found,
    required this.lookupBarcode,
    this.addResult,
    this.errorMessageAr,
  });

  factory added(String lookupBarcode, PosCartAddResult addResult) =>
      PosBarcodeScanResult._(
        found: true,
        lookupBarcode: lookupBarcode,
        addResult: addResult,
      );

  factory notFound(String lookupBarcode) => PosBarcodeScanResult._(
    found: false,
    lookupBarcode: lookupBarcode,
    errorMessageAr: 'الباركود ($lookupBarcode) غير مسجل في الأصناف.',
  );

  final bool found;
  final String lookupBarcode;
  final PosCartAddResult? addResult;
  final String? errorMessageAr;
}
