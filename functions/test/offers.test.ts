import { describe, expect, it } from "vitest";
import { computeLine } from "../src/core/money";
import {
  computeOfferDiscount,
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
const CAT_DAIRY = "01J0000000CAT0000000000001";
const OFFER_BUY2_GET1 = "01J00000000FFER00000000001";
const OFFER_CAT_15 = "01J00000000FFER00000000002";
const NOW_MS = 1797415200000;
const DAY_MS = 86_400_000;

describe("Scheduled offers engine & server validation (TAS2-38)", () => {
  const buy2Get1Offer: OfferRecord = {
    id: OFFER_BUY2_GET1,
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

  it("validates pushed sale offers authoritatively and rejects forged or expired offers", () => {
    const offersById = new Map<string, Record<string, unknown>>([
      [
        OFFER_BUY2_GET1,
        {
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
        },
      ],
    ]);
    const productsById = new Map<string, Record<string, unknown>>([
      [PROD_MILK, { categoryId: CAT_DAIRY, sellingPrice: 5000 }],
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
          offerDiscount: 5000,
        },
      ],
      branchId: BRANCH_A,
      deviceTimeMs: NOW_MS,
      offersById,
      productsById,
    });
    expect(valid).toEqual({ ok: true, totalOfferDiscount: 5000 });

    // Wrong branch -> rejected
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
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_B,
        deviceTimeMs: NOW_MS,
        offersById,
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_branch_mismatch" });

    // Expired timestamp -> rejected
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
            offerDiscount: 5000,
          },
        ],
        branchId: BRANCH_A,
        deviceTimeMs: NOW_MS + 2 * DAY_MS,
        offersById,
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_outside_schedule" });

    // Forged/inflated offerDiscount -> rejected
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
            offerDiscount: 7000,
          },
        ],
        branchId: BRANCH_A,
        deviceTimeMs: NOW_MS,
        offersById,
        productsById,
      })
    ).toEqual({ ok: false, reason: "offer_discount_mismatch" });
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

    // Branch-scoped manager cannot hijack existing company-wide offer by
    // supplying their own branchId in incomingData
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

    // Suppress unused constant check
    expect(SUPERVISOR_ID).toBeTruthy();
  });
});
