import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/products/data/product_search_repository.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

/// Stateful Riverpod controller managing the active POS cart (`TAS2-22`).
///
/// Enforces:
/// - Adding the same `(productId, productUnitId)` increments quantity rather
///   than creating a duplicate row.
/// - Scale barcodes (`core-schema §3.5`) resolve exact integer weight or
///   price-derived `*Milli` quantities (zero `double`).
/// - All line and invoice totals use canonical `computeInvoice`
///   (`core-schema §1.4`).
/// - Discount clamping whenever quantities or lines change so `lineDiscount`
///   never exceeds `lineGross` and `invoiceDiscount` never exceeds
///   `preNetTotal`.
class PosCartController extends Notifier<PosCartState> {
  @override
  PosCartState build() {
    // Keep VAT settings in sync with the company profile without resetting
    // the cashier's in-progress cart lines.
    ref.listen(companyProfileProvider, (_, next) {
      final profile = next.value;
      if (profile == null) return;
      syncCompanySettings(
        pricesIncludeVat: profile.pricesIncludeVat,
        defaultVatRateBp: profile.defaultVatRateBp,
      );
    });

    final initialProfile = ref.read(companyProfileProvider).value;
    return PosCartState(
      pricesIncludeVat: initialProfile?.pricesIncludeVat ?? true,
      defaultVatRateBp: initialProfile?.defaultVatRateBp ?? 1400,
    );
  }

  /// Updates the active cart's VAT preview mode when company settings load or
  /// refresh from Firestore.
  void syncCompanySettings({
    required bool pricesIncludeVat,
    required int defaultVatRateBp,
  }) {
    if (state.pricesIncludeVat == pricesIncludeVat &&
        state.defaultVatRateBp == defaultVatRateBp) {
      return;
    }
    state = state.copyWith(
      pricesIncludeVat: pricesIncludeVat,
      defaultVatRateBp: defaultVatRateBp,
    );
  }

  /// Adds [hit] to the cart (or increments quantity if an identical
  /// `(productId, productUnitId)` — or identical price-embedded scale label —
  /// line is already present).
  PosCartAddResult addProductHit(
    ProductSearchHit hit, {
    int? quantityMilliOverride,
    int? scalePriceLabelPiastres,
    String? scannedBarcodeOverride,
    int? vatRateBpOverride,
    bool allowNegativeStock = true,
  }) {
    final isScalePrice =
        scalePriceLabelPiastres != null && scalePriceLabelPiastres > 0;
    final deltaMilli = isScalePrice
        ? 1000
        : ((quantityMilliOverride != null && quantityMilliOverride > 0)
              ? quantityMilliOverride
              : 1000);
    final lineKey = buildPosCartLineKey(
      hit.productId,
      hit.matchedUnitId,
      scalePriceLabelPiastres: isScalePrice ? scalePriceLabelPiastres : null,
    );
    final existingIdx = state.lines.indexWhere((l) => l.lineKey == lineKey);

    final updatedLines = List<PosCartLine>.of(state.lines);
    final PosCartLine resultLine;
    final bool incremented;

    if (existingIdx != -1) {
      final current = updatedLines[existingIdx];
      resultLine = current.copyWith(
        quantityMilli: current.quantityMilli + deltaMilli,
        availableStockMilli:
            hit.availableStockMilli ?? current.availableStockMilli,
        allowNegativeStock: allowNegativeStock,
      );
      updatedLines[existingIdx] = resultLine;
      incremented = true;
    } else {
      final effectiveUnitPrice = isScalePrice
          ? scalePriceLabelPiastres
          : hit.resolvedPrice;
      resultLine = PosCartLine(
        productId: hit.productId,
        productName: hit.name,
        productUnitId: hit.matchedUnitId,
        barcode: scannedBarcodeOverride ?? hit.matchedBarcode,
        unitName: hit.displayUnitName,
        unitFactorMilli: hit.matchedFactorMilli,
        quantityMilli: deltaMilli,
        catalogUnitPrice: effectiveUnitPrice,
        unitPrice: effectiveUnitPrice,
        scalePriceLabelPiastres: isScalePrice ? scalePriceLabelPiastres : null,
        vatRateBp: vatRateBpOverride ?? state.defaultVatRateBp,
        allowsFractional: hit.allowsFractionalQuantity,
        isWeighed: hit.isWeighed,
        trackStock: hit.trackStock,
        allowNegativeStock: allowNegativeStock,
        availableStockMilli: hit.availableStockMilli,
        minStockMilli: hit.minStockMilli,
      );
      updatedLines.add(resultLine);
      incremented = false;
    }

    state = _normalizeState(state.copyWith(lines: updatedLines));
    return PosCartAddResult(
      line: resultLine,
      incrementedExisting: incremented,
      stockWarning: resultLine.exceedsAvailableStock,
    );
  }

