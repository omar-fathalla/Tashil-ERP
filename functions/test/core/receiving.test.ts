import { describe, expect, it } from "vitest";
import { PERMISSIONS } from "../../src/core/permissions";
import {
  authorizeReceivingActor,
  computeBaseQuantityMilli,
  computeBaseUnitCost,
  computeNetBaseUnitCost,
  isReceivingDocumentCollection,
  validatePurchasePayload,
  validatePurchaseVoidPayload,
  validatePurchaseVoidTarget,
  validateReceivingDocumentPayload,
} from "../../src/core/receiving";
import {
  computeWeightedAverageCost,
  deriveMovementsForDocument,
} from "../../src/projector/registry";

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
    // Net base unit cost after discount: 3 x 10.00 - 1.00 = 29.00 / 3 = 9.67 (967)
    expect(computeNetBaseUnitCost(2900, 3000)).toBe(967);
    // Net base unit cost with carton discount: 360.00 / 24 base units = 15.00 (1500)
    expect(computeNetBaseUnitCost(36000, 24000)).toBe(1500);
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

    // Discounted exclusive-VAT purchase: 3 x 1000 - 100 = 2900 net -> unitCost 967,
    // 14% tax = 406, total = 3306.
    const discountedExclusiveLine = {
      ...baseLine,
      quantityMilli: 3000,
      baseQuantityMilli: 3000,
      purchaseUnitCost: 1000,
      unitCost: 967,
      lineDiscount: 100,
      vatRateBp: 1400,
      lineGross: 3000,
      lineNet: 2900,
      lineTax: 406,
      lineTotal: 3306,
    };
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-6",
        supplierName: "مورد",
        pricesIncludeVat: false,
        subTotal: 3000,
        discount: 100,
        tax: 406,
        total: 3306,
        lines: [discountedExclusiveLine],
      })
    ).toEqual({ ok: true, createdBy: MEMBER_ID });

    // Rejects gross unitCost (1000) when line has a discount (expected 967)
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-7",
        supplierName: "مورد",
        pricesIncludeVat: false,
        subTotal: 3000,
        discount: 100,
        tax: 406,
        total: 3306,
        lines: [{ ...discountedExclusiveLine, unitCost: 1000 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_unit_cost" });

    // Valid VAT-inclusive purchase (14% extracted from lineNet 2900 -> tax 356, total 2900)
    const inclusiveLine = {
      ...baseLine,
      quantityMilli: 3000,
      baseQuantityMilli: 3000,
      purchaseUnitCost: 1000,
      unitCost: 967,
      lineDiscount: 100,
      vatRateBp: 1400,
      lineGross: 3000,
      lineNet: 2900,
      lineTax: 356,
      lineTotal: 2900,
    };
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-8",
        supplierName: "مورد",
        pricesIncludeVat: true,
        subTotal: 3000,
        discount: 100,
        tax: 356,
        total: 2900,
        lines: [inclusiveLine],
      })
    ).toEqual({ ok: true, createdBy: MEMBER_ID });

    // Omitted pricesIncludeVat still infers valid inclusive/exclusive mode
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-8B",
        supplierName: "مورد",
        subTotal: 3000,
        discount: 100,
        tax: 356,
        total: 2900,
        lines: [inclusiveLine],
      })
    ).toEqual({ ok: true, createdBy: MEMBER_ID });

    // Rejects tampered lineGross
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-9",
        supplierName: "مورد",
        subTotal: 1500,
        total: 1500,
        lines: [{ ...baseLine, lineGross: 1500, lineNet: 1500, lineTotal: 1500 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_gross" });

    // Rejects tampered lineNet (does not equal lineGross - lineDiscount)
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-10",
        supplierName: "مورد",
        subTotal: 1000,
        discount: 100,
        total: 950,
        lines: [{ ...baseLine, lineDiscount: 100, lineNet: 950, lineTotal: 950 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_net" });

    // Rejects tampered lineTax (exclusive, inclusive, and omitted flag)
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-11",
        supplierName: "مورد",
        pricesIncludeVat: false,
        subTotal: 3000,
        discount: 100,
        tax: 999,
        total: 3899,
        lines: [{ ...discountedExclusiveLine, lineTax: 999, lineTotal: 3899 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_tax" });

    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-11B",
        supplierName: "مورد",
        pricesIncludeVat: true,
        subTotal: 3000,
        discount: 100,
        tax: 406,
        total: 2900,
        lines: [{ ...inclusiveLine, lineTax: 406 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_tax" });

    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-11C",
        supplierName: "مورد",
        subTotal: 3000,
        discount: 100,
        tax: 999,
        total: 3899,
        lines: [{ ...discountedExclusiveLine, lineTax: 999, lineTotal: 3899 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_tax" });

    // Rejects tampered lineTotal (exclusive, inclusive, and omitted flag)
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-12",
        supplierName: "مورد",
        pricesIncludeVat: false,
        subTotal: 3000,
        discount: 100,
        tax: 406,
        total: 2900,
        lines: [{ ...discountedExclusiveLine, lineTotal: 2900 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_total" });

    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-12B",
        supplierName: "مورد",
        pricesIncludeVat: true,
        subTotal: 3000,
        discount: 100,
        tax: 356,
        total: 3256,
        lines: [{ ...inclusiveLine, lineTotal: 3256 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_total" });

    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-12C",
        supplierName: "مورد",
        subTotal: 3000,
        discount: 100,
        tax: 406,
        total: 2900,
        lines: [{ ...discountedExclusiveLine, lineTotal: 2900 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_line_total" });

    // Rejects mismatched header subTotal, discount, and tax
    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-13",
        supplierName: "مورد",
        pricesIncludeVat: false,
        subTotal: 2999,
        discount: 100,
        tax: 406,
        total: 3306,
        lines: [discountedExclusiveLine],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_subtotal" });

    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-14",
        supplierName: "مورد",
        pricesIncludeVat: false,
        subTotal: 3000,
        discount: 50,
        tax: 406,
        total: 3306,
        lines: [discountedExclusiveLine],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_discount" });

    expect(
      validatePurchasePayload({
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        purchaseNo: "PUR-15",
        supplierName: "مورد",
        pricesIncludeVat: false,
        subTotal: 3000,
        discount: 100,
        tax: 400,
        total: 3306,
        lines: [discountedExclusiveLine],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_tax" });
  });

  it("marks explicit unitCost=0 vs omitted unitCost on derived PURCHASE movements", () => {
    const explicitZero = deriveMovementsForDocument({
      companyId: "01JABCDEF00000000000000099",
      collection: "purchases",
      docId: "01JABCDEF00000000000000098",
      deviceId: "01JABCDEF00000000000000097",
      deviceSeq: 1,
      occurredAtMs: 1765792800000,
      businessDay: "20261215",
      data: {
        branchId: BRANCH_ID,
        createdBy: MEMBER_ID,
        lines: [
          { lineNo: 1, productId: PROD_ID, quantityMilli: 1000, unitCost: 0 },
          { lineNo: 2, productId: PROD_ID, quantityMilli: 1000 },
        ],
      },
    });
    expect(explicitZero).toHaveLength(2);
    expect(explicitZero[0]?.hasExplicitUnitCost).toBe(true);
    expect(explicitZero[0]?.unitCost).toBe(0);
    expect(explicitZero[1]?.hasExplicitUnitCost).toBe(false);
    expect(explicitZero[1]?.unitCost).toBe(0);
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

  it("validates purchaseVoids payloads, target matching, uniqueness lock, and receiving.void authorization (TAS2-20)", () => {
    const PURCHASE_ID = "01JABCDEF00000000000000010";
    const VOID_ID_1 = "01JABCDEF00000000000000011";
    const VOID_ID_2 = "01JABCDEF00000000000000012";

    expect(isReceivingDocumentCollection("purchaseVoids")).toBe(true);

    const validVoidLine = {
      lineNo: 1,
      productId: PROD_ID,
      productName: "لبن جهينة",
      productUnitId: CARTON_UNIT_ID,
      unitName: "كرتونة 12",
      unitFactorMilli: 12000,
      quantityMilli: 1000,
      baseQuantityMilli: 12000,
      unitCost: 1600,
      lineTotal: 19200,
      trackStock: true,
    };
    const validVoidPayload = {
      purchaseId: PURCHASE_ID,
      purchaseNo: "PUR-D1-00001",
      branchId: BRANCH_ID,
      createdBy: MEMBER_ID,
      supplierId: SUPPLIER_ID,
      supplierName: "شركة الألبان المتحدة",
      reason: "خطأ في تسعير فاتورة المورد",
      total: 19200,
      lines: [validVoidLine],
    };

    expect(
      validateReceivingDocumentPayload("purchaseVoids", validVoidPayload)
    ).toEqual({ ok: true, createdBy: MEMBER_ID, purchaseId: PURCHASE_ID });
    expect(
      validateReceivingDocumentPayload("purchases", { branchId: BRANCH_ID })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });

    // Missing/invalid createdBy
    expect(validatePurchaseVoidPayload({ purchaseId: PURCHASE_ID })).toEqual({
      ok: false,
      reason: "receiving_document_forbidden",
    });

    // Malformed payload (empty reason)
    expect(
      validatePurchaseVoidPayload({ ...validVoidPayload, reason: "   " })
    ).toEqual({ ok: false, reason: "invalid_purchase_void_payload" });

    // Duplicate lineNo
    expect(
      validatePurchaseVoidPayload({
        ...validVoidPayload,
        total: 38400,
        lines: [validVoidLine, { ...validVoidLine }],
      })
    ).toEqual({ ok: false, reason: "duplicate_purchase_void_line_no" });

    // Tampered baseQuantityMilli
    expect(
      validatePurchaseVoidPayload({
        ...validVoidPayload,
        lines: [{ ...validVoidLine, baseQuantityMilli: 9999 }],
      })
    ).toEqual({ ok: false, reason: "invalid_purchase_void_base_quantity" });

    // Mismatched total
    expect(
      validatePurchaseVoidPayload({ ...validVoidPayload, total: 100 })
    ).toEqual({ ok: false, reason: "invalid_purchase_void_total" });

    // Target validation against original purchase & lock doc
    const originalPurchase = {
      branchId: BRANCH_ID,
      total: 19200,
      lines: [validVoidLine],
    };
    expect(
      validatePurchaseVoidTarget({
        purchaseExists: true,
        purchaseData: originalPurchase,
        voidLockExists: false,
        voidDocId: VOID_ID_1,
        branchId: BRANCH_ID,
        voidPayload: validVoidPayload,
      })
    ).toEqual({ ok: true });

    // Purchase not found
    expect(
      validatePurchaseVoidTarget({
        purchaseExists: false,
        voidLockExists: false,
        voidDocId: VOID_ID_1,
        branchId: BRANCH_ID,
        voidPayload: validVoidPayload,
      })
    ).toEqual({ ok: false, reason: "purchase_not_found" });

    // Branch mismatch
    expect(
      validatePurchaseVoidTarget({
        purchaseExists: true,
        purchaseData: {
          ...originalPurchase,
          branchId: "01JABCDEF00000000000000099",
        },
        voidLockExists: false,
        voidDocId: VOID_ID_1,
        branchId: BRANCH_ID,
        voidPayload: validVoidPayload,
      })
    ).toEqual({ ok: false, reason: "purchase_branch_mismatch" });

    // Second void of same purchase rejected
    expect(
      validatePurchaseVoidTarget({
        purchaseExists: true,
        purchaseData: originalPurchase,
        voidLockExists: true,
        voidLockData: { voidId: VOID_ID_1 },
        voidDocId: VOID_ID_2,
        branchId: BRANCH_ID,
        voidPayload: validVoidPayload,
      })
    ).toEqual({ ok: false, reason: "purchase_already_voided" });

    // Tampered lines count / total / product / qty / lineNo mismatch rejected
    expect(
      validatePurchaseVoidTarget({
        purchaseExists: true,
        purchaseData: { ...originalPurchase, total: 1000 },
        voidLockExists: false,
        voidDocId: VOID_ID_1,
        branchId: BRANCH_ID,
        voidPayload: validVoidPayload,
      })
    ).toEqual({ ok: false, reason: "purchase_void_lines_mismatch" });

    expect(
      validatePurchaseVoidTarget({
        purchaseExists: true,
        purchaseData: {
          ...originalPurchase,
          lines: [{ ...validVoidLine, lineNo: 2 }],
        },
        voidLockExists: false,
        voidDocId: VOID_ID_1,
        branchId: BRANCH_ID,
        voidPayload: validVoidPayload,
      })
    ).toEqual({ ok: false, reason: "purchase_void_lines_mismatch" });

    expect(
      validatePurchaseVoidTarget({
        purchaseExists: true,
        purchaseData: {
          ...originalPurchase,
          lines: [{ ...validVoidLine, baseQuantityMilli: 6000 }],
        },
        voidLockExists: false,
        voidDocId: VOID_ID_1,
        branchId: BRANCH_ID,
        voidPayload: validVoidPayload,
      })
    ).toEqual({ ok: false, reason: "purchase_void_lines_mismatch" });

    // Manager with receiving.void allowed; storekeeper (only receiving.create) blocked
    expect(
      authorizeReceivingActor({
        collection: "purchaseVoids",
        memberExists: true,
        memberData: { roleId: "manager", status: "active", deletedAt: null },
        roleExists: true,
        roleData: {
          permissions: [PERMISSIONS.receivingVoid],
          deletedAt: null,
        },
        enabledModules: ["core", "receiving"],
      })
    ).toEqual({ ok: true, roleId: "manager" });

    expect(
      authorizeReceivingActor({
        collection: "purchaseVoids",
        memberExists: true,
        memberData: { roleId: "storekeeper", status: "active", deletedAt: null },
        roleExists: true,
        roleData: {
          permissions: [PERMISSIONS.receivingView, PERMISSIONS.receivingCreate],
          deletedAt: null,
        },
        enabledModules: ["core", "receiving"],
      })
    ).toEqual({ ok: false, reason: "receiving_document_forbidden" });
  });
});
