import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Maximum allowed product name length (`upsertMasterLogic.ts`).
const int maxProductNameLength = 200;

/// Maximum allowed packaging units per product (`upsertMasterLogic.ts`).
const int maxProductUnitsCount = 20;

/// Maximum allowed packaging unit factor (`1,000,000` base units = `1e9`).
const int maxProductFactorMilli = 1000000000;

/// Categorized client-side integrity / validation errors for product editing.
enum ProductIntegrityErrorKind {
  duplicateBarcode,
  invalidInput,
  priceChangeDenied,
}

/// Typed domain exception thrown before invoking `upsertMaster` or saving
/// offline when local validation or barcode-uniqueness checks fail (`TAS2-8`,
/// `TAS2-116`).
@immutable
class ProductIntegrityException implements Exception {
  const new({
    required this.kind,
    required this.messageAr,
    this.conflictingBarcode,
    this.barcodeConflict,
  });

  final ProductIntegrityErrorKind kind;
  final String messageAr;
  final String? conflictingBarcode;

  /// Populated when [kind] is [ProductIntegrityErrorKind.duplicateBarcode] and
  /// the barcode belongs to another product in local Drift (`TAS2-116`).
  final BarcodeConflictInfo? barcodeConflict;

  @override
  String toString() => 'ProductIntegrityException($kind): $messageAr';
}

/// Thrown by `ProductRepository.saveProduct` when `products/{id}` already
/// succeeded on the server, but a subsequent `productBarcodes` or
/// `productBranchPrices` write failed (for example, server-side
/// `already-exists` on a barcode not yet pulled to this device).
///
/// Carrying [productId], [revision], and [unitIds] lets the form transition
/// cleanly to edit mode at the confirmed server revision so retrying after
/// fixing the failing barcode/price never creates a duplicate product or hits
/// a revision conflict (`TAS2-8`).
@immutable
class ProductPartialSaveException implements Exception {
  const new({
    required this.productId,
    required this.revision,
    required this.unitIds,
    required this.cause,
  });

  final String productId;
  final int revision;
  final List<String> unitIds;
  final UpsertMasterException cause;

  @override
  String toString() =>
      'ProductPartialSaveException(productId: $productId, '
      'revision: $revision, cause: $cause)';
}

/// Editable packaging unit entry (`products.units[]`, `core-schema §3.4`).
@immutable
class ProductUnitDraft {
  const new({
    required this.name,
    required this.factorMilli,
    this.id,
    this.sellingPrice,
    this.branchSellingPrice,
    this.isDefaultSale = false,
    this.isDefaultPurchase = false,
  });

  /// ULID of an existing packaging unit, or `null` when newly added.
  final String? id;
  final String name;

  /// Packaging factor in thousandths of base unit (e.g. carton of 12 = 12000).
  final int factorMilli;

  /// Optional explicit company unit price in integer piastres (`null` = scale).
  final int? sellingPrice;

  /// Optional branch override price in integer piastres for active branch.
  final int? branchSellingPrice;
  final bool isDefaultSale;
  final bool isDefaultPurchase;
}

/// Editable barcode entry (`productBarcodes/{barcode}`, `core-schema §3.5`).
@immutable
class ProductBarcodeDraft {
  const new({
    required this.barcode,
    this.unitIndex,
    this.productUnitId,
    this.existingRevision,
  });

  final String barcode;

  /// Index into [ProductFormDraft.units], or `null` for the base unit.
  final int? unitIndex;

  /// Existing `productUnitId` when loaded from Drift; resolved via [unitIndex]
  /// when saving.
  final String? productUnitId;

  /// Server revision if this barcode already existed on the product.
  final int? existingRevision;
}

/// Full input payload for creating or updating a product online (`TAS2-8`).
@immutable
class ProductFormDraft {
  const new({
    required this.name,
    required this.baseUnitId,
    required this.sellingPrice,
    this.id,
    this.expectedRevision,
    this.nameEn,
    this.categoryId,
    this.sku,
    this.vatRateBp,
    this.minStockMilli = 0,
    this.trackStock = true,
    this.allowNegativeStock = true,
    this.isWeighed = false,
    this.isActive = true,
    this.branchBasePrice,
    this.units = const <ProductUnitDraft>[],
    this.barcodes = const <ProductBarcodeDraft>[],
  });

