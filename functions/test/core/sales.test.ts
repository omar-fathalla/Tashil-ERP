import { describe, expect, it } from "vitest";
import { ALL_MODULE_IDS } from "../../src/core/modules";
import { SYSTEM_ROLES } from "../../src/core/permissions";
import {
  authorizeSaleActor,
  authorizeSaleReturnActor,
  computeDiscountBp,
  computeExpectedSaleReturnLineAmounts,
  detectCatalogPriceOverride,
  extractScalePriceBarcodeConfig,
  formatExpectedSaleInvoiceNo,
  formatExpectedSaleReturnNo,
  isPosDocumentCollection,
  parseScalePriceBarcode,
  validatePosDocumentPayload,
  validateSaleReturnTarget,
  validateScalePriceCatalogLines,
} from "../../src/core/sales";
import { computeDocumentFlags } from "../../src/core/syncPushLogic";

const BRANCH_ID = "01J0000000BRANCH0000000001";
const OTHER_BRANCH_ID = "01J0000000BRANCH0000000002";
const OWNER_ID = "01J0000000MEMBER0000000001";
const CASHIER_ID = "01J0000000MEMBER0000000003";
const PROD_ID = "01J0000000PR0DVCT000000001";
const SALE_ID = "01J0000000SA1E000000000001";
const RET_ID = "01J0000000SRET000000000001";
const CASH_CUST = "00000000000000000000000000";
const CUST_ID = "01J0000000CVST0MR000000001";

const cashierRole = SYSTEM_ROLES.find((r) => r.id === "cashier")!;
const managerRole = SYSTEM_ROLES.find((r) => r.id === "manager")!;

function makeSalePayload(overrides?: Record<string, unknown>) {
  return {
    id: SALE_ID,
    invoiceNo: "POS1-20261216-0001",
    branchId: BRANCH_ID,
    businessDay: "20261216",
    createdBy: CASHIER_ID,
    cashierMemberId: CASHIER_ID,
    customerId: CASH_CUST,
    customerName: "عميل نقدي",
    pricesIncludeVat: true,
    subTotal: 11400,
    discount: 0,
    invoiceDiscount: 0,
    tax: 1400,
    total: 11400,
    paidTotal: 12000,
    changeDue: 600,
    items: [
      {
        lineNo: 1,
        productId: PROD_ID,
        productName: "لبن 1 لتر",
        unitName: "قطعة",
        unitFactorMilli: 1000,
        quantityMilli: 1000,
        baseQuantityMilli: 1000,
        unitPrice: 11400,
        unitCost: 8000,
        costPrice: 8000,
        priceOverridden: false,
        lineDiscount: 0,
        vatRateBp: 1400,
        lineGross: 11400,
        lineNet: 11400,
        lineTax: 1400,
        lineTotal: 11400,
        trackStock: true,
      },
    ],
    payments: [{ lineNo: 1, method: "cash", amount: 12000 }],
    ...overrides,
  };
}

