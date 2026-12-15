import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/money/money_math.dart';

/// Which tier of `core-schema §3.6` supplied the resolved selling price.
enum PriceResolutionSource {
  branchUnit,
  productUnit,
  branchBaseScaled,
  companyBaseScaled,
  branchBase,
  companyBase,
}

/// Output of [resolveProductPrice] (integer piastres, zero `double`).
@immutable
class ResolvedProductPrice {
  const new({required this.pricePiastres, required this.source});

  final int pricePiastres;
  final PriceResolutionSource source;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedProductPrice &&
          pricePiastres == other.pricePiastres &&
          source == other.source;

  @override
  int get hashCode => Object.hash(pricePiastres, source);
}

/// Resolves the authoritative selling price in integer piastres following
/// `core-schema §3.6`:
///
/// For a packaging unit (`isPackagingUnit == true`):
/// 1. [branchUnitPrice] (`productBranchPrices` for this branch + unit)
/// 2. [productUnitPrice] (`product_units.selling_price`)
/// 3. `roundMulDiv(branchBasePrice, factorMilli, 1000)` when [branchBasePrice]
///    is set
/// 4. `roundMulDiv(companyBasePrice, factorMilli, 1000)`
///
/// For the base unit (`isPackagingUnit == false`):
/// 1. [branchBasePrice] (`productBranchPrices` for this branch + base unit)
/// 2. [companyBasePrice] (`products.selling_price`)
///
/// Tested against `shared/test-vectors/pricing.json` alongside
/// `functions/src/core/priceResolver.ts`.
ResolvedProductPrice resolveProductPrice({
  required int companyBasePrice,
  int? branchBasePrice,
  bool isPackagingUnit = false,
  int factorMilli = 1000,
  int? productUnitPrice,
  int? branchUnitPrice,
}) {
  if (companyBasePrice < 0) {
    throw RangeError.value(
      companyBasePrice,
      'companyBasePrice',
      'must be >= 0',
    );
  }
  if (branchBasePrice != null && branchBasePrice < 0) {
    throw RangeError.value(branchBasePrice, 'branchBasePrice', 'must be >= 0');
  }
  if (productUnitPrice != null && productUnitPrice < 0) {
    throw RangeError.value(
      productUnitPrice,
      'productUnitPrice',
      'must be >= 0',
    );
  }
  if (branchUnitPrice != null && branchUnitPrice < 0) {
    throw RangeError.value(branchUnitPrice, 'branchUnitPrice', 'must be >= 0');
  }
  if (factorMilli <= 0) {
    throw RangeError.value(factorMilli, 'factorMilli', 'must be > 0');
  }

  if (!isPackagingUnit) {
    if (branchBasePrice != null) {
      return ResolvedProductPrice(
        pricePiastres: branchBasePrice,
        source: PriceResolutionSource.branchBase,
      );
    }
    return ResolvedProductPrice(
      pricePiastres: companyBasePrice,
      source: PriceResolutionSource.companyBase,
    );
  }

  if (branchUnitPrice != null) {
    return ResolvedProductPrice(
      pricePiastres: branchUnitPrice,
      source: PriceResolutionSource.branchUnit,
    );
  }
  if (productUnitPrice != null) {
    return ResolvedProductPrice(
      pricePiastres: productUnitPrice,
      source: PriceResolutionSource.productUnit,
    );
  }
  if (branchBasePrice != null) {
    return ResolvedProductPrice(
      pricePiastres: roundMulDiv(branchBasePrice, factorMilli, 1000),
      source: PriceResolutionSource.branchBaseScaled,
    );
  }
  return ResolvedProductPrice(
    pricePiastres: roundMulDiv(companyBasePrice, factorMilli, 1000),
    source: PriceResolutionSource.companyBaseScaled,
  );
}
