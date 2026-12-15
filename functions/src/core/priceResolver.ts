import { roundMulDiv } from "./money";

export type PriceResolutionSource =
  | "branchUnit"
  | "productUnit"
  | "branchBaseScaled"
  | "companyBaseScaled"
  | "branchBase"
  | "companyBase";

export interface ResolveProductPriceInput {
  companyBasePrice: number;
  branchBasePrice?: number | null;
  isPackagingUnit?: boolean;
  factorMilli?: number;
  productUnitPrice?: number | null;
  branchUnitPrice?: number | null;
}

export interface ResolvedProductPrice {
  pricePiastres: number;
  source: PriceResolutionSource;
}

function assertNonNegativeSafeInt(value: number, name: string): void {
  if (!Number.isSafeInteger(value) || value < 0) {
    throw new RangeError(`${name} must be a non-negative safe integer, got ${value}`);
  }
}

/**
 * Resolves the authoritative selling price in integer piastres following
 * `core-schema §3.6`:
 *
 * Packaging unit (`isPackagingUnit === true`):
 * 1. `branchUnitPrice`
 * 2. `productUnitPrice`
 * 3. `roundMulDiv(branchBasePrice, factorMilli, 1000)`
 * 4. `roundMulDiv(companyBasePrice, factorMilli, 1000)`
 *
 * Base unit (`isPackagingUnit === false`):
 * 1. `branchBasePrice`
 * 2. `companyBasePrice`
 *
 * Tested against `shared/test-vectors/pricing.json` alongside
 * `lib/core/pricing/price_resolver.dart`.
 */
export function resolveProductPrice(
  input: ResolveProductPriceInput
): ResolvedProductPrice {
  const {
    companyBasePrice,
    branchBasePrice = null,
    isPackagingUnit = false,
    factorMilli = 1000,
    productUnitPrice = null,
    branchUnitPrice = null,
  } = input;

  assertNonNegativeSafeInt(companyBasePrice, "companyBasePrice");
  if (branchBasePrice !== null) {
    assertNonNegativeSafeInt(branchBasePrice, "branchBasePrice");
  }
  if (productUnitPrice !== null) {
    assertNonNegativeSafeInt(productUnitPrice, "productUnitPrice");
  }
  if (branchUnitPrice !== null) {
    assertNonNegativeSafeInt(branchUnitPrice, "branchUnitPrice");
  }
  if (!Number.isSafeInteger(factorMilli) || factorMilli <= 0) {
    throw new RangeError(
      `factorMilli must be a positive safe integer, got ${factorMilli}`
    );
  }

  if (!isPackagingUnit) {
    if (branchBasePrice !== null) {
      return { pricePiastres: branchBasePrice, source: "branchBase" };
    }
    return { pricePiastres: companyBasePrice, source: "companyBase" };
  }

  if (branchUnitPrice !== null) {
    return { pricePiastres: branchUnitPrice, source: "branchUnit" };
  }
  if (productUnitPrice !== null) {
    return { pricePiastres: productUnitPrice, source: "productUnit" };
  }
  if (branchBasePrice !== null) {
    return {
      pricePiastres: roundMulDiv(branchBasePrice, factorMilli, 1000),
      source: "branchBaseScaled",
    };
  }
  return {
    pricePiastres: roundMulDiv(companyBasePrice, factorMilli, 1000),
    source: "companyBaseScaled",
  };
}
