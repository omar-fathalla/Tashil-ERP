import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/pricing/price_resolver.dart';

/// How a [ProductSearchHit] matched the user's query (`TAS2-12`).
enum ProductMatchKind { exactBarcode, ftsName, categoryBrowse }

/// Packaging/sale unit option for a product with its branch-resolved price
/// (`core-schema §3.4 & §3.6`).
@immutable
class ProductUnitOption {
  const new({
    required this.id,
    required this.name,
    required this.factorMilli,
    required this.resolvedPrice,
    required this.priceSource,
    this.explicitSellingPrice,
    this.isDefaultSale = false,
    this.isDefaultPurchase = false,
  });

  final String id;
  final String name;
  final int factorMilli;
  final int? explicitSellingPrice;
  final int resolvedPrice;
  final PriceResolutionSource priceSource;
  final bool isDefaultSale;
  final bool isDefaultPurchase;
}

/// Barcode linked to a product or one of its packaging units
/// (`core-schema §3.5`).
@immutable
class ProductBarcodeItem {
  const new({required this.barcode, this.productUnitId, this.productUnitName});

  final String barcode;
  final String? productUnitId;
  final String? productUnitName;
}

/// Fast-lookup search hit returned by `ProductSearchRepository` (`TAS2-12`).
@immutable
class ProductSearchHit {
  const new({
    required this.productId,
    required this.name,
    required this.baseUnitId,
    required this.baseUnitName,
    required this.baseUnitDecimals,
    required this.resolvedPrice,
    required this.priceSource,
    required this.baseSellingPrice,
    required this.minStockMilli,
    required this.trackStock,
    required this.isWeighed,
    required this.matchKind,
    this.availableStockMilli,
    this.nameEn,
    this.sku,
    this.categoryId,
    this.categoryName,
    this.matchedBarcode,
    this.matchedUnitId,
    this.matchedUnitName,
    this.matchedFactorMilli = 1000,
    this.isPendingSync = false,
  });

  final String productId;
  final String name;
  final String? nameEn;
  final String? sku;
  final String? categoryId;
  final String? categoryName;
  final String baseUnitId;
  final String baseUnitName;
  final int baseUnitDecimals;
  final String? matchedBarcode;
  final String? matchedUnitId;
  final String? matchedUnitName;
  final int matchedFactorMilli;

  /// Effective selling price in integer piastres (`core-schema §3.6`).
  final int resolvedPrice;
  final PriceResolutionSource priceSource;

  /// Company default base selling price in integer piastres.
  final int baseSellingPrice;
  final int minStockMilli;

  /// Branch-scoped available stock in `*Milli` (`core-schema §5.4`), or `null`
  /// when no branch context is active (never sums company-wide stock).
  final int? availableStockMilli;
  final bool trackStock;
  final bool isWeighed;
  final ProductMatchKind matchKind;

  /// `true` when this product was created offline (`revision == 0`) and has
  /// not yet been confirmed by the server (`TAS2-116`, Decision #23).
  final bool isPendingSync;

  /// Label for the unit priced in [resolvedPrice] (packaging unit if matched
  /// via packaging-unit barcode, otherwise base unit).
  String get displayUnitName => matchedUnitName ?? baseUnitName;

  /// Display-only low-stock indicator (`Step 07 Task 5`, `core-schema §5.4`).
  bool get isLowStock =>
      trackStock &&
      minStockMilli > 0 &&
      availableStockMilli != null &&
      availableStockMilli! <= minStockMilli;

  /// Display-only out-of-stock / negative balance indicator (`TAS2-17`).
  bool get isOutOfStock =>
      trackStock && availableStockMilli != null && availableStockMilli! <= 0;

  bool get allowsFractionalQuantity => baseUnitDecimals > 0 || isWeighed;
}

/// Full read-only product card detail including packaging units and barcodes.
@immutable
class ProductDetailsView {
  const new({
    required this.summary,
    required this.units,
    required this.barcodes,
    required this.allowNegativeStock,
    this.branchBasePrice,
    this.vatRateBp,
  });

  final ProductSearchHit summary;
  final List<ProductUnitOption> units;
  final List<ProductBarcodeItem> barcodes;
  final bool allowNegativeStock;
  final int? branchBasePrice;
  final int? vatRateBp;
}

/// Normalizes a raw barcode string by trimming whitespace and converting
/// Arabic-Indic (`٠-٩`) / Extended Arabic-Indic (`۰-۹`) digits to ASCII `0-9`.
String normalizeBarcodeInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final buffer = StringBuffer();
  for (var i = 0; i < trimmed.length; i++) {
    final code = trimmed.codeUnitAt(i);
    if (code >= 0x0660 && code <= 0x0669) {
      buffer.writeCharCode(0x30 + (code - 0x0660));
    } else if (code >= 0x06F0 && code <= 0x06F9) {
      buffer.writeCharCode(0x30 + (code - 0x06F0));
    } else {
      buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}

/// Formats integer thousandths-of-unit (`*Milli`) without floating point.
String formatQuantityMilli(int milli) {
  final negative = milli < 0;
  final abs = milli.abs();
  final whole = abs ~/ 1000;
  final frac = abs % 1000;
  final prefix = negative ? '-' : '';
  if (frac == 0) return '$prefix$whole';
  final fracStr = frac
      .toString()
      .padLeft(3, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$prefix$whole.$fracStr';
}