  final String? id;
  final int? expectedRevision;
  final String name;
  final String? nameEn;
  final String? categoryId;
  final String baseUnitId;
  final String? sku;

  /// Company default selling price in integer piastres (NO `double`).
  final int sellingPrice;
  final int? vatRateBp;
  final int minStockMilli;
  final bool trackStock;
  final bool allowNegativeStock;
  final bool isWeighed;
  final bool isActive;

  /// Optional active-branch base selling price override in integer piastres.
  final int? branchBasePrice;
  final List<ProductUnitDraft> units;
  final List<ProductBarcodeDraft> barcodes;
}

/// Existing product record hydrated from Drift for editing (`TAS2-8`).
@immutable
class ProductEditRecord {
  const new({
    required this.id,
    required this.revision,
    required this.name,
    required this.baseUnitId,
    required this.sellingPrice,
    required this.costPrice,
    required this.minStockMilli,
    required this.trackStock,
    required this.allowNegativeStock,
    required this.isWeighed,
    required this.isActive,
    required this.units,
    required this.barcodes,
    this.nameEn,
    this.categoryId,
    this.sku,
    this.vatRateBp,
    this.branchBasePrice,
    this.branchBasePriceRevision,
    this.branchUnitPriceRevisions = const <String, int>{},
  });

  final String id;
  final int revision;
  final String name;
  final String? nameEn;
  final String? categoryId;
  final String baseUnitId;
  final String? sku;
  final int sellingPrice;

  /// Server-computed weighted-average cost in integer piastres (read-only).
  final int costPrice;
  final int? vatRateBp;
  final int minStockMilli;
  final bool trackStock;
  final bool allowNegativeStock;
  final bool isWeighed;
  final bool isActive;
  final int? branchBasePrice;
  final int? branchBasePriceRevision;
  final Map<String, int> branchUnitPriceRevisions;
  final List<ProductUnitDraft> units;
  final List<ProductBarcodeDraft> barcodes;
}

/// Result returned after `ProductRepository.saveProduct` or
/// `ProductRepository.createProductOffline` succeeds (`TAS2-8`, `TAS2-116`).
@immutable
class SavedProductResult {
  const new({
    required this.productId,
    required this.revision,
    required this.unitIds,
    required this.barcodes,
    this.queuedOffline = false,
  });

  final String productId;
  final int revision;
  final List<String> unitIds;
  final List<String> barcodes;

  /// `true` when the product was saved locally as pending (`revision == 0`)
  /// and queued in `sync_outbox` for sync on reconnect (`TAS2-116`).
  final bool queuedOffline;
}

/// Unresolved offline product barcode conflict tracked in `sync_outbox`
/// (`TAS2-116`).
@immutable
class PendingProductConflict {
  const new({
    required this.outboxSeq,
    required this.pendingProductId,
    required this.pendingProductName,
    required this.conflict,
    required this.createdAtMs,
  });

  final int outboxSeq;
  final String pendingProductId;
  final String pendingProductName;
  final BarcodeConflictInfo conflict;
  final int createdAtMs;
}