  /// Hydrates product details (effective `vatRateBp` and `allowNegativeStock`)
  /// from [searchRepo] and adds [hit] to the cart.
  Future<PosCartAddResult> addProductSelection(
    ProductSearchHit hit, {
    required ProductSearchRepository searchRepo,
    String? branchId,
    int? quantityMilliOverride,
  }) async {
    final details = await searchRepo.getProductDetails(
      hit.productId,
      branchId: branchId,
    );
    return addProductHit(
      hit,
      quantityMilliOverride: quantityMilliOverride,
      vatRateBpOverride: details?.vatRateBp,
      allowNegativeStock: details?.allowNegativeStock ?? true,
    );
  }

  /// Looks up a scanned barcode (regular or EAN-13 scale barcode) and adds the
  /// matched product to the cart (`TAS2-22`, `core-schema §3.5`).
  Future<PosBarcodeScanResult> addFromScanEvent(
    ScanEvent event, {
    required ProductSearchRepository searchRepo,
    String? branchId,
  }) async {
    final lookupCode = event.lookupBarcode;
    if (lookupCode.isEmpty) {
      return PosBarcodeScanResult.notFound(event.rawValue);
    }

    // Try parsed scale lookup key first, then fall back to raw normalized code
    // in case a regular 13-digit barcode happens to start with 20/21.
    var hit = await searchRepo.lookupByBarcode(lookupCode, branchId: branchId);
    var usedScale = event.parsedScale != null && hit != null;

    if (hit == null && event.parsedScale != null) {
      hit = await searchRepo.lookupByBarcode(
        event.normalizedCode,
        branchId: branchId,
      );
      usedScale = false;
    }

    if (hit == null) {
      return PosBarcodeScanResult.notFound(lookupCode);
    }

    int? scaleQtyMilli;
    int? scalePricePiastres;
    if (usedScale) {
      final parsed = event.parsedScale!;
      if (parsed.valueType == ScaleValueType.weight &&
          parsed.weightMilli != null &&
          parsed.weightMilli! > 0) {
        scaleQtyMilli = parsed.weightMilli;
      } else if (parsed.valueType == ScaleValueType.price &&
          parsed.pricePiastres != null &&
          parsed.pricePiastres! > 0) {
        // Price-embedded scale barcodes carry the exact sticker price in
        // integer piastres. Keep `quantityMilli = 1000` (1 labeled pack) and
        // `unitPrice = parsed.pricePiastres` so `lineGross == labelPrice`
        // exactly with zero rounding drift (a customer must always pay the
        // exact amount printed on the scale label).
        scalePricePiastres = parsed.pricePiastres;
      }
    }

    final details = await searchRepo.getProductDetails(
      hit.productId,
      branchId: branchId,
    );
    final addResult = addProductHit(
      hit,
      quantityMilliOverride: scaleQtyMilli,
      scalePriceLabelPiastres: scalePricePiastres,
      scannedBarcodeOverride: usedScale ? event.normalizedCode : null,
      vatRateBpOverride: details?.vatRateBp,
      allowNegativeStock: details?.allowNegativeStock ?? true,
    );
    return PosBarcodeScanResult.added(lookupCode, addResult);
  }

  /// Sets the exact quantity (`*Milli`) for [lineKey]. Removes the line if
  /// `quantityMilli <= 0`.
  void setLineQuantity(String lineKey, int quantityMilli) {
    if (quantityMilli <= 0) {
      removeLine(lineKey);
      return;
    }
    final idx = state.lines.indexWhere((l) => l.lineKey == lineKey);
    if (idx == -1) return;

    final updatedLines = List<PosCartLine>.of(state.lines);
    final line = updatedLines[idx];
    final nextGross = roundMulDiv(line.unitPrice, quantityMilli, 1000);
    final clampedLineDiscount = line.lineDiscount > nextGross
        ? nextGross
        : line.lineDiscount;
    updatedLines[idx] = line.copyWith(
      quantityMilli: quantityMilli,
      lineDiscount: clampedLineDiscount,
    );
    state = _normalizeState(state.copyWith(lines: updatedLines));
  }

