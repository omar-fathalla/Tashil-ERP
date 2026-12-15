import { describe, expect, it } from "vitest";
import { PERMISSIONS } from "../../src/core/permissions";
import {
  authorizeReceivingActor,
  computeBaseQuantityMilli,
  computeBaseUnitCost,
  isReceivingDocumentCollection,
  validatePurchasePayload,
} from "../../src/core/receiving";
import { computeWeightedAverageCost } from "../../src/projector/registry";

const BRANCH_ID = "01JABCDEF00000000000000001";
const MEMBER_ID = "01JABCDEF00000000000000002";
const SUPPLIER_ID = "01JABCDEF00000000000000003";
const PROD_ID = "01JABCDEF00000000000000004";
const CARTON_UNIT_ID = "01JABCDEF00000000000000005";

describe("Step 10 Receiving pure logic (TAS2-18)", () => {
  it("identifies receiving collections and converts carton quantities & costs in integer arithmetic", () => {
    expect(isReceivingDocumentCollection("purchases")).toBe(true);
    expect(isReceivingDocumentCollection("sales")).toBe(false);

    // 2 cartons x factor 12 = 24 base units (24000 milli)
    expect(computeBaseQuantityMilli(2000, 12000)).toBe(24000);
    // 1.5 cartons x factor 12 = 18 base units (18000 milli)
    expect(computeBaseQuantityMilli(1500, 12000)).toBe(18000);
    // 120.00 EGP/carton (12000) / 12 = 10.00 EGP/unit (1000)
    expect(computeBaseUnitCost(12000, 12000)).toBe(1000);
    // 100.00 EGP/carton (10000) / 12 = 833.333 -> 833 piastres (half away from zero)
    expect(computeBaseUnitCost(10000, 12000)).toBe(833);
    // 100.02 EGP/carton (10002) / 12 = 833.5 -> 834 piastres (half away from zero)
    expect(computeBaseUnitCost(10002, 12000)).toBe(834);
  });

  it("matches hand-calculated weighted average cost vectors including oldQty <= 0", () => {
    // oldQty == 0 -> newCost = inCost
    expect(computeWeightedAverageCost(0, 1000, 12000, 1500)).toBe(1500);
    // oldQty < 0 (oversold) -> newCost = inCost
    expect(computeWeightedAverageCost(-5000, 1000, 12000, 1500)).toBe(1500);
    // 10 units @ 10.00 EGP + 10 units @ 20.00 EGP = 15.00 EGP
    expect(computeWeightedAverageCost(10000, 1000, 10000, 2000)).toBe(1500);
    // 10 units @ 10.00 EGP + 20 units @ 13.00 EGP = (10000 + 26000) / 30 = 12.00 EGP
    expect(computeWeightedAverageCost(10000, 1000, 20000, 1300)).toBe(1200);
    // Half away from zero tie: 1 @ 100 + 1 @ 101 = 100.5 -> 101
    expect(computeWeightedAverageCost(1000, 100, 1000, 101)).toBe(101);
    // Bonus/free purchase (inCost == 0): 10 @ 1000 + 10 @ 0 = 500
    expect(computeWeightedAverageCost(10000, 1000, 10000, 0)).toBe(500);
  });

  it("validates valid base and carton purchase payloads and rejects tampered math", () => {
    const validCarton = validatePurchasePayload({
      branchId: BRANCH_ID,
      createdBy: MEMBER_ID,
      purchaseNo: "PUR-D1-00001",
      supplierId: SUPPLIER_ID,
      supplierName: "شركة الألبان المتحدة",
      supplierInvoiceNo: "SUP-991",
      paymentMethod: "credit",
      subTotal: 24000,
      discount: 0,
      tax: 0,
      total: 24000,
      lines: [
        {
          lineNo: 1,
          productId: PROD_ID,
          productName: "لبن جهينة",
          productUnitId: CARTON_UNIT_ID,
          unitName: "كرتونة 12",
          unitFactorMilli: 12000,
          quantityMilli: 2000,
          baseQuantityMilli: 24000,
          purchaseUnitCost: 12000,
          unitCost: 1000,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: 24000,
          lineNet: 24000,
          lineTax: 0,
          lineTotal: 24000,
          trackStock: true,
        },
      ],
    });
    expect(validCarton).toEqual({ ok: true, createdBy: MEMBER_ID });

    // Missing/invalid createdBy
    expect(validatePurchasePayload({ branchId: BRANCH_ID })).toEqual({
      ok: false,
      reason: "receiving_document_forbidden",
    });

    // Malformed payload (empty lines)
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-1",
        supplierName: "مورد",
        subTotal: 0,
        total: 0,
        lines: [],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_payload" });

    // Duplicate lineNo
    const baseLine = {
      lineNo: 1,
      productId: PROD_ID,
      productName: "لبن",
      unitName: "قطعة",
      unitFactorMilli: 1000,
      quantityMilli: 1000,
      baseQuantityMilli: 1000,
      purchaseUnitCost: 1000,
      unitCost: 1000,
      lineDiscount: 0,
      vatRateBp: 0,
      lineGross: 1000,
      lineNet: 1000,
      lineTax: 0,
      lineTotal: 1000,
      trackStock: true,
    };
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-2",
        supplierName: "مورد",
        subTotal: 2000,
        total: 2000,
        lines: [baseLine, { ...baseLine }],
      })
    ).toEqual({ ok: false, reason: "duplicate_purchase_line_no" });

    // Tampered baseQuantityMilli (claims 9999 instead of 12000 for carton x12)
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-3",
        supplierName: "مورد",
        subTotal: 12000,
        total: 12000,
        lines: [
          {
            ...baseLine,
            unitFactorMilli: 12000,
            quantityMilli: 1000,
            baseQuantityMilli: 9999,
            purchaseUnitCost: 12000,
            unitCost: 1000,
            lineGross: 12000,
            lineNet: 12000,
            lineTotal: 12000,
          },
        ],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_base_quantity" });

    // Tampered base unitCost
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-4",
        supplierName: "مورد",
        subTotal: 12000,
        total: 12000,
        lines: [
          {
            ...baseLine,
            unitFactorMilli: 12000,
            quantityMilli: 1000,
            baseQuantityMilli: 12000,
            purchaseUnitCost: 12000,
            unitCost: 12000,
            lineGross: 12000,
            lineNet: 12000,
            lineTotal: 12000,
          },
        ],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_unit_cost" });

    // Mismatched grand total != sum(line.lineTotal)
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-5",
        supplierName: "مورد",
        subTotal: 1000,
        total: 999,
        lines: [baseLine],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_total" });
  });

  it("authorizes owner/storekeeper with receiving.create and rejects cashier/inactive/disabled-module", () => {
    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: true,
        memberData: { roleId: "owner", status: "active", deletedAt: null },
        roleExists: false,
        enabledModules: ["core", "products", "inventory", "receiving"],
      })
    ).toEqual({ ok: true, roleId: "owner" });

    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: true,
        memberData: {
          roleId: "storekeeper",
          status: "active",
          deletedAt: null,
        },
        roleExists: true,
        roleData: {
          permissions: [PERMISSIONS.receivingCreate],
          deletedAt: null,
        },
        enabledModules: ["core", "products", "inventory", "receiving"],
      })
    ).toEqual({ ok: true, roleId: "storekeeper" });

    // Cashier lacks receiving.create -> rejected
    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: true,
        memberData: { roleId: "cashier", status: "active", deletedAt: null },
        roleExists: true,
        roleData: { permissions: [PERMISSIONS.posSell], deletedAt: null },
        enabledModules: ["core", "products", "inventory", "receiving", "pos"],
      })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });

    // Disabled receiving module -> rejected
    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: true,
        memberData: { roleId: "owner", status: "active", deletedAt: null },
        roleExists: false,
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });

    // Missing, suspended, deleted role, empty roleId -> rejected
    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: false,
        roleExists: false,
        enabledModules: ["core", "receiving"],
      })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });

    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: true,
        memberData: { roleId: "owner", status: "disabled", deletedAt: null },
        roleExists: false,
        enabledModules: ["core", "receiving"],
      })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });

    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: true,
        memberData: { roleId: "", status: "active", deletedAt: null },
        roleExists: false,
        enabledModules: ["core", "receiving"],
      })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });

    expect(
      authorizeReceivingActor({
        collection: "purchases",
        memberExists: true,
        memberData: { roleId: "storekeeper", status: "active", deletedAt: null },
        roleExists: true,
        roleData: {
          permissions: [PERMISSIONS.receivingCreate],
          deletedAt: 123,
        },
        enabledModules: ["core", "receiving"],
      })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });
  });
});
