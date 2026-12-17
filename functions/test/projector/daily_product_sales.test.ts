import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { UlidFactory } from "../../src/core/ulid";
import {
  allocateIntegerDelta,
  buildDailyProductSaleId,
  deriveDailyProductSalesDeltaForDocument,
} from "../../src/projector/dailyProductSales";
import { buildDailySummaryId } from "../../src/projector/dailySummary";
import { PermanentProjectionError } from "../../src/projector/errorClassification";
import { projectDeviceDocumentCore } from "../../src/projector/projectorEngine";

describe("dailyProductSales projector (TAS2-28)", () => {
  beforeAll(() => {
    if (getApps().length === 0) {
      initializeApp({ projectId: "tashil-erp-dev" });
    }
  });

  it("allocates integer invoice-discount deltas deterministically with exact sum", () => {
    expect(allocateIntegerDelta(-100, [3000, 1000])).toEqual([-75, -25]);
    // Remainder goes to largest weight (index 0)
    const shares = allocateIntegerDelta(-10, [3000, 3000, 3000]);
    expect(shares.reduce((a, b) => a + b, 0)).toBe(-10);
    expect(shares).toEqual([-4, -3, -3]);
  });

  it("excludes skipped missing-productId lines from discount delta and rejects invalid productId with PermanentProjectionError", () => {
    const ulid = new UlidFactory();
    const companyId = ulid.next();
    const branchId = ulid.next();
    const deviceId = ulid.next();
    const prodA = ulid.next();
    const occurredAtMs = Date.UTC(2026, 11, 16, 10, 0, 0);

    // Sale has valid product (2000, tax 200) + skipped line without productId (1000, tax 100)
    // doc.total = 3000, doc.tax = 300 -> valid product must stay 2000 / 200 (NOT 3000 / 300!)
    const delta = deriveDailyProductSalesDeltaForDocument({
      companyId,
      collection: "sales",
      docId: ulid.next(),
      deviceId,
      deviceSeq: 1,
      occurredAtMs,
      businessDay: "20261216",
      data: {
        branchId,
        total: 3000,
        tax: 300,
        items: [
          {
            productId: prodA,
            productName: "كولا",
            baseQuantityMilli: 1000,
            unitCost: 1000,
            lineTotal: 2000,
            lineTax: 200,
          },
          {
            productId: "",
            productName: "خدمة توصيل",
            baseQuantityMilli: 1000,
            unitCost: 0,
            lineTotal: 1000,
            lineTax: 100,
          },
        ],
      },
    });
    expect(delta).not.toBeNull();
    expect(delta!.lines).toHaveLength(1);
    expect(delta!.lines[0]!.salesTotalDelta).toBe(2000);
    expect(delta!.lines[0]!.salesTaxTotalDelta).toBe(200);

    // Invalid productId with "/" throws PermanentProjectionError
    expect(() =>
      deriveDailyProductSalesDeltaForDocument({
        companyId,
        collection: "sales",
        docId: ulid.next(),
        deviceId,
        deviceSeq: 2,
        occurredAtMs,
        businessDay: "20261216",
        data: {
          branchId,
          total: 1000,
          tax: 0,
          items: [
            {
              productId: "bad/path/id",
              productName: "Invalid",
              baseQuantityMilli: 1000,
              unitCost: 0,
              lineTotal: 1000,
              lineTax: 0,
            },
          ],
        },
      })
    ).toThrow(PermanentProjectionError);
  });

  it("projects per-product sales & returns, reconciles identically to dailySummaries, and stays idempotent on replay", async () => {
    const db = getFirestore();
    const ulid = new UlidFactory();
    const companyId = ulid.next();
    const branchId = ulid.next();
    const deviceId = ulid.next();
    const cashierId = ulid.next();
    const prodCola = ulid.next();
    const prodChips = ulid.next();
    const occurredAtMs = Date.UTC(2026, 11, 16, 10, 0, 0); // 20261216 Cairo
    const businessDay = "20261216";

    // Sale 1: 2 products with an invoice-level discount of 100 piastres
    // Raw lines: Cola 3*2000=6000 (tax 737, cost 3*1200=3600),
    //            Chips 2*1500=3000 (tax 368, cost 2*900=1800)
    // Raw sum = 9000, invoiceDiscount = 100 -> doc total = 8900, doc tax = 1093
    const saleId = ulid.next();
    const saleData: Record<string, unknown> = {
      id: saleId,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTime: occurredAtMs,
      businessDay,
      createdBy: cashierId,
      invoiceNo: "D1-000001",
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      subTotal: 9000,
      discount: 100,
      invoiceDiscount: 100,
      tax: 1093,
      total: 8900,
      paidTotal: 8900,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: prodCola,
          productName: "كولا 1 لتر",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 3000,
          baseQuantityMilli: 3000,
          unitPrice: 2000,
          unitCost: 1200,
          lineGross: 6000,
          lineNet: 5263,
          lineTax: 737,
          lineTotal: 6000,
          trackStock: false,
        },
        {
          lineNo: 2,
          productId: prodChips,
          productName: "شيبسي عائلي",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 2000,
          baseQuantityMilli: 2000,
          unitPrice: 1500,
          unitCost: 900,
          lineGross: 3000,
          lineNet: 2632,
          lineTax: 368,
          lineTotal: 3000,
          trackStock: false,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 8900 }],
    };

    const res1 = await projectDeviceDocumentCore(db, {
      companyId,
      collection: "sales",
      docId: saleId,
      data: saleData,
    });
    expect(res1.outcome).toBe("applied");

    // Partial return: 1 Cola returned (total 1967, tax 242, cost 1200)
    const retId = ulid.next();
    const retData: Record<string, unknown> = {
      id: retId,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 2,
      deviceTime: occurredAtMs + 60_000,
      businessDay,
      createdBy: cashierId,
      returnNo: "R-D1-000001",
      saleId,
      invoiceNo: "D1-000001",
      kind: "return",
      restock: true,
      customerName: "عميل نقدي",
      reason: "مرتجع جزئي",
      subTotal: 1967,
      tax: 242,
      total: 1967,
      items: [
        {
          lineNo: 1,
          saleLineNo: 1,
          productId: prodCola,
          productName: "كولا 1 لتر",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 1967,
          unitCost: 1200,
          lineNet: 1725,
          lineTax: 242,
          lineTotal: 1967,
          trackStock: false,
          restock: true,
        },
      ],
      refunds: [{ lineNo: 1, method: "cash", amount: 1967 }],
    };

    const res2 = await projectDeviceDocumentCore(db, {
      companyId,
      collection: "saleReturns",
      docId: retId,
      data: retData,
    });
    expect(res2.outcome).toBe("applied");

    // Replay sale 1 with bypassAppliedSeqCheck -> idempotent, zero double count!
    await projectDeviceDocumentCore(db, {
      companyId,
      collection: "sales",
      docId: saleId,
      data: saleData,
      bypassAppliedSeqCheck: true,
    });

    const summarySnap = await db
      .doc(
        `companies/${companyId}/dailySummaries/${buildDailySummaryId(branchId, businessDay)}`
      )
      .get();
    const colaSnap = await db
      .doc(
        `companies/${companyId}/dailyProductSales/${buildDailyProductSaleId(branchId, businessDay, prodCola)}`
      )
      .get();
    const chipsSnap = await db
      .doc(
        `companies/${companyId}/dailyProductSales/${buildDailyProductSaleId(branchId, businessDay, prodChips)}`
      )
      .get();

    expect(summarySnap.exists).toBe(true);
    expect(colaSnap.exists).toBe(true);
    expect(chipsSnap.exists).toBe(true);

    const summary = summarySnap.data()!;
    const cola = colaSnap.data()!;
    const chips = chipsSnap.data()!;

    // Net quantities: Cola 3 - 1 = 2 (2000 milli), Chips 2 (2000 milli)
    expect(cola.netQuantityMilli).toBe(2000);
    expect(chips.netQuantityMilli).toBe(2000);

    // Exact piastre reconciliation with dailySummaries!
    expect(cola.netSalesTotal + chips.netSalesTotal).toBe(
      summary.netSalesTotal
    );
    expect(cola.taxTotal + chips.taxTotal).toBe(summary.taxTotal);
    expect(cola.netRevenueExVat + chips.netRevenueExVat).toBe(
      summary.netRevenueExVat
    );
    expect(cola.costTotal + chips.costTotal).toBe(summary.costTotal);
    expect(cola.grossProfit + chips.grossProfit).toBe(summary.grossProfit);
  });
});
