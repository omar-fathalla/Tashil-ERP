import { roundMulDiv } from "./money";

export const OFFER_KINDS = ["percent", "fixed_amount", "buy_x_get_y"] as const;
export type OfferKind = (typeof OFFER_KINDS)[number];

export const OFFER_TARGET_TYPES = ["product", "category"] as const;
export type OfferTargetType = (typeof OFFER_TARGET_TYPES)[number];

export interface OfferRecord {
  readonly id: string;
  readonly name: string;
  readonly kind: OfferKind;
  readonly targetType: OfferTargetType;
  readonly targetId: string;
  readonly branchId: string | null;
  readonly discountBp: number;
  readonly discountAmountPiastres: number;
  readonly buyQtyMilli: number;
  readonly freeQtyMilli: number;
  readonly startsAt: number;
  readonly endsAt: number;
  readonly isActive: boolean;
  readonly deletedAt: unknown;
}

export interface SaleLineOfferCheckInput {
  readonly lineNo: number;
  readonly productId: string;
  readonly unitPrice: number;
  readonly quantityMilli: number;
  readonly lineGross: number;
  readonly lineDiscount: number;
  readonly offerId: string | null;
  readonly offerDiscount: number;
}

function asNonNegSafeInt(value: unknown, fallback = 0): number {
  if (
    typeof value === "number" &&
    Number.isSafeInteger(value) &&
    value >= 0
  ) {
    return value;
  }
  return fallback;
}

/**
 * Parses a Firestore `companies/{cid}/offers/{id}` document into a typed
 * [OfferRecord], returning `null` if malformed.
 */
export function parseOfferRecord(
  id: string,
  data: Record<string, unknown> | undefined
): OfferRecord | null {
  if (!data) return null;
  const kind = data.kind;
  if (
    kind !== "percent" &&
    kind !== "fixed_amount" &&
    kind !== "buy_x_get_y"
  ) {
    return null;
  }
  const targetType = data.targetType;
  if (targetType !== "product" && targetType !== "category") {
    return null;
  }
  const targetId =
    typeof data.targetId === "string" ? data.targetId.trim() : "";
  if (!targetId) return null;

  const startsAt = asNonNegSafeInt(data.startsAt, -1);
  const endsAt = asNonNegSafeInt(data.endsAt, -1);
  if (startsAt < 0 || endsAt <= startsAt) return null;

  const branchId =
    typeof data.branchId === "string" && data.branchId.trim().length > 0
      ? data.branchId.trim()
      : null;

  return {
    id,
    name: typeof data.name === "string" ? data.name.trim() : "",
    kind,
    targetType,
    targetId,
    branchId,
    discountBp: asNonNegSafeInt(data.discountBp, 0),
    discountAmountPiastres: asNonNegSafeInt(data.discountAmountPiastres, 0),
    buyQtyMilli: asNonNegSafeInt(data.buyQtyMilli, 0),
    freeQtyMilli: asNonNegSafeInt(data.freeQtyMilli, 0),
    startsAt,
    endsAt,
    isActive: data.isActive === true,
    deletedAt: data.deletedAt ?? null,
  };
}

/**
 * Computes exact integer piastre discount for one scheduled offer on one sale
 * line (`TAS2-38`). Mirrors Dart `OfferEngine.computeOfferDiscount` identically.
 */