describe("POS sales & saleReturns core validation/authz (TAS2-21)", () => {
  it("recognizes POS collections and computes ceiling discount basis points", () => {
    expect(isPosDocumentCollection("sales")).toBe(true);
    expect(isPosDocumentCollection("saleReturns")).toBe(true);
    expect(isPosDocumentCollection("purchases")).toBe(false);

    expect(computeDiscountBp(10000, 0)).toBe(0);
    expect(computeDiscountBp(10000, 1)).toBe(1);
    expect(computeDiscountBp(10000, 1000)).toBe(1000);
    expect(computeDiscountBp(10000, 15000)).toBe(10000);
    expect(computeDiscountBp(0, 100)).toBe(10000);
  });

  it("validates canonical sale payloads and rejects mismatched math or credit on cash customer", () => {
    const ok = validatePosDocumentPayload("sales", makeSalePayload(), {
      expectedInvoicePrefix: "POS1",
      deviceSeq: 1,
    });
    expect(ok).toMatchObject({
      ok: true,
      collection: "sales",
      createdBy: CASHIER_ID,
      approvedBy: null,
      hasDiscount: false,
      discountBp: 0,
      hasPriceOverride: false,
      hasCreditPayment: false,
    });

    // Wrong device prefix or seq fails invoiceNo check
    expect(
      validatePosDocumentPayload("sales", makeSalePayload(), {
        expectedInvoicePrefix: "D9",
        deviceSeq: 1,
      })
    ).toEqual({ ok: false, reason: "sale_invoice_no_mismatch" });
    expect(formatExpectedSaleInvoiceNo("d9", "20261216", 7)).toBe(
      "D9-20261216-0007"
    );
    expect(formatExpectedSaleReturnNo("d9", "20261216", 8)).toBe(
      "D9-20261216-R-0008"
    );

    // Tampered tax fails
    expect(
      validatePosDocumentPayload("sales", makeSalePayload({ tax: 1399 }))
    ).toEqual({ ok: false, reason: "sale_tax_mismatch" });

    // Non-cash overpayment fails
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          payments: [{ lineNo: 1, method: "card", amount: 12000 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_change_exceeds_cash" });

    // Credit payment on cash customer fails
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          paidTotal: 11400,
          changeDue: 0,
          payments: [{ lineNo: 1, method: "credit", amount: 11400 }],
        })
      )
    ).toEqual({ ok: false, reason: "credit_sale_requires_customer" });

    // Credit payment on real customer succeeds validation
    const creditOk = validatePosDocumentPayload(
      "sales",
      makeSalePayload({
        customerId: CUST_ID,
        customerName: "شركة النور",
        paidTotal: 11400,
        changeDue: 0,
        payments: [{ lineNo: 1, method: "credit", amount: 11400 }],
      })
    );
    expect(creditOk.ok).toBe(true);
    if (creditOk.ok && creditOk.collection === "sales") {
      expect(creditOk.hasCreditPayment).toBe(true);
    }
  });

  it("enforces cashier restrictions and manager override on server", () => {
    const cashierActor = {
      memberExists: true,
      memberData: { status: "active", roleId: "cashier", branchIds: [BRANCH_ID] },
      roleExists: true,
      roleData: {
        permissions: [...cashierRole.permissions],
        maxDiscountBp: cashierRole.maxDiscountBp,
      },
    };
    const managerActor = {
      memberExists: true,
      memberData: { status: "active", roleId: "manager", branchIds: [BRANCH_ID] },
      roleExists: true,
      roleData: {
        permissions: [...managerRole.permissions],
        maxDiscountBp: managerRole.maxDiscountBp,
      },
    };

    // Cashier allowed plain sale
    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: cashierActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: false,
        discountBp: 0,
        hasPriceOverride: false,
        hasCreditPayment: false,
      })
    ).toEqual({ ok: true });

    // Cashier blocked on discount, price override, credit, void, refund
    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: cashierActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: true,
        discountBp: 500,
        hasPriceOverride: false,
        hasCreditPayment: false,
      })
    ).toEqual({ ok: false, reason: "pos_discount_forbidden" });

    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: cashierActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: false,
        discountBp: 0,
        hasPriceOverride: true,
        hasCreditPayment: false,
      })
    ).toEqual({ ok: false, reason: "pos_price_override_forbidden" });

    expect(
      authorizeSaleReturnActor({
        branchId: BRANCH_ID,
        kind: "void",
        actor: cashierActor,
        enabledModules: ALL_MODULE_IDS,
      })
    ).toEqual({ ok: false, reason: "pos_cancel_forbidden" });

    expect(
      authorizeSaleReturnActor({
        branchId: BRANCH_ID,
        kind: "return",
        actor: cashierActor,
        enabledModules: ALL_MODULE_IDS,
      })
    ).toEqual({ ok: false, reason: "pos_refund_forbidden" });

    // Cashier WITH manager approver allowed on discount, override, void, refund
    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: cashierActor,
        approver: managerActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: true,
        discountBp: 500,
        hasPriceOverride: true,
        hasCreditPayment: false,
      })
    ).toEqual({ ok: true });

    expect(
      authorizeSaleReturnActor({
        branchId: BRANCH_ID,
        kind: "void",
        actor: cashierActor,
        approver: managerActor,
        enabledModules: ALL_MODULE_IDS,
      })
    ).toEqual({ ok: true });

    // Wrong branch blocked
    expect(
      authorizeSaleActor({
        branchId: OTHER_BRANCH_ID,
        actor: cashierActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: false,
        discountBp: 0,
        hasPriceOverride: false,
        hasCreditPayment: false,
      })
    ).toEqual({ ok: false, reason: "actor_branch_forbidden" });
  });

  it("validates sale void target, double-void lock, and 1+1+1 cumulative partial returns", () => {
    const saleData = makeSalePayload({
      pricesIncludeVat: false,
      subTotal: 201,
      discount: 1,
      invoiceDiscount: 0,
      tax: 28,
      total: 228,
      paidTotal: 228,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: PROD_ID,
          productName: "صنف تقريب",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 3000,
          baseQuantityMilli: 3000,
          unitPrice: 67,
          unitCost: 50,
          costPrice: 50,
          priceOverridden: false,
          lineDiscount: 1,
          vatRateBp: 1400,
          lineGross: 201,
          lineNet: 200,
          lineTax: 28,
          lineTotal: 228,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 228 }],
    });

    const voidPayload = {
      returnNo: "POS1-20261216-R-0002",
      saleId: SALE_ID,
      invoiceNo: "POS1-20261216-0001",
      branchId: BRANCH_ID,
      businessDay: "20261216",
      createdBy: OWNER_ID,
      kind: "void",
      restock: true,
      customerName: "عميل نقدي",
      pricesIncludeVat: false,
      reason: "إلغاء فاتورة",
      refundMethod: "cash",
      refunds: [{ lineNo: 1, method: "cash", amount: 228 }],
      subTotal: 200,
      tax: 28,
      total: 228,
      items: [
        {
          lineNo: 1,
          saleLineNo: 1,
          productId: PROD_ID,
          productName: "صنف تقريب",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 3000,
          baseQuantityMilli: 3000,
          unitPrice: 67,
          unitCost: 50,
          vatRateBp: 1400,
          lineNet: 200,
          lineTax: 28,
          lineTotal: 228,
          trackStock: true,
          restock: true,
        },
      ],
    };

    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: voidPayload,
      })
    ).toEqual({ ok: true, kind: "void" });

    // Second void blocked
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData,
        voidLockExists: true,
        voidLockData: { voidId: "01J00000000THER0V01D000001" },
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: voidPayload,
      })
    ).toEqual({ ok: false, reason: "sale_already_voided" });

    // 1+1+1 partial return pro-rata: 67/9 -> 67/9 -> 66/10 = 200/28
    expect(
      computeExpectedSaleReturnLineAmounts({
        origBaseQty: 3000,
        origLineNet: 200,
        origLineTax: 28,
        origVatRateBp: 1400,
        pricesIncludeVat: false,
        prevReturnedQty: 0,
        prevReturnedNet: 0,
        prevReturnedTax: 0,
        returnBaseQty: 1000,
      })
    ).toEqual({ lineNet: 67, lineTax: 9 });

    expect(
      computeExpectedSaleReturnLineAmounts({
        origBaseQty: 3000,
        origLineNet: 200,
        origLineTax: 28,
        origVatRateBp: 1400,
        pricesIncludeVat: false,
        prevReturnedQty: 2000,
        prevReturnedNet: 134,
        prevReturnedTax: 18,
        returnBaseQty: 1000,
      })
    ).toEqual({ lineNet: 66, lineTax: 10 });
  });

  it("detects price_below_cost accurately for carton/pack sales via unitFactorMilli", () => {
    const nowMs = Date.now();
    // Carton of 12 (unitCost = 1000/base => carton cost 12000), sold at 11000 -> below cost!
    const belowCostFlags = computeDocumentFlags({
      docId: SALE_ID,
      deviceTimeMs: nowMs,
      serverNowMs: nowMs,
      deviceRevokedAtMs: null,
      duplicateNumber: false,
      payload: {
        items: [{ unitPrice: 11000, unitCost: 1000, unitFactorMilli: 12000 }],
      },
    });
    expect(belowCostFlags).toContain("price_below_cost");

    // Sold at 12500 (>= 12000) -> NOT below cost!
    const okFlags = computeDocumentFlags({
      docId: SALE_ID,
      deviceTimeMs: nowMs,
      serverNowMs: nowMs,
      deviceRevokedAtMs: null,
      duplicateNumber: false,
      payload: {
        items: [{ unitPrice: 12500, unitCost: 1000, unitFactorMilli: 12000 }],
      },
    });
    expect(okFlags).not.toContain("price_below_cost");
  });

  it("covers sale & saleReturns payload validation, approver edge cases, and partial return target guards", () => {
    // Sales validation error branches
    expect(validatePosDocumentPayload("sales", {})).toEqual({
      ok: false,
      reason: "invalid_sale_payload",
    });
    expect(
      validatePosDocumentPayload("sales", makeSalePayload({ invoiceNo: "A/B" }))
    ).toEqual({ ok: false, reason: "invalid_invoice_no" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({ cashierMemberId: OWNER_ID })
      )
    ).toEqual({ ok: false, reason: "sale_cashier_mismatch" });

    const baseItem = makeSalePayload().items[0]!;
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({ items: [baseItem, baseItem] })
      )
    ).toEqual({ ok: false, reason: "duplicate_sale_line_no" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          items: [{ ...baseItem, baseQuantityMilli: 999 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_base_qty_mismatch" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          items: [{ ...baseItem, lineDiscount: 12000 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_line_discount_exceeds_gross" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          items: [{ ...baseItem, lineGross: 11399 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_line_gross_mismatch" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          items: [{ ...baseItem, lineNet: 11399 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_line_net_mismatch" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          items: [{ ...baseItem, lineTax: 1399 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_line_tax_mismatch" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          items: [{ ...baseItem, lineTotal: 11399 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_line_total_mismatch" });
    expect(
      validatePosDocumentPayload("sales", makeSalePayload({ subTotal: 11399 }))
    ).toEqual({ ok: false, reason: "sale_subtotal_mismatch" });
    expect(
      validatePosDocumentPayload("sales", makeSalePayload({ discount: 10 }))
    ).toEqual({ ok: false, reason: "sale_discount_mismatch" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({ invoiceDiscount: 10 })
      )
    ).toEqual({ ok: false, reason: "sale_invoice_discount_mismatch" });
    expect(
      validatePosDocumentPayload("sales", makeSalePayload({ total: 11399 }))
    ).toEqual({ ok: false, reason: "sale_total_mismatch" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          payments: [
            { lineNo: 1, method: "cash", amount: 6000 },
            { lineNo: 1, method: "cash", amount: 6000 },
          ],
        })
      )
    ).toEqual({ ok: false, reason: "duplicate_payment_line_no" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          payments: [
            { lineNo: 1, method: "cash", amount: 12000 },
            { lineNo: 2, method: "card", amount: 0 },
          ],
        })
      )
    ).toEqual({ ok: false, reason: "zero_payment_amount" });
    expect(
      validatePosDocumentPayload("sales", makeSalePayload({ paidTotal: 11400 }))
    ).toEqual({ ok: false, reason: "sale_paid_total_mismatch" });
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          paidTotal: 11000,
          changeDue: 0,
          payments: [{ lineNo: 1, method: "cash", amount: 11000 }],
        })
      )
    ).toEqual({ ok: false, reason: "sale_insufficient_payment" });
    expect(
      validatePosDocumentPayload("sales", makeSalePayload({ changeDue: 500 }))
    ).toEqual({ ok: false, reason: "sale_change_due_mismatch" });

    // saleReturns payload validation branches
    const validReturn = {
      returnNo: "POS1-20261216-R-0002",
      saleId: SALE_ID,
      invoiceNo: "POS1-20261216-0001",
      branchId: BRANCH_ID,
      businessDay: "20261216",
      createdBy: OWNER_ID,
      kind: "return",
      restock: true,
      customerName: "عميل نقدي",
      pricesIncludeVat: false,
      reason: "مرتجع جزئي",
      refundMethod: "cash",
      refunds: [{ lineNo: 1, method: "cash", amount: 76 }],
      subTotal: 67,
      tax: 9,
      total: 76,
      items: [
        {
          lineNo: 1,
          saleLineNo: 1,
          productId: PROD_ID,
          productName: "صنف تقريب",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 67,
          unitCost: 50,
          vatRateBp: 1400,
          lineNet: 67,
          lineTax: 9,
          lineTotal: 76,
          trackStock: true,
          restock: true,
        },
      ],
    };
    expect(validatePosDocumentPayload("saleReturns", validReturn)).toEqual({
      ok: true,
      collection: "saleReturns",
      createdBy: OWNER_ID,
      approvedBy: null,
      saleId: SALE_ID,
      kind: "return",
    });
    expect(validatePosDocumentPayload("saleReturns", {})).toEqual({
      ok: false,
      reason: "invalid_sale_return_payload",
    });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        returnNo: "A/B",
      })
    ).toEqual({ ok: false, reason: "invalid_return_no" });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        items: [validReturn.items[0]!, validReturn.items[0]!],
      })
    ).toEqual({ ok: false, reason: "duplicate_sale_return_line_no" });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        items: [
          validReturn.items[0]!,
          { ...validReturn.items[0]!, lineNo: 2 },
        ],
      })
    ).toEqual({ ok: false, reason: "duplicate_sale_return_target_line" });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        items: [{ ...validReturn.items[0]!, baseQuantityMilli: 500 }],
      })
    ).toEqual({ ok: false, reason: "sale_return_base_qty_mismatch" });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        items: [{ ...validReturn.items[0]!, vatRateBp: 0, lineTax: 1 }],
      })
    ).toEqual({ ok: false, reason: "sale_return_line_tax_mismatch" });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        pricesIncludeVat: true,
        items: [{ ...validReturn.items[0]!, lineNet: 5, lineTax: 6, lineTotal: 5 }],
      })
    ).toEqual({ ok: false, reason: "sale_return_line_tax_mismatch" });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        items: [{ ...validReturn.items[0]!, lineTotal: 999 }],
      })
    ).toEqual({ ok: false, reason: "sale_return_line_total_mismatch" });
    expect(
      validatePosDocumentPayload("saleReturns", {
        ...validReturn,
        subTotal: 66,
      })
    ).toEqual({ ok: false, reason: "sale_return_subtotal_mismatch" });
    expect(
      validatePosDocumentPayload("saleReturns", { ...validReturn, tax: 8 })
    ).toEqual({ ok: false, reason: "sale_return_tax_mismatch" });
    expect(
      validatePosDocumentPayload("saleReturns", { ...validReturn, total: 75 })
    ).toEqual({ ok: false, reason: "sale_return_total_mismatch" });

    // Partial return target validation (1 + 1 + 1 exact remainder + rejection cases)
    const saleData = makeSalePayload({
      pricesIncludeVat: false,
      subTotal: 201,
      discount: 1,
      invoiceDiscount: 0,
      tax: 28,
      total: 228,
      paidTotal: 228,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: PROD_ID,
          productName: "صنف تقريب",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 3000,
          baseQuantityMilli: 3000,
          unitPrice: 67,
          unitCost: 50,
          costPrice: 50,
          priceOverridden: false,
          lineDiscount: 1,
          vatRateBp: 1400,
          lineGross: 201,
          lineNet: 200,
          lineTax: 28,
          lineTotal: 228,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 228 }],
    });

    const step1 = validateSaleReturnTarget({
      saleExists: true,
      saleData,
      voidLockExists: false,
      voidLockData: undefined,
      returnProgressExists: false,
      returnProgressData: undefined,
      returnDocId: RET_ID,
      branchId: BRANCH_ID,
      returnPayload: validReturn,
    });
    expect(step1).toEqual({
      ok: true,
      kind: "return",
      nextReturnedByLineNo: { "1": 1000 },
      nextReturnedNetByLineNo: { "1": 67 },
      nextReturnedTaxByLineNo: { "1": 9 },
      nextReturnedRefundsByMethod: { cash: 76 },
      nextReturnIds: [RET_ID],
    });

    // Reject partial return trying to refund cash against a card-paid sale
    const cardSaleData = {
      ...saleData,
      payments: [{ lineNo: 1, method: "card", amount: 228 }],
    };
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData: cardSaleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: validReturn,
      })
    ).toEqual({ ok: false, reason: "sale_return_refund_split_mismatch" });

    // Accept partial return refunding against card when original sale was card
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData: cardSaleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: {
          ...validReturn,
          refundMethod: "card",
          refunds: [{ lineNo: 1, method: "card", amount: 76 }],
        },
      })
    ).toMatchObject({
      ok: true,
      kind: "return",
      nextReturnedRefundsByMethod: { card: 76 },
    });

    // Reject 3rd return with 67/9 instead of exact remainder 66/10
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: true,
        returnProgressData: {
          returnedByLineNo: { "1": 2000 },
          returnedNetByLineNo: { "1": 134 },
          returnedTaxByLineNo: { "1": 18 },
          returnIds: [RET_ID],
        },
        returnDocId: "01J0000000SRET000000000003",
        branchId: BRANCH_ID,
        returnPayload: validReturn,
      })
    ).toEqual({ ok: false, reason: "sale_return_line_net_mismatch" });

    // Accept exact remainder 66/10 = 76
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: true,
        returnProgressData: {
          returnedByLineNo: { "1": 2000 },
          returnedNetByLineNo: { "1": 134 },
          returnedTaxByLineNo: { "1": 18 },
          returnIds: [RET_ID],
        },
        returnDocId: "01J0000000SRET000000000003",
        branchId: BRANCH_ID,
        returnPayload: {
          ...validReturn,
          subTotal: 66,
          tax: 10,
          total: 76,
          items: [
            {
              ...validReturn.items[0]!,
              lineNet: 66,
              lineTax: 10,
              lineTotal: 76,
            },
          ],
        },
      })
    ).toMatchObject({
      ok: true,
      kind: "return",
      nextReturnedByLineNo: { "1": 3000 },
      nextReturnedNetByLineNo: { "1": 200 },
      nextReturnedTaxByLineNo: { "1": 28 },
    });

    // Over-return qty exceeded, voided sale, missing sale, wrong branch, vat mismatch
    expect(
      validateSaleReturnTarget({
        saleExists: false,
        saleData: undefined,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: validReturn,
      })
    ).toEqual({ ok: false, reason: "target_sale_not_found" });
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: OTHER_BRANCH_ID,
        returnPayload: validReturn,
      })
    ).toEqual({ ok: false, reason: "target_sale_branch_mismatch" });
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData,
        voidLockExists: true,
        voidLockData: { voidId: "01J00000000THER0V01D000001" },
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: validReturn,
      })
    ).toEqual({ ok: false, reason: "sale_already_voided" });
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: true,
        returnProgressData: { returnedByLineNo: { "1": 2500 } },
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: validReturn,
      })
    ).toEqual({ ok: false, reason: "sale_return_qty_exceeded" });

    // Actor edge cases (inactive, deleted role, owner shortcut, inactive approver, credit)
    const inactiveActor = {
      memberExists: true,
      memberData: { status: "disabled", roleId: "cashier", branchIds: [] },
      roleExists: false,
      roleData: undefined,
    };
    const ownerActor = {
      memberExists: true,
      memberData: { status: "active", roleId: "owner", branchIds: [] },
      roleExists: false,
      roleData: undefined,
    };
    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: {
          memberExists: false,
          memberData: undefined,
          roleExists: false,
          roleData: undefined,
        },
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: false,
        discountBp: 0,
        hasPriceOverride: false,
        hasCreditPayment: false,
      })
    ).toEqual({ ok: false, reason: "actor_not_found" });
    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: inactiveActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: false,
        discountBp: 0,
        hasPriceOverride: false,
        hasCreditPayment: false,
      })
    ).toEqual({ ok: false, reason: "actor_inactive" });
    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: ownerActor,
        approver: inactiveActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: true,
        discountBp: 1000,
        hasPriceOverride: true,
        hasCreditPayment: true,
      })
    ).toEqual({ ok: false, reason: "approver_actor_inactive" });
    expect(
      authorizeSaleActor({
        branchId: BRANCH_ID,
        actor: ownerActor,
        enabledModules: ALL_MODULE_IDS,
        hasDiscount: true,
        discountBp: 1000,
        hasPriceOverride: true,
        hasCreditPayment: true,
      })
    ).toEqual({ ok: true });
    expect(
      authorizeSaleReturnActor({
        branchId: BRANCH_ID,
        kind: "void",
        actor: ownerActor,
        approver: inactiveActor,
        enabledModules: ALL_MODULE_IDS,
      })
    ).toEqual({ ok: false, reason: "approver_actor_inactive" });

    // Split-payment void refunds validation & catalog price override detection
    const splitSaleData = makeSalePayload({
      total: 10000,
      subTotal: 10000,
      tax: 0,
      paidTotal: 11000,
      changeDue: 1000,
      items: [{ ...baseItem, unitPrice: 10000, vatRateBp: 0, lineGross: 10000, lineNet: 10000, lineTax: 0, lineTotal: 10000 }],
      payments: [
        { lineNo: 1, method: "card", amount: 6000 },
        { lineNo: 2, method: "cash", amount: 5000 },
      ],
    });
    const splitVoidBase = {
      returnNo: "POS1-20261216-R-0002",
      saleId: SALE_ID,
      invoiceNo: "POS1-20261216-0001",
      branchId: BRANCH_ID,
      businessDay: "20261216",
      createdBy: OWNER_ID,
      kind: "void",
      restock: true,
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      reason: "إلغاء مقسم",
      refundMethod: "card",
      subTotal: 10000,
      tax: 0,
      total: 10000,
      items: [
        {
          lineNo: 1,
          saleLineNo: 1,
          productId: PROD_ID,
          productName: "لبن 1 لتر",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 10000,
          unitCost: 8000,
          vatRateBp: 0,
          lineNet: 10000,
          lineTax: 0,
          lineTotal: 10000,
          trackStock: true,
          restock: true,
        },
      ],
    };
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData: splitSaleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: {
          ...splitVoidBase,
          refunds: [{ lineNo: 1, method: "card", amount: 10000 }],
        },
      })
    ).toEqual({ ok: false, reason: "sale_void_refund_split_mismatch" });
    expect(
      validateSaleReturnTarget({
        saleExists: true,
        saleData: splitSaleData,
        voidLockExists: false,
        voidLockData: undefined,
        returnProgressExists: false,
        returnProgressData: undefined,
        returnDocId: RET_ID,
        branchId: BRANCH_ID,
        returnPayload: {
          ...splitVoidBase,
          refunds: [
            { lineNo: 1, method: "card", amount: 6000 },
            { lineNo: 2, method: "cash", amount: 4000 },
          ],
        },
      })
    ).toEqual({ ok: true, kind: "void" });

    // Catalog price override detection catches forged priceOverridden: false
    const unitId = "01J0000000PR0DVN1T00000001";
    const prodMap = new Map<string, Record<string, unknown>>([
      [
        PROD_ID,
        {
          sellingPrice: 1500,
          deletedAt: null,
          units: [{ id: unitId, factorMilli: 12000, sellingPrice: 17000 }],
        },
      ],
    ]);
    expect(
      detectCatalogPriceOverride({
        items: [
          {
            productId: PROD_ID,
            productUnitId: null,
            unitFactorMilli: 1000,
            unitPrice: 1400,
            priceOverridden: false,
          },
        ],
        productsById: prodMap,
        branchBasePrices: new Map(),
        branchUnitPrices: new Map(),
      })
    ).toBe(true);
    expect(
      detectCatalogPriceOverride({
        items: [
          {
            productId: PROD_ID,
            productUnitId: unitId,
            unitFactorMilli: 12000,
            unitPrice: 16500,
            priceOverridden: false,
          },
        ],
        productsById: prodMap,
        branchBasePrices: new Map(),
        branchUnitPrices: new Map([[`${PROD_ID}:${unitId}`, 16500]]),
      })
    ).toBe(false);
    expect(
      detectCatalogPriceOverride({
        items: [
          {
            productId: PROD_ID,
            productUnitId: unitId,
            unitFactorMilli: 12000,
            unitPrice: 16000,
            priceOverridden: false,
          },
        ],
        productsById: prodMap,
        branchBasePrices: new Map(),
        branchUnitPrices: new Map([[`${PROD_ID}:${unitId}`, 16500]]),
      })
    ).toBe(true);
  });

  it("allows cashier scale-price barcode sales at exact label price without pos.price_override and rejects tampered labels", () => {
    const cfg = extractScalePriceBarcodeConfig({
      settings: {
        scaleBarcode: {
          prefixes: ["20", "21"],
          itemDigits: 5,
          valueType: "price",
          valueDigits: 5,
          valueDecimals: 2,
          validateCheckDigit: false,
        },
      },
    });
    expect(parseScalePriceBarcode("2012345100011", cfg)).toEqual({
      rawBarcode: "2012345100011",
      lookupBarcode: "2012345",
      pricePiastres: 10001,
    });
    expect(parseScalePriceBarcode("6221112223334", cfg)).toBeNull();
    expect(extractScalePriceBarcodeConfig(undefined).prefixes).toEqual([
      "20",
      "21",
    ]);

    // Cashier (no pos.price_override) sells 100.01 EGP sticker @ 240.00/kg
    // -> derived weight 417 milli (0.417 kg), exact lineGross = total = 10001.
    const scaleSalePayload = makeSalePayload({
      createdBy: CASHIER_ID,
      cashierMemberId: CASHIER_ID,
      subTotal: 10001,
      discount: 0,
      invoiceDiscount: 0,
      tax: 0,
      total: 10001,
      paidTotal: 10001,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: PROD_ID,
          productName: "جبنة رومي قديم",
          barcode: "2012345100011",
          productUnitId: null,
          scaleLabelPricePiastres: 10001,
          scaleLabelCount: 1,
          unitName: "كجم",
          unitFactorMilli: 1000,
          quantityMilli: 417,
          baseQuantityMilli: 417,
          unitPrice: 24000,
          unitCost: 19000,
          costPrice: 19000,
          priceOverridden: false,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: 10001,
          lineNet: 10001,
          lineTax: 0,
          lineTotal: 10001,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 10001 }],
    });

    const checked = validatePosDocumentPayload("sales", scaleSalePayload, {
      expectedInvoicePrefix: "POS1",
      deviceSeq: 1,
      scaleBarcodeConfig: cfg,
    });
    expect(checked.ok).toBe(true);
    if (!checked.ok || checked.collection !== "sales") return;
    expect(checked.hasPriceOverride).toBe(false);
    expect(checked.linePriceChecks[0]?.scaleLookupBarcode).toBe("2012345");
    expect(checked.linePriceChecks[0]?.scaleLabelPricePiastres).toBe(10001);

    const weighedProducts = new Map<string, Record<string, unknown>>([
      [PROD_ID, { sellingPrice: 24000, isWeighed: true, deletedAt: null }],
    ]);
    const barcodes = new Map<string, Record<string, unknown>>([
      ["2012345", { productId: PROD_ID, deletedAt: null }],
    ]);

    expect(
      validateScalePriceCatalogLines({
        items: checked.linePriceChecks,
        productsById: weighedProducts,
        barcodesByCode: barcodes,
      })
    ).toEqual({ ok: true });

    const catalogOverride = detectCatalogPriceOverride({
      items: checked.linePriceChecks,
      productsById: weighedProducts,
      branchBasePrices: new Map(),
      branchUnitPrices: new Map(),
    });
    expect(catalogOverride).toBe(false);

    const cashierRole = SYSTEM_ROLES.find((r) => r.id === "cashier")!;
    const authz = authorizeSaleActor({
      branchId: BRANCH_ID,
      actor: {
        memberExists: true,
        memberData: {
          roleId: "cashier",
          status: "active",
          branchIds: [BRANCH_ID],
          deletedAt: null,
        },
        roleExists: true,
        roleData: {
          id: "cashier",
          permissions: cashierRole.permissions,
          maxDiscountBp: 0,
          deletedAt: null,
        },
      },
      approver: null,
      enabledModules: ALL_MODULE_IDS,
      hasDiscount: checked.hasDiscount,
      discountBp: checked.discountBp,
      hasPriceOverride: checked.hasPriceOverride || catalogOverride,
      hasCreditPayment: checked.hasCreditPayment,
    });
    expect(authz).toEqual({ ok: true });

    // Duplicate identical stickers (count = 2 -> total 20002, qty 834).
    const dupScaleSale = makeSalePayload({
      ...scaleSalePayload,
      subTotal: 20002,
      total: 20002,
      paidTotal: 20002,
      items: [
        {
          ...scaleSalePayload.items[0]!,
          scaleLabelPricePiastres: 20002,
          scaleLabelCount: 2,
          quantityMilli: 834,
          baseQuantityMilli: 834,
          lineGross: 20002,
          lineNet: 20002,
          lineTotal: 20002,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 20002 }],
    });
    expect(
      validatePosDocumentPayload("sales", dupScaleSale, {
        scaleBarcodeConfig: cfg,
      }).ok
    ).toBe(true);

    // Tampered sticker price mismatch rejected.
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          ...scaleSalePayload,
          subTotal: 5000,
          total: 5000,
          paidTotal: 5000,
          items: [
            {
              ...scaleSalePayload.items[0]!,
              scaleLabelPricePiastres: 5000,
              lineGross: 5000,
              lineNet: 5000,
              lineTotal: 5000,
            },
          ],
          payments: [{ lineNo: 1, method: "cash", amount: 5000 }],
        }),
        { scaleBarcodeConfig: cfg }
      )
    ).toEqual({ ok: false, reason: "scale_label_price_mismatch" });

    // Tampered weight rejected.
    expect(
      validatePosDocumentPayload(
        "sales",
        makeSalePayload({
          ...scaleSalePayload,
          items: [
            {
              ...scaleSalePayload.items[0]!,
              quantityMilli: 1000,
              baseQuantityMilli: 1000,
            },
          ],
        }),
        { scaleBarcodeConfig: cfg }
      )
    ).toEqual({ ok: false, reason: "scale_label_quantity_mismatch" });

    // Non-weighed product or mismatched product barcode rejected.
    expect(
      validateScalePriceCatalogLines({
        items: checked.linePriceChecks,
        productsById: new Map([
          [PROD_ID, { sellingPrice: 24000, isWeighed: false, deletedAt: null }],
        ]),
        barcodesByCode: barcodes,
      })
    ).toEqual({ ok: false, reason: "scale_label_not_weighed" });

    expect(
      validateScalePriceCatalogLines({
        items: checked.linePriceChecks,
        productsById: weighedProducts,
        barcodesByCode: new Map([
          ["2012345", { productId: OWNER_ID, deletedAt: null }],
        ]),
      })
    ).toEqual({ ok: false, reason: "scale_label_barcode_mismatch" });
  });
});