/// Normalizes Arabic-Indic digits (`٠-٩`, `۰-۹`) and the Arabic decimal
/// separator (`٫`) into ASCII digits + `.`.
///
/// ASCII commas (`,`) are intentionally NOT converted to decimal points so
/// thousands-grouped inputs such as `"1,000"` are rejected cleanly rather than
/// silently parsed as `1.000`.
String _normalizeNumericInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final buffer = StringBuffer();
  for (var i = 0; i < trimmed.length; i++) {
    final code = trimmed.codeUnitAt(i);
    if (code >= 0x0660 && code <= 0x0669) {
      buffer.writeCharCode(0x30 + (code - 0x0660));
    } else if (code >= 0x06F0 && code <= 0x06F9) {
      buffer.writeCharCode(0x30 + (code - 0x06F0));
    } else if (code == 0x066B) {
      // Arabic decimal separator (٫) -> ASCII dot.
      buffer.write('.');
    } else {
      buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}

final RegExp _asciiDigitsOnly = RegExp(r'^[0-9]+$');

/// Parses a non-negative EGP decimal string (e.g. `"35.50"`, `"١٢٫٥"`) into
/// integer piastres (`3550`, `1250`) using strictly integer arithmetic — ZERO
/// `double` conversion.
///
/// Returns `null` if empty, negative, malformed, or has more than 2 decimals.
int? parseEgpToPiastres(String raw) {
  final normalized = _normalizeNumericInput(raw);
  if (normalized.isEmpty) return null;

  final parts = normalized.split('.');
  if (parts.length > 2) return null;

  final wholePart = parts[0].isEmpty ? '0' : parts[0];
  if (!_asciiDigitsOnly.hasMatch(wholePart)) return null;

  final fracPart = parts.length == 2 ? parts[1] : '';
  if (fracPart.length > 2) return null;
  if (fracPart.isNotEmpty && !_asciiDigitsOnly.hasMatch(fracPart)) return null;

  final whole = int.tryParse(wholePart);
  if (whole == null) return null;
  final paddedFrac = fracPart.padRight(2, '0');
  final frac = int.tryParse(paddedFrac);
  if (frac == null) return null;

  // Guard against 64-bit overflow (~92 quadrillion piastres).
  if (whole > 9000000000000) return null;
  return whole * 100 + frac;
}

/// Formats integer piastres into a clean Western-digit EGP string for input
/// fields (e.g. `3500` -> `"35"`, `3550` -> `"35.50"`, `3505` -> `"35.05"`).
String formatPiastresForInput(int piastres) {
  final whole = piastres ~/ 100;
  final frac = piastres.abs() % 100;
  final prefix = piastres < 0 ? '-' : '';
  if (frac == 0) return '$prefix${whole.abs()}';
  return '$prefix${whole.abs()}.${frac.toString().padLeft(2, '0')}';
}

/// Parses a non-negative quantity string (e.g. `"12"`, `"1.5"`, `"٢٫٢٥"`) into
/// integer thousandths (`*Milli`: `12000`, `1500`, `2250`) using strictly
/// integer arithmetic — ZERO `double` conversion.
int? parseQuantityToMilli(String raw, {int maxDecimals = 3}) {
  final normalized = _normalizeNumericInput(raw);
  if (normalized.isEmpty) return null;

  final parts = normalized.split('.');
  if (parts.length > 2) return null;

  final wholePart = parts[0].isEmpty ? '0' : parts[0];
  if (!_asciiDigitsOnly.hasMatch(wholePart)) return null;

  final fracPart = parts.length == 2 ? parts[1] : '';
  if (fracPart.length > maxDecimals || fracPart.length > 3) return null;
  if (fracPart.isNotEmpty && !_asciiDigitsOnly.hasMatch(fracPart)) return null;

  final whole = int.tryParse(wholePart);
  if (whole == null) return null;
  final paddedFrac = fracPart.padRight(3, '0');
  final frac = int.tryParse(paddedFrac);
  if (frac == null) return null;

  if (whole > 900000000000) return null;
  return whole * 1000 + frac;
}

/// Validates a product's Arabic name.
String? validateProductName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return 'اسم الصنف مطلوب.';
  if (trimmed.length > maxProductNameLength) {
    return 'اسم الصنف طويل جداً (الحد الأقصى $maxProductNameLength حرف).';
  }
  return null;
}

/// Validates a normalized barcode string before sending to `upsertMaster`.
String? validateProductBarcode(String raw) {
  final normalized = normalizeBarcodeInput(raw);
  if (normalized.isEmpty) return 'أدخل رقم الباركود.';
  if (normalized.length > 128) return 'رقم الباركود طويل جداً.';
  if (normalized.contains('/') || normalized.startsWith('__')) {
    return 'الباركود يحتوي على رموز غير مسموح بها.';
  }
  return null;
}

/// Validates a packaging unit draft.
String? validateProductUnit(ProductUnitDraft unit) {
  final name = unit.name.trim();
  if (name.isEmpty) return 'اسم وحدة العبوة مطلوب.';
  if (name.length > 80) {
    return 'اسم وحدة العبوة طويل جداً (الحد الأقصى 80 حرف).';
  }
  if (unit.factorMilli <= 0 || unit.factorMilli > maxProductFactorMilli) {
    return 'معامل الوحدة يجب أن يكون أكبر من صفر.';
  }
  if (unit.sellingPrice != null && unit.sellingPrice! < 0) {
    return 'سعر وحدة العبوة لا يمكن أن يكون سالباً.';
  }
  if (unit.branchSellingPrice != null && unit.branchSellingPrice! < 0) {
    return 'سعر الفرع لوحدة العبوة لا يمكن أن يكون سالباً.';
  }
  return null;
}