  /// Updates an existing cart line's quantity, unit, unit price, and/or line
  /// discount after validation and permission/override checks.
  ///
  /// If changing unit collides with another line already in the cart for the
  /// same `(productId, productUnitId)`, merges quantities into the target row.
  void updateLine({
    required String lineKey,
    required int quantityMilli,
    required int unitPrice,
    required int lineDiscount,
    String? productUnitId,
    bool clearProductUnitId = false,
    String? unitName,
    int? unitFactorMilli,
    int? catalogUnitPrice,
    String? approvedBy,
    String? approvedByName,
  }) {
    if (quantityMilli <= 0) {
      removeLine(lineKey);
      return;
    }
    final idx = state.lines.indexWhere((l) => l.lineKey == lineKey);
    if (idx == -1) return;

    final current = state.lines[idx];
    final safePrice = unitPrice < 0 ? 0 : unitPrice;
    final nextGross = roundMulDiv(safePrice, quantityMilli, 1000);
    final safeDiscount = lineDiscount < 0
        ? 0
        : (lineDiscount > nextGross ? nextGross : lineDiscount);

    final edited = current.copyWith(
      productUnitId: productUnitId,
      clearProductUnitId: clearProductUnitId,
      unitName: unitName,
      unitFactorMilli: unitFactorMilli,
      quantityMilli: quantityMilli,
      catalogUnitPrice: catalogUnitPrice,
      unitPrice: safePrice,
      lineDiscount: safeDiscount,
    );

    final updatedLines = List<PosCartLine>.of(state.lines);
    final targetKey = edited.lineKey;
    final mergeIdx = targetKey == lineKey
        ? -1
        : updatedLines.indexWhere((l) => l.lineKey == targetKey);

    if (mergeIdx != -1) {
      // When switching a line's packaging unit collides with an existing cart
      // row for the same `(productId, productUnitId)`, merge quantities into
      // one canonical row using `edited.unitPrice` for the combined quantity
      // (a single `SaleLineSnapshot` carries one `unitPrice`).
      final existingTarget = updatedLines[mergeIdx];
      final combinedQty = existingTarget.quantityMilli + edited.quantityMilli;
      final combinedGross = roundMulDiv(edited.unitPrice, combinedQty, 1000);
      final combinedDiscount =
          existingTarget.lineDiscount + edited.lineDiscount;
      updatedLines[mergeIdx] = edited.copyWith(
        quantityMilli: combinedQty,
        lineDiscount: combinedDiscount > combinedGross
            ? combinedGross
            : combinedDiscount,
      );
      updatedLines.removeAt(idx);
    } else {
      updatedLines[idx] = edited;
    }

    state = _normalizeState(
      state.copyWith(
        lines: updatedLines,
        approvedBy: approvedBy ?? state.approvedBy,
        approvedByName: approvedByName ?? state.approvedByName,
      ),
    );
  }

  /// Removes a single line from the cart.
  void removeLine(String lineKey) {
    final updatedLines = [
      for (final line in state.lines)
        if (line.lineKey != lineKey) line,
    ];
    if (updatedLines.length == state.lines.length) return;
    state = _normalizeState(state.copyWith(lines: updatedLines));
  }

  /// Sets the invoice-level discount in integer piastres (clamped to
  /// `0..preNetTotal`).
  void setInvoiceDiscount(
    int discountPiastres, {
    String? approvedBy,
    String? approvedByName,
  }) {
    final safe = discountPiastres < 0 ? 0 : discountPiastres;
    state = _normalizeState(
      state.copyWith(
        invoiceDiscount: safe,
        approvedBy: approvedBy ?? state.approvedBy,
        approvedByName: approvedByName ?? state.approvedByName,
      ),
    );
  }

  /// Selects a customer for the active cart.
  void setCustomer(PosCartCustomer customer) {
    state = state.copyWith(customer: customer);
  }

  /// Resets customer back to Cash Customer (`عميل نقدي`).
  void resetCustomerToCash() {
    state = state.copyWith(customer: PosCartCustomer.cashCustomer);
  }

  /// Updates optional invoice notes.
  void setNotes(String? notes) {
    final trimmed = notes?.trim();
    state = state.copyWith(
      notes: trimmed,
      clearNotes: trimmed == null || trimmed.isEmpty,
    );
  }

  /// Clears all lines, discounts, overrides, and resets customer to Cash.
  void clearCart() {
    state = PosCartState(
      pricesIncludeVat: state.pricesIncludeVat,
      defaultVatRateBp: state.defaultVatRateBp,
    );
  }

  /// Restores a previously parked/held cart into the active POS cart.
  void restoreHeldCart(PosHeldCart held) {
    state = _normalizeState(
      PosCartState(
        lines: List<PosCartLine>.unmodifiable(held.lines),
        customer: held.customer,
        invoiceDiscount: held.invoiceDiscount,
        pricesIncludeVat: state.pricesIncludeVat,
        defaultVatRateBp: state.defaultVatRateBp,
        approvedBy: held.approvedBy,
        approvedByName: held.approvedByName,
        notes: held.notes,
      ),
    );
  }

  /// Builds a snapshot of the active cart for local holding (`PosLocalStore`).
  PosHeldCart buildHeldCart({
    required String id,
    required String branchId,
    required int createdAtMs,
  }) {
    return PosHeldCart(
      id: id,
      branchId: branchId,
      createdAtMs: createdAtMs,
      customer: state.customer,
      lines: List<PosCartLine>.unmodifiable(state.lines),
      pricesIncludeVat: state.pricesIncludeVat,
      defaultVatRateBp: state.defaultVatRateBp,
      invoiceDiscount: state.clampedInvoiceDiscount,
      approvedBy: state.approvedBy,
      approvedByName: state.approvedByName,
      notes: state.notes,
    );
  }

  PosCartState _normalizeState(PosCartState next) {
    final immutableLines = List<PosCartLine>.unmodifiable(next.lines);
    var normalized = next.copyWith(lines: immutableLines);
    final clampedInv = normalized.clampedInvoiceDiscount;
    if (clampedInv != normalized.invoiceDiscount) {
      normalized = normalized.copyWith(invoiceDiscount: clampedInv);
    }
    if (!normalized.hasPriceOverride && !normalized.hasDiscount) {
      normalized = normalized.copyWith(clearApproval: true);
    }
    return normalized;
  }
}