export function computeOfferDiscount(options: {
  readonly offer: OfferRecord;
  readonly unitPrice: number;
  readonly quantityMilli: number;
  readonly lineGross: number;
}): number {
  const { offer, unitPrice, quantityMilli, lineGross } = options;
  if (lineGross <= 0 || quantityMilli <= 0 || unitPrice < 0) return 0;

  let rawDiscount = 0;
  if (offer.kind === "percent") {
    if (offer.discountBp > 0) {
      const clampedBp = offer.discountBp > 10000 ? 10000 : offer.discountBp;
      rawDiscount = roundMulDiv(lineGross, clampedBp, 10000);
    }
  } else if (offer.kind === "fixed_amount") {
    if (offer.discountAmountPiastres > 0) {
      rawDiscount = roundMulDiv(
        offer.discountAmountPiastres,
        quantityMilli,
        1000
      );
    }
  } else if (offer.kind === "buy_x_get_y") {
    if (offer.buyQtyMilli > 0 && offer.freeQtyMilli > 0 && unitPrice > 0) {
      const bundleMilli = offer.buyQtyMilli + offer.freeQtyMilli;
      if (bundleMilli > 0 && quantityMilli >= bundleMilli) {
        const bundles = Math.floor(quantityMilli / bundleMilli);
        const freeQtyTotal = bundles * offer.freeQtyMilli;
        rawDiscount = roundMulDiv(unitPrice, freeQtyTotal, 1000);
      }
    }
  }

  if (rawDiscount <= 0) return 0;
  return rawDiscount > lineGross ? lineGross : rawDiscount;
}

/**
 * Authoritatively verifies every `offerId` / `offerDiscount` claimed on a
 * pushed `sales` document against Firestore `offers` and `products` (`TAS2-38`)
 * so a compromised device cannot forge automatic offer discounts to bypass
 * `pos.discount` / `maxDiscountBp` enforcement.
 */
export function validateSaleOffers(options: {
  readonly items: readonly SaleLineOfferCheckInput[];
  readonly branchId: string;
  readonly deviceTimeMs: number;
  readonly offersById: ReadonlyMap<string, Record<string, unknown>>;
  readonly productsById: ReadonlyMap<string, Record<string, unknown>>;
}): { readonly ok: true; readonly totalOfferDiscount: number } | { readonly ok: false; readonly reason: string } {
  let totalOfferDiscount = 0;

  for (const line of options.items) {
    if (line.offerId === null) {
      if (line.offerDiscount !== 0) {
        return { ok: false, reason: "offer_discount_without_offer_id" };
      }
      continue;
    }

    if (line.offerDiscount <= 0) {
      return { ok: false, reason: "offer_discount_must_be_positive" };
    }
    if (line.offerDiscount > line.lineDiscount) {
      return { ok: false, reason: "offer_discount_exceeds_line_discount" };
    }

    const rawOffer = options.offersById.get(line.offerId);
    const offer = parseOfferRecord(line.offerId, rawOffer);
    if (!offer) {
      return { ok: false, reason: "offer_not_found" };
    }
    if (offer.deletedAt !== null && offer.deletedAt !== undefined) {
      return { ok: false, reason: "offer_deleted" };
    }
    if (!offer.isActive) {
      return { ok: false, reason: "offer_inactive" };
    }
    if (offer.branchId !== null && offer.branchId !== options.branchId) {
      return { ok: false, reason: "offer_branch_mismatch" };
    }
    if (
      options.deviceTimeMs < offer.startsAt ||
      options.deviceTimeMs > offer.endsAt
    ) {
      return { ok: false, reason: "offer_outside_schedule" };
    }

    if (offer.targetType === "product") {
      if (offer.targetId !== line.productId) {
        return { ok: false, reason: "offer_target_mismatch" };
      }
    } else {
      const productData = options.productsById.get(line.productId);
      const productCategoryId =
        typeof productData?.categoryId === "string"
          ? productData.categoryId.trim()
          : "";
      if (!productCategoryId || productCategoryId !== offer.targetId) {
        return { ok: false, reason: "offer_target_mismatch" };
      }
    }

    const expectedDiscount = computeOfferDiscount({
      offer,
      unitPrice: line.unitPrice,
      quantityMilli: line.quantityMilli,
      lineGross: line.lineGross,
    });
    if (line.offerDiscount !== expectedDiscount) {
      return { ok: false, reason: "offer_discount_mismatch" };
    }

    totalOfferDiscount += line.offerDiscount;
  }

  return { ok: true, totalOfferDiscount };
}
