import { describe, expect, it } from "vitest";
import { computeLine } from "../src/core/money";
import {
  computeOfferDiscount,
  offerRevisionKey,
  type OfferRecord,
  validateSaleOffers,
} from "../src/core/offers";
import { PERMISSIONS } from "../src/core/permissions";
import {
  authorizeSaleActor,
  validatePosDocumentPayload,
} from "../src/core/sales";
import {
  enforceSecondaryMasterGuards,
  parseUpsertMasterRequest,
} from "../src/core/upsertMasterLogic";

const COMPANY_ID = "01J0000000C0MPANY000000001";
const BRANCH_A = "01J0000000BRANCH0000000001";
const BRANCH_B = "01J0000000BRANCH0000000002";
const CASHIER_ID = "01J0000000MEMBER0000000002";
const SUPERVISOR_ID = "01J0000000MEMBER0000000003";
const PROD_MILK = "01J0000000PR0D000000000001";
const PROD_OTHER = "01J0000000PR0D000000000099";
const CAT_DAIRY = "01J0000000CAT0000000000001";
const OFFER_BUY2_GET1 = "01J00000000FFER00000000001";
const OFFER_CAT_15 = "01J00000000FFER00000000002";
const NOW_MS = 1797415200000;
const DAY_MS = 86_400_000;

