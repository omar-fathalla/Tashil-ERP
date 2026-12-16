import { roundMulDiv } from "./money";

export const OFFER_KINDS = ["percent", "fixed_amount", "buy_x_get_y"] as const;
export type OfferKind = (typeof OFFER_KINDS)[number];

export const OFFER_TARGET_TYPES = ["product", "category"] as const;
export type OfferTargetType = (typeof OFFER_TARGET_TYPES)[number];

export type OfferVerificationStatus = "none" | "verified" | "stale" | "flagged";

export interface OfferRecord {
  readonly id: string;
  readonly revision: number;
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
  readonly offerRevision: number | null;
  readonly offerDiscount: number;
}

export type OfferReviewFlagCode =
  | "stale_offer_revision"
  | "offer_revision_missing"
  | "offer_outside_window"
  | "offer_inactive_revision";

export interface OfferReviewFlag {
  readonly lineNo: number;
  readonly offerId: string;
  readonly offerRevision: number | null;
  readonly offerDiscount: number;
  readonly expectedDiscountAtCurrent?: number;
  readonly flag: OfferReviewFlagCode;
  readonly reason: string;
}

export function offerRevisionKey(offerId: string, revision: number): string {
  return `${offerId}@${revision}`;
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
 * Parses a Firestore `companies/{cid}/offers/{id}` or
 * `companies/{cid}/offers/{id}/revisions/{rev}` document into a typed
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
    revision: asNonNegSafeInt(data.revision, 1),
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

export type SaleOffersValidationResult =
  | {
      readonly ok: true;
      readonly totalOfferDiscount: number;
      readonly verification: OfferVerificationStatus;
      readonly flags: readonly OfferReviewFlagCode[];
      readonly reviewFlags: readonly OfferReviewFlag[];
    }
  | { readonly ok: false; readonly reason: string };

function checkOfferBranchAndTarget(
  offer: OfferRecord,
  productId: string,
  branchId: string,
  productsById: ReadonlyMap<string, Record<string, unknown>>
): "offer_branch_mismatch" | "offer_target_mismatch" | null {
  if (offer.branchId !== null && offer.branchId !== branchId) {
    return "offer_branch_mismatch";
  }

  if (offer.targetType === "product") {
    if (offer.targetId !== productId) {
      return "offer_target_mismatch";
    }
    return null;
  }

  const productData = productsById.get(productId);
  const productCategoryId =
    typeof productData?.categoryId === "string"
      ? productData.categoryId.trim()
      : "";
  if (!productCategoryId || productCategoryId !== offer.targetId) {
    return "offer_target_mismatch";
  }
  return null;
}

/**
 * Authoritatively verifies every `offerId` / `offerRevision` / `offerDiscount`
 * claimed on a pushed `sales` document against immutable server-side offer
 * revisions (`offers/{id}/revisions/{rev}`) and `products` (`TAS2-38`).
 *
 * Offline-first contract (`AGENTS.md` Rules #6 & #10):
 * - A sale committed offline under an older revision that was later edited,
 *   deactivated, shortened, or deleted is ALWAYS accepted when it matches the
 *   referenced revision's terms, and tagged with `stale_offer_revision` for
 *   audit visibility.
 * - If the offer exists but the referenced revision doc is missing, or the
 *   sale's `deviceTime` falls outside that revision's schedule window / active
 *   state, the printed sale is still accepted and flagged (`reviewFlags`) so
 *   offline till totals never desync permanently.
 * - Hard rejections remain for forged cases: unknown offer ID, wrong branch,
 *   wrong product/category target, or a claimed discount that does not match
 *   the referenced revision's formula.
 */
export function validateSaleOffers(options: {
  readonly items: readonly SaleLineOfferCheckInput[];
  readonly branchId: string;
  readonly deviceTimeMs: number;
  readonly offersById: ReadonlyMap<string, Record<string, unknown>>;
  readonly offerRevisionsByKey?: ReadonlyMap<string, Record<string, unknown>>;
  readonly productsById: ReadonlyMap<string, Record<string, unknown>>;
}): SaleOffersValidationResult {
  let totalOfferDiscount = 0;
  let sawOffer = false;
  let hasStale = false;
  let hasFlagged = false;
  const flagSet = new Set<OfferReviewFlagCode>();
  const reviewFlags: OfferReviewFlag[] = [];
  const revisionsMap =
    options.offerRevisionsByKey ?? new Map<string, Record<string, unknown>>();

  for (const line of options.items) {
    if (line.offerId === null) {
      if (line.offerDiscount !== 0) {
        return { ok: false, reason: "offer_discount_without_offer_id" };
      }
      continue;
    }

    sawOffer = true;
    if (line.offerDiscount <= 0) {
      return { ok: false, reason: "offer_discount_must_be_positive" };
    }
    if (line.offerDiscount > line.lineDiscount) {
      return { ok: false, reason: "offer_discount_exceeds_line_discount" };
    }

    const currentRaw = options.offersById.get(line.offerId);
    const revRaw =
      line.offerRevision !== null
        ? revisionsMap.get(offerRevisionKey(line.offerId, line.offerRevision))
        : undefined;

    if (!currentRaw && !revRaw) {
      return { ok: false, reason: "offer_not_found" };
    }

    const currentOffer = parseOfferRecord(line.offerId, currentRaw);

    let refRaw: Record<string, unknown> | undefined;
    if (line.offerRevision !== null) {
      if (revRaw) {
        refRaw = revRaw;
      } else if (
        currentOffer !== null &&
        currentOffer.revision === line.offerRevision
      ) {
        refRaw = currentRaw;
      } else {
        if (!currentOffer) {
          return { ok: false, reason: "offer_not_found" };
        }
        // Every offer write creates its revision snapshot atomically, so a
        // revision higher than the current server revision can never come from
        // a real device — hard-reject to prevent manual-discount-cap bypass.
        if (line.offerRevision > currentOffer.revision) {
          return { ok: false, reason: "offer_revision_unknown" };
        }

        // Still enforce branch and target (product/category) forgery checks
        // against the current offer before accepting a missing historical
        // revision (<= current) with an audit review flag.
        const scopeMismatch = checkOfferBranchAndTarget(
          currentOffer,
          line.productId,
          options.branchId,
          options.productsById
        );
        if (scopeMismatch !== null) {
          return { ok: false, reason: scopeMismatch };
        }

        const expectedDiscountAtCurrent = computeOfferDiscount({
          offer: currentOffer,
          unitPrice: line.unitPrice,
          quantityMilli: line.quantityMilli,
          lineGross: line.lineGross,
        });

        // Parent offer exists and targets this branch & product/category, but
        // the historical revision doc is missing. Never block sync of an
        // already-printed offline sale — accept and emit an audit review flag.
        hasFlagged = true;
        flagSet.add("offer_revision_missing");
        reviewFlags.push({
          lineNo: line.lineNo,
          offerId: line.offerId,
          offerRevision: line.offerRevision,
          offerDiscount: line.offerDiscount,
          expectedDiscountAtCurrent,
          flag: "offer_revision_missing",
          reason: "Referenced offer revision document is missing on server.",
        });
        totalOfferDiscount += line.offerDiscount;
        continue;
      }
    } else {
      refRaw = currentRaw;
    }

    const refOffer = parseOfferRecord(line.offerId, refRaw);
    if (!refOffer) {
      return { ok: false, reason: "offer_not_found" };
    }

    // Hard forgery checks against the referenced revision's immutable terms.
    const refScopeMismatch = checkOfferBranchAndTarget(
      refOffer,
      line.productId,
      options.branchId,
      options.productsById
    );
    if (refScopeMismatch !== null) {
      return { ok: false, reason: refScopeMismatch };
    }

    const expectedDiscount = computeOfferDiscount({
      offer: refOffer,
      unitPrice: line.unitPrice,
      quantityMilli: line.quantityMilli,
      lineGross: line.lineGross,
    });
    if (line.offerDiscount !== expectedDiscount) {
      return { ok: false, reason: "offer_discount_mismatch" };
    }

    // Non-blocking schedule / status / staleness audit checks.
    const refDeleted =
      refOffer.deletedAt !== null && refOffer.deletedAt !== undefined;
    if (refDeleted || !refOffer.isActive) {
      hasFlagged = true;
      flagSet.add("offer_inactive_revision");
      reviewFlags.push({
        lineNo: line.lineNo,
        offerId: line.offerId,
        offerRevision: line.offerRevision ?? refOffer.revision,
        offerDiscount: line.offerDiscount,
        flag: "offer_inactive_revision",
        reason: refDeleted
          ? "Sale referenced a deleted offer revision."
          : "Sale referenced an inactive offer revision.",
      });
    } else if (
      options.deviceTimeMs < refOffer.startsAt ||
      options.deviceTimeMs > refOffer.endsAt
    ) {
      hasFlagged = true;
      flagSet.add("offer_outside_window");
      reviewFlags.push({
        lineNo: line.lineNo,
        offerId: line.offerId,
        offerRevision: line.offerRevision ?? refOffer.revision,
        offerDiscount: line.offerDiscount,
        flag: "offer_outside_window",
        reason:
          "Sale deviceTime fell outside the referenced offer revision schedule window.",
      });
    } else if (
      currentOffer !== null &&
      currentOffer.revision > refOffer.revision
    ) {
      hasStale = true;
      flagSet.add("stale_offer_revision");
      reviewFlags.push({
        lineNo: line.lineNo,
        offerId: line.offerId,
        offerRevision: refOffer.revision,
        offerDiscount: line.offerDiscount,
        flag: "stale_offer_revision",
        reason: `Offer updated to revision ${currentOffer.revision} after offline sale used revision ${refOffer.revision}.`,
      });
    }

    totalOfferDiscount += line.offerDiscount;
  }

  const verification: OfferVerificationStatus = !sawOffer
    ? "none"
    : hasFlagged
      ? "flagged"
      : hasStale
        ? "stale"
        : "verified";

  return {
    ok: true,
    totalOfferDiscount,
    verification,
    flags: Array.from(flagSet),
    reviewFlags,
  };
}