describe("Scheduled offers engine & revision-based server validation (TAS2-38)", () => {
  const buy2Get1Offer: OfferRecord = {
    id: OFFER_BUY2_GET1,
    revision: 1,
    name: "اشتري 2 والتالت ببلاش",
    kind: "buy_x_get_y",
    targetType: "product",
    targetId: PROD_MILK,
    branchId: null,
    discountBp: 0,
    discountAmountPiastres: 0,
    buyQtyMilli: 2000,
    freeQtyMilli: 1000,
    startsAt: NOW_MS - DAY_MS,
    endsAt: NOW_MS + DAY_MS,
    isActive: true,
    deletedAt: null,
  };

  const rev1Doc: Record<string, unknown> = {
    id: OFFER_BUY2_GET1,
    revision: 1,
    name: "اشتري 2 والتالت ببلاش",
    kind: "buy_x_get_y",
    targetType: "product",
    targetId: PROD_MILK,
    branchId: BRANCH_A,
    discountBp: 0,
    discountAmountPiastres: 0,
    buyQtyMilli: 2000,
    freeQtyMilli: 1000,
    startsAt: NOW_MS - DAY_MS,
    endsAt: NOW_MS + DAY_MS,
    isActive: true,
    deletedAt: null,
  };

  const productsById = new Map<string, Record<string, unknown>>([
    [PROD_MILK, { categoryId: CAT_DAIRY, sellingPrice: 5000 }],
    [PROD_OTHER, { categoryId: "01J0000000CAT0000000000099", sellingPrice: 5000 }],
  ]);

  it("computes exact integer discounts for percent, fixed_amount, and buy_x_get_y", () => {
    expect(
      computeOfferDiscount({
        offer: buy2Get1Offer,
        unitPrice: 5000,
        quantityMilli: 2000,
        lineGross: 10000,
      })
    ).toBe(0);
    expect(
      computeOfferDiscount({
        offer: buy2Get1Offer,
        unitPrice: 5000,
        quantityMilli: 3000,
        lineGross: 15000,
      })
    ).toBe(5000);
    expect(
      computeOfferDiscount({
        offer: buy2Get1Offer,
        unitPrice: 5000,
        quantityMilli: 6000,
        lineGross: 30000,
      })
    ).toBe(10000);

    const pctOffer: OfferRecord = {
      ...buy2Get1Offer,
      id: OFFER_CAT_15,
      kind: "percent",
      targetType: "category",
      targetId: CAT_DAIRY,
      discountBp: 1500,
      buyQtyMilli: 0,
      freeQtyMilli: 0,
    };
    expect(
      computeOfferDiscount({
        offer: pctOffer,
        unitPrice: 5000,
        quantityMilli: 1000,
        lineGross: 5000,
      })
    ).toBe(750);

    const fixedOffer: OfferRecord = {
      ...buy2Get1Offer,
      kind: "fixed_amount",
      discountAmountPiastres: 500,
      buyQtyMilli: 0,
      freeQtyMilli: 0,
    };
    expect(
      computeOfferDiscount({
        offer: fixedOffer,
        unitPrice: 4000,
        quantityMilli: 2500,
        lineGross: 10000,
      })
    ).toBe(1250);
  });

  it("verifies active current offer revision cleanly and hard-rejects forged offers", () => {
    const offersById = new Map<string, Record<string, unknown>>([
      [OFFER_BUY2_GET1, rev1Doc],
    ]);
    const offerRevisionsByKey = new Map<string, Record<string, unknown>>([
      [offerRevisionKey(OFFER_BUY2_GET1, 1), rev1Doc],
    ]);

    const valid = validateSaleOffers({
      items: [
        {
          lineNo: 1,
          productId: PROD_MILK,
          unitPrice: 5000,
          quantityMilli: 3000,
          lineGross: 15000,
          lineDiscount: 5000,
          offerId: OFFER_BUY2_GET1,
          offerRevision: 1,
          offerDiscount: 5000,
        },
      ],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS,
      offersById,
      offerRevisionsByKey,
      productsById,
    });
    expect(valid).toEqual({
      ok: true,
      totalOfferDiscount: 5000,
      verification: "verified",
      flags: [],
      reviewFlags: [],
    });

    // Unknown offer ID -> hard rejected
    expect(
      validateSaleOffers({
        items: [
          {
            lineNo: 1,
            productId: PROD_MILK,
            unitPrice: 5000,
            quantityMilli: 3000,
            lineGross: 15000,
            lineDiscount: 5000,
            offerId: "01J00000000FFER99999999999",
            offerRevision: 1,
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_A,
        deviceTimeMs: NOW_MS,
        offersById,
        offerRevisionsByKey,
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_not_found" });

    // Wrong branch -> hard rejected
    expect(
      validateSaleOffers({
        items: [
          {
            lineNo: 1,
            productId: PROD_MILK,
            unitPrice: 5000,
            quantityMilli: 3000,
            lineGross: 15000,
            lineDiscount: 5000,
            offerId: OFFER_BUY2_GET1,
            offerRevision: 1,
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_B,
        deviceTimeMs: NOW_MS,
        offersById,
        offerRevisionsByKey,
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_branch_mismatch" });

    // Wrong target product -> hard rejected
    expect(
      validateSaleOffers({
        items: [
          {
            lineNo: 1,
            productId: PROD_OTHER,
            unitPrice: 5000,
            quantityMilli: 3000,
            lineGross: 15000,
            lineDiscount: 5000,
            offerId: OFFER_BUY2_GET1,
            offerRevision: 1,
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_A,
        deviceTimeMs: NOW_MS,
        offersById,
        offerRevisionsByKey,
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_target_mismatch" });

    // Forged/inflated offerDiscount -> hard rejected
    expect(
      validateSaleOffers({
        items: [
          {
            lineNo: 1,
            productId: PROD_MILK,
            unitPrice: 5000,
            quantityMilli: 3000,
            lineGross: 15000,
            lineDiscount: 7000,
            offerId: OFFER_BUY2_GET1,
            offerRevision: 1,
            offerDiscount: 7000,
          },
        ],
        branchId: BRANCH_A,
        deviceTimeMs: NOW_MS,
        offersById,
        offerRevisionsByKey,
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_discount_mismatch" });
  });

  it("accepts offline sales when offer was edited, disabled, shortened, or deleted after rev 1 (stale flag)", () => {
    const offerRevisionsByKey = new Map<string, Record<string, unknown>>([
      [offerRevisionKey(OFFER_BUY2_GET1, 1), rev1Doc],
    ]);

    const offlineSaleLine = {
      lineNo: 1,
      productId: PROD_MILK,
      unitPrice: 5000,
      quantityMilli: 3000,
      lineGross: 15000,
      lineDiscount: 5000,
      offerId: OFFER_BUY2_GET1,
      offerRevision: 1,
      offerDiscount: 5000,
    };

    // 1) Offer EDITED while device was offline (rev 2 changed terms to 5% off)
    const editedCurrent = {
      ...rev1Doc,
      revision: 2,
      kind: "percent",
      discountBp: 500,
      buyQtyMilli: 0,
      freeQtyMilli: 0,
    };
    const afterEdit = validateSaleOffers({
      items: [offlineSaleLine],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS,
      offersById: new Map([[OFFER_BUY2_GET1, editedCurrent]]),
      offerRevisionsByKey,
      productsById,
    });
    expect(afterEdit.ok).toBe(true);
    if (afterEdit.ok) {
      expect(afterEdit.totalOfferDiscount).toBe(5000);
      expect(afterEdit.verification).toBe("stale");
      expect(afterEdit.flags).toContain("stale_offer_revision");
      expect(afterEdit.reviewFlags).toHaveLength(1);
    }

    // 2) Offer DISABLED while device was offline (rev 2 sets isActive: false)
    const disabledCurrent = { ...rev1Doc, revision: 2, isActive: false };
    const afterDisable = validateSaleOffers({
      items: [offlineSaleLine],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS,
      offersById: new Map([[OFFER_BUY2_GET1, disabledCurrent]]),
      offerRevisionsByKey,
      productsById,
    });
    expect(afterDisable.ok).toBe(true);
    if (afterDisable.ok) {
      expect(afterDisable.verification).toBe("stale");
      expect(afterDisable.flags).toContain("stale_offer_revision");
    }

    // 3) Offer endsAt SHORTENED while device was offline (rev 2 ended earlier)
    const shortenedCurrent = {
      ...rev1Doc,
      revision: 2,
      endsAt: NOW_MS - 1000,
    };
    const afterShorten = validateSaleOffers({
      items: [offlineSaleLine],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS,
      offersById: new Map([[OFFER_BUY2_GET1, shortenedCurrent]]),
      offerRevisionsByKey,
      productsById,
    });
    expect(afterShorten.ok).toBe(true);
    if (afterShorten.ok) {
      expect(afterShorten.verification).toBe("stale");
      expect(afterShorten.flags).toContain("stale_offer_revision");
    }

    // 4) Offer DELETED (tombstoned) while device was offline (rev 2 sets deletedAt)
    const deletedCurrent = {
      ...rev1Doc,
      revision: 2,
      isActive: false,
      deletedAt: NOW_MS + 1000,
    };
    const afterDelete = validateSaleOffers({
      items: [offlineSaleLine],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS,
      offersById: new Map([[OFFER_BUY2_GET1, deletedCurrent]]),
      offerRevisionsByKey,
      productsById,
    });
    expect(afterDelete.ok).toBe(true);
    if (afterDelete.ok) {
      expect(afterDelete.verification).toBe("stale");
      expect(afterDelete.flags).toContain("stale_offer_revision");
    }
  });

  it("flags (never blocks) a printed sale when historical revision <= current is missing or deviceTime is outside rev window, while hard-rejecting forged revisions/targets/branches", () => {
    // 1) Missing historical revision doc (parent offer exists at rev 2, rev 1 missing,
    //    right branch + right product -> flagged accept with expectedDiscountAtCurrent)
    const currentRev2 = {
      ...rev1Doc,
      revision: 2,
      kind: "percent",
      discountBp: 1000,
      buyQtyMilli: 0,
      freeQtyMilli: 0,
    };
    const missingRev = validateSaleOffers({
      items: [
        {
          lineNo: 1,
          productId: PROD_MILK,
          unitPrice: 5000,
          quantityMilli: 3000,
          lineGross: 15000,
          lineDiscount: 5000,
          offerId: OFFER_BUY2_GET1,
          offerRevision: 1,
          offerDiscount: 5000,
        },
      ],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS,
      offersById: new Map([[OFFER_BUY2_GET1, currentRev2]]),
      offerRevisionsByKey: new Map(),
      productsById,
    });
    expect(missingRev.ok).toBe(true);
    if (missingRev.ok) {
      expect(missingRev.totalOfferDiscount).toBe(5000);
      expect(missingRev.verification).toBe("flagged");
      expect(missingRev.flags).toContain("offer_revision_missing");
      expect(missingRev.reviewFlags[0]?.flag).toBe("offer_revision_missing");
      expect(missingRev.reviewFlags[0]?.expectedDiscountAtCurrent).toBe(1500);
    }

    // 1b) Fabricated revision > current server revision -> hard rejected!
    expect(
      validateSaleOffers({
        items: [
          {
            lineNo: 1,
            productId: PROD_MILK,
            unitPrice: 5000,
            quantityMilli: 3000,
            lineGross: 15000,
            lineDiscount: 5000,
            offerId: OFFER_BUY2_GET1,
            offerRevision: 999,
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_A,
        deviceTimeMs: NOW_MS,
        offersById: new Map([[OFFER_BUY2_GET1, currentRev2]]),
        offerRevisionsByKey: new Map(),
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_revision_unknown" });

    // 1c) Missing historical revision on wrong product -> hard rejected!
    expect(
      validateSaleOffers({
        items: [
          {
            lineNo: 1,
            productId: PROD_OTHER,
            unitPrice: 5000,
            quantityMilli: 3000,
            lineGross: 15000,
            lineDiscount: 5000,
            offerId: OFFER_BUY2_GET1,
            offerRevision: 1,
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_A,
        deviceTimeMs: NOW_MS,
        offersById: new Map([[OFFER_BUY2_GET1, currentRev2]]),
        offerRevisionsByKey: new Map(),
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_target_mismatch" });

    // 1d) Missing historical revision on wrong branch -> hard rejected!
    expect(
      validateSaleOffers({
        items: [
          {
            lineNo: 1,
            productId: PROD_MILK,
            unitPrice: 5000,
            quantityMilli: 3000,
            lineGross: 15000,
            lineDiscount: 5000,
            offerId: OFFER_BUY2_GET1,
            offerRevision: 1,
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_B,
        deviceTimeMs: NOW_MS,
        offersById: new Map([[OFFER_BUY2_GET1, currentRev2]]),
        offerRevisionsByKey: new Map(),
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_branch_mismatch" });

    // 2) Sale deviceTime outside the referenced revision's schedule window
    const outsideWindow = validateSaleOffers({
      items: [
        {
          lineNo: 1,
          productId: PROD_MILK,
          unitPrice: 5000,
          quantityMilli: 3000,
          lineGross: 15000,
          lineDiscount: 5000,
          offerId: OFFER_BUY2_GET1,
          offerRevision: 1,
          offerDiscount: 5000,
        },
      ],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS + 2 * DAY_MS,
      offersById: new Map([[OFFER_BUY2_GET1, rev1Doc]]),
      offerRevisionsByKey: new Map([
        [offerRevisionKey(OFFER_BUY2_GET1, 1), rev1Doc],
      ]),
      productsById,
    });
    expect(outsideWindow.ok).toBe(true);
    if (outsideWindow.ok) {
      expect(outsideWindow.verification).toBe("flagged");
      expect(outsideWindow.flags).toContain("offer_outside_window");
      expect(outsideWindow.reviewFlags[0]?.flag).toBe("offer_outside_window");
    }
  });

  it("allows cashier sale with verified auto-offer and still blocks unauthorized manual discount", () => {
    const lineMath = computeLine(
      { unitPrice: 5000, quantityMilli: 3000, lineDiscount: 5000, vatRateBp: 1400 },
      true
    );
    const payload = {
      invoiceNo: "D1-20261216-0001",
      branchId: BRANCH_A,
      businessDay: "20261216",
      createdBy: CASHIER_ID,
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      subTotal: lineMath.lineGross,
      discount: 5000,
      invoiceDiscount: 0,
      tax: lineMath.lineTax,
      total: lineMath.lineTotal,
      paidTotal: lineMath.lineTotal,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: PROD_MILK,
          productName: "لبن جهينة",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 3000,
          baseQuantityMilli: 3000,
          unitPrice: 5000,
          unitCost: 3500,
          priceOverridden: false,
          lineDiscount: 5000,
          offerId: OFFER_BUY2_GET1,
          offerRevision: 1,
          offerName: "اشتري 2 والتالت ببلاش",
          offerDiscount: 5000,
          vatRateBp: 1400,
          lineGross: lineMath.lineGross,
          lineNet: lineMath.lineNet,
          lineTax: lineMath.lineTax,
          lineTotal: lineMath.lineTotal,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: lineMath.lineTotal }],
    };

    const checked = validatePosDocumentPayload("sales", payload, {
      expectedInvoicePrefix: "D1",
      deviceSeq: 1,
    });
    expect(checked.ok).toBe(true);
    if (!checked.ok || checked.collection !== "sales") return;
    expect(checked.hasDiscount).toBe(false);
    expect(checked.totalOfferDiscount).toBe(5000);
    expect(checked.lineOfferChecks[0]?.offerRevision).toBe(1);

    const cashierAuth = authorizeSaleActor({
      branchId: BRANCH_A,
      actor: {
        memberExists: true,
        memberData: {
          status: "active",
          roleId: "cashier",
          branchIds: [BRANCH_A],
        },
        roleExists: true,
        roleData: { permissions: [PERMISSIONS.posSell], maxDiscountBp: 0 },
      },
      approver: null,
      enabledModules: ["core", "pos", "products"],
      hasDiscount: checked.hasDiscount,
      discountBp: checked.discountBp,
      hasPriceOverride: false,
      hasCreditPayment: false,
    });
    expect(cashierAuth).toEqual({ ok: true });

    // Supervisor (10% cap) adding 15% manual discount on top of auto-offer -> rejected
    const supervisorOverCap = authorizeSaleActor({
      branchId: BRANCH_A,
      actor: {
        memberExists: true,
        memberData: {
          status: "active",
          roleId: "sup",
          branchIds: [BRANCH_A],
        },
        roleExists: true,
        roleData: {
          permissions: [PERMISSIONS.posSell, PERMISSIONS.posDiscount],
          maxDiscountBp: 1000,
        },
      },
      approver: null,
      enabledModules: ["core", "pos", "products"],
      hasDiscount: true,
      discountBp: 1500,
      hasPriceOverride: false,
      hasCreditPayment: false,
    });
    expect(supervisorOverCap.ok).toBe(false);
  });

  it("validates upsertMaster offers payloads and enforces branch scope guards", () => {
    const parsed = parseUpsertMasterRequest(
      {
        collection: "offers",
        id: OFFER_BUY2_GET1,
        expectedRevision: 0,
        data: {
          name: "اشتري 2 والتالت ببلاش",
          kind: "buy_x_get_y",
          targetType: "product",
          targetId: PROD_MILK,
          buyQtyMilli: 2000,
          freeQtyMilli: 1000,
          startsAt: NOW_MS - DAY_MS,
          endsAt: NOW_MS + DAY_MS,
          isActive: true,
        },
      },
      COMPANY_ID
    );
    expect(parsed.collection).toBe("offers");
    expect(parsed.data?.branchId).toBeNull();

    // endsAt <= startsAt rejected
    expect(() =>
      parseUpsertMasterRequest(
        {
          collection: "offers",
          id: OFFER_BUY2_GET1,
          data: {
            name: "عرض خاطئ",
            kind: "percent",
            targetType: "product",
            targetId: PROD_MILK,
            discountBp: 1000,
            startsAt: NOW_MS,
            endsAt: NOW_MS,
          },
        },
        COMPANY_ID
      )
    ).toThrow(/endsAt/);

    // Branch-scoped manager cannot create company-wide offer (`branchId: null`)
    expect(() =>
      enforceSecondaryMasterGuards({
        collection: "offers",
        docId: OFFER_BUY2_GET1,
        incomingData: { branchId: null },
        isDelete: false,
        caller: {
          roleId: "manager",
          rolePermissions: [PERMISSIONS.productsPriceChange],
          enabledModules: ["core", "pos", "products"],
          branchIds: [BRANCH_A],
        },
      })
    ).toThrow(/company-wide|out-of-scope/);

    // Branch-scoped manager cannot hijack existing company-wide offer
    expect(() =>
      enforceSecondaryMasterGuards({
        collection: "offers",
        docId: OFFER_BUY2_GET1,
        existingData: { branchId: null },
        incomingData: { branchId: BRANCH_A },
        isDelete: false,
        caller: {
          roleId: "manager",
          rolePermissions: [PERMISSIONS.productsPriceChange],
          enabledModules: ["core", "pos", "products"],
          branchIds: [BRANCH_A],
        },
      })
    ).toThrow(/company-wide|out-of-scope/);

    // Same-branch offer for branch-scoped manager is allowed
    expect(() =>
      enforceSecondaryMasterGuards({
        collection: "offers",
        docId: OFFER_BUY2_GET1,
        incomingData: { branchId: BRANCH_A },
        isDelete: false,
        caller: {
          roleId: "manager",
          rolePermissions: [PERMISSIONS.productsPriceChange],
          enabledModules: ["core", "pos", "products"],
          branchIds: [BRANCH_A],
        },
      })
    ).not.toThrow();

    expect(SUPERVISOR_ID).toBeTruthy();
  });
});
