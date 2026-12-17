import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { UlidFactory } from "../../src/core/ulid";
import {
  applyDailySummaryDelta,
  buildDailySummaryAppliedDocId,
  buildDailySummaryId,
  deriveDailySummaryDeltaForDocument,
  formatBusinessDayIso,
  formatCairoBusinessDay,
  parseDailySummaryDoc,
} from "../../src/projector/dailySummary";
import { PermanentProjectionError } from "../../src/projector/errorClassification";
import {
  projectDeviceDocumentCore,
  rebuildCompanyStockLevels,
} from "../../src/projector/projectorEngine";
import { buildStockLevelId } from "../../src/projector/registry";
import { PROJECT_ID } from "../helpers/callable_client";

describe("Daily summary projector unit logic (TAS2-33)", () => {
  const ulids = new UlidFactory();
  const companyId = ulids.next();
  const branchId = ulids.next();
  const deviceId = ulids.next();
  const cashierA = ulids.next();
  const cashierB = ulids.next();
  const prodId = ulids.next();

  it("computes Africa/Cairo businessDay accurately across winter (EET) and summer (EEST) midnights", () => {
    // Winter EET (UTC+2): 2026-12-16 23:59 Cairo = 21:59 UTC; 2026-12-17 00:01 Cairo = 22:01 UTC
    expect(formatCairoBusinessDay(Date.parse("2026-12-16T21:59:00.000Z"))).toBe(
      "20261216"
    );
    expect(formatCairoBusinessDay(Date.parse("2026-12-16T22:01:00.000Z"))).toBe(
      "20261217"
    );
    expect(formatBusinessDayIso("20261216")).toBe("2026-12-16");

    // Summer EEST (UTC+3): 2026-07-10 23:59 Cairo = 20:59 UTC; 2026-07-11 00:01 Cairo = 21:01 UTC
    expect(formatCairoBusinessDay(Date.parse("2026-07-10T20:59:00.000Z"))).toBe(
      "20260710"
    );
    expect(formatCairoBusinessDay(Date.parse("2026-07-10T21:01:00.000Z"))).toBe(
      "20260711"
    );
  });

  it("derives exact integer deltas for sales (with changeDue, split payments, box COGS) and returns (restock vs non-restock)", () => {
    const saleId = ulids.next();
    const saleMs = Date.parse("2026-12-16T12:00:00.000Z"); // 14:00 Cairo
    const saleDelta = deriveDailySummaryDeltaForDocument({
      companyId,
      collection: "sales",
      docId: saleId,
      deviceId,
      deviceSeq: 1,
      occurredAtMs: saleMs,
      businessDay: "20261216",
      data: {
        branchId,
        cashierMemberId: cashierA,
        createdBy: cashierA,
        subTotal: 25000,
        discount: 2200,
        tax: 2800,
        total: 22800,
        paidTotal: 25000,
        changeDue: 2200,
        items: [
          {
            lineNo: 1,
            productId: prodId,
            quantityMilli: 2000, // 2 boxes
            baseQuantityMilli: 24000, // 24 pieces
            unitPrice: 12500,
            unitCost: 500, // 5.00 EGP per base piece -> COGS = 12000 piastres
            costPrice: 6000,
            lineTotal: 22800,
          },
        ],
        payments: [
          { lineNo: 1, method: "cash", amount: 15000 }, // net cash = 15000 - 2200 change = 12800
          { lineNo: 2, method: "card", amount: 10000 },
        ],
      },
    });
    expect(saleDelta).not.toBeNull();
    expect(saleDelta!.summaryId).toBe(buildDailySummaryId(branchId, "20261216"));
    expect(saleDelta!.appliedDocId).toBe(
      buildDailySummaryAppliedDocId("sales", saleId)
    );
    expect(saleDelta!.salesByPaymentDelta).toEqual({
      cash: 12800,
      card: 10000,
      wallet: 0,
      credit: 0,
    });
    expect(saleDelta!.salesCostTotalDelta).toBe(12000);

    // Partial return with restock: true recovers COGS; damaged return with restock: false does NOT.
    const restockedReturn = deriveDailySummaryDeltaForDocument({
      companyId,
      collection: "saleReturns",
      docId: ulids.next(),
      deviceId,
      deviceSeq: 2,
      occurredAtMs: saleMs + 60_000,
      businessDay: "20261216",
      data: {
        branchId,
        createdBy: cashierB,
        kind: "return",
        restock: true,
        tax: 700,
        total: 5700,
        refunds: [{ lineNo: 1, method: "cash", amount: 5700 }],
        items: [
          {
            lineNo: 1,
            productId: prodId,
            quantityMilli: 500,
            baseQuantityMilli: 6000,
            unitCost: 500, // recovered COGS = 3000
            restock: true,
          },
        ],
      },
    })!;

    const damagedReturn = deriveDailySummaryDeltaForDocument({
      companyId,
      collection: "saleReturns",
      docId: ulids.next(),
      deviceId,
      deviceSeq: 3,
      occurredAtMs: saleMs + 120_000,
      businessDay: "20261216",
      data: {
        branchId,
        createdBy: cashierB,
        kind: "return",
        restock: false,
        tax: 140,
        total: 1140,
        refundMethod: "wallet",
        refunds: [],
        items: [
          {
            lineNo: 1,
            productId: prodId,
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitCost: 500,
            restock: false,
          },
        ],
      },
    })!;

    const acc = parseDailySummaryDoc(
      saleDelta!.summaryId,
      branchId,
      "20261216"
    );
    applyDailySummaryDelta(acc, saleDelta!);
    applyDailySummaryDelta(acc, restockedReturn);
    applyDailySummaryDelta(acc, damagedReturn);

    expect(acc.salesCount).toBe(1);
    expect(acc.returnsCount).toBe(2);
    expect(acc.voidsCount).toBe(0);
    expect(acc.partialReturnsCount).toBe(2);
    expect(acc.grossTotal).toBe(25000);
    expect(acc.discountsTotal).toBe(2200);
    expect(acc.salesTaxTotal).toBe(2800);
    expect(acc.returnsTaxTotal).toBe(840);
    expect(acc.taxTotal).toBe(1960);
    expect(acc.salesTotal).toBe(22800);
    expect(acc.returnsTotal).toBe(6840);
    expect(acc.netSalesTotal).toBe(15960);
    expect(acc.netRevenueExVat).toBe(14000); // 15960 - 1960
    expect(acc.salesCostTotal).toBe(12000);
    expect(acc.returnsCostTotal).toBe(3000); // damaged return did not recover COGS
    expect(acc.costTotal).toBe(9000);
    expect(acc.grossProfit).toBe(5000); // 14000 - 9000
    expect(acc.byPayment).toEqual({
      cash: 7100, // 12800 - 5700
      card: 10000,
      wallet: -1140,
      credit: 0,
    });
    expect(acc.byCashier[cashierA]).toEqual({
      salesCount: 1,
      salesTotal: 22800,
      discountsTotal: 2200,
      returnsCount: 0,
      returnsTotal: 0,
      netSalesTotal: 22800,
    });
    expect(acc.byCashier[cashierB]).toEqual({
      salesCount: 0,
      salesTotal: 0,
      discountsTotal: 0,
      returnsCount: 2,
      returnsTotal: 6840,
      netSalesTotal: -6840,
    });
  });

  it("ignores non-sales collections and throws PermanentProjectionError on malformed branchId or negative total", () => {
    expect(
      deriveDailySummaryDeltaForDocument({
        companyId,
        collection: "purchases",
        docId: ulids.next(),
        deviceId,
        deviceSeq: 1,
        occurredAtMs: Date.now(),
        businessDay: "20261216",
        data: { branchId, total: 5000 },
      })
    ).toBeNull();

    expect(() =>
      deriveDailySummaryDeltaForDocument({
        companyId,
        collection: "sales",
        docId: ulids.next(),
        deviceId,
        deviceSeq: 1,
        occurredAtMs: Date.now(),
        businessDay: "20261216",
        data: { branchId: "bad-id", total: 1000 },
      })
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveDailySummaryDeltaForDocument({
        companyId,
        collection: "sales",
        docId: ulids.next(),
        deviceId,
        deviceSeq: 1,
        occurredAtMs: Date.now(),
        businessDay: "20261216",
        data: { branchId, total: -100 },
      })
    ).toThrow(PermanentProjectionError);
  });
});

describe("Daily summary & stock projector integration (Firestore Emulator, TAS2-33)", () => {
  const ulids = new UlidFactory();

  beforeAll(() => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
  });

  async function seedAndProject(
    companyId: string,
    collection: string,
    docId: string,
    data: Record<string, unknown>,
    options?: { bypassAppliedSeqCheck?: boolean; writeToFirestore?: boolean }
  ) {
    const db = getFirestore();
    if (options?.writeToFirestore !== false) {
      await db.doc(`companies/${companyId}/${collection}/${docId}`).set(data);
    }
    return projectDeviceDocumentCore(db, {
      companyId,
      collection,
      docId,
      data,
      bypassAppliedSeqCheck: options?.bypassAppliedSeqCheck,
    });
  }

  it("matches the exact sum of offline device sales & returns after out-of-order arrival and idempotent retries, alongside stockLevels (Step 12 AC #1)", async () => {
    const db = getFirestore();
    const companyId = ulids.next();
    const branchId = ulids.next();
    const deviceId = ulids.next();
    const cashierA = ulids.next();
    const cashierB = ulids.next();
    const prodId = ulids.next();

    await db.doc(`companies/${companyId}/products/${prodId}`).set({
      id: prodId,
      name: "لبن 1 لتر",
      trackStock: true,
      costPrice: 3000,
      revision: 1,
    });

    const dayMs = Date.parse("2026-12-16T10:00:00.000Z"); // 12:00 Cairo -> 20261216

    // Seq 1: Opening stock of 20 units (20000 milli)
    const openId = ulids.next(dayMs);
    const openData = {
      id: openId,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTimeMs: dayMs,
      businessDay: "20261216",
      lines: [
        { lineNo: 1, productId: prodId, quantityMilli: 20000, unitCost: 3000 },
      ],
    };

    // Seq 2: Offline Sale #1 — 3 units @ 5700 (incl 14% VAT -> gross 17100, tax 2100, total 17100), paid 20000 cash with 2900 change
    const sale1Id = ulids.next(dayMs + 60_000);
    const sale1Data = {
      id: sale1Id,
      branchId,
      deviceId,
      deviceSeq: 2,
      deviceTimeMs: dayMs + 60_000,
      businessDay: "20261216",
      createdBy: cashierA,
      cashierMemberId: cashierA,
      subTotal: 17100,
      discount: 0,
      tax: 2100,
      total: 17100,
      paidTotal: 20000,
      changeDue: 2900,
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 3000,
          baseQuantityMilli: 3000,
          unitPrice: 5700,
          unitCost: 3000,
          lineTotal: 17100,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 20000 }],
    };

    // Seq 3: Offline Sale #2 — 2 units @ 5700 = 11400, 1140 discount -> 10260 (tax 1260), split 6000 card + 4260 wallet
    const sale2Id = ulids.next(dayMs + 120_000);
    const sale2Data = {
      id: sale2Id,
      branchId,
      deviceId,
      deviceSeq: 3,
      deviceTimeMs: dayMs + 120_000,
      businessDay: "20261216",
      createdBy: cashierB,
      cashierMemberId: cashierB,
      subTotal: 11400,
      discount: 1140,
      tax: 1260,
      total: 10260,
      paidTotal: 10260,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 2000,
          baseQuantityMilli: 2000,
          unitPrice: 5700,
          unitCost: 3000,
          lineTotal: 10260,
          trackStock: true,
        },
      ],
      payments: [
        { lineNo: 1, method: "card", amount: 6000 },
        { lineNo: 2, method: "wallet", amount: 4260 },
      ],
    };

    // Seq 4: Offline Partial Return of 1 unit from Sale #1 (cash refund 5700, tax 700, restock: true)
    const ret1Id = ulids.next(dayMs + 180_000);
    const ret1Data = {
      id: ret1Id,
      saleId: sale1Id,
      branchId,
      deviceId,
      deviceSeq: 4,
      deviceTimeMs: dayMs + 180_000,
      businessDay: "20261216",
      createdBy: cashierA,
      kind: "return",
      restock: true,
      tax: 700,
      total: 5700,
      refundMethod: "cash",
      refunds: [{ lineNo: 1, method: "cash", amount: 5700 }],
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitCost: 3000,
          trackStock: true,
          restock: true,
        },
      ],
    };

    // Seq 5: Offline Sale #3 (credit 5700, 1 unit) + Seq 6: Void of Sale #3 (credit refund 5700)
    const sale3Id = ulids.next(dayMs + 240_000);
    const sale3Data = {
      id: sale3Id,
      branchId,
      deviceId,
      deviceSeq: 5,
      deviceTimeMs: dayMs + 240_000,
      businessDay: "20261216",
      createdBy: cashierA,
      cashierMemberId: cashierA,
      subTotal: 5700,
      discount: 0,
      tax: 700,
      total: 5700,
      paidTotal: 5700,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 5700,
          unitCost: 3000,
          lineTotal: 5700,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "credit", amount: 5700 }],
    };

    const void1Id = ulids.next(dayMs + 300_000);
    const void1Data = {
      id: void1Id,
      saleId: sale3Id,
      branchId,
      deviceId,
      deviceSeq: 6,
      deviceTimeMs: dayMs + 300_000,
      businessDay: "20261216",
      createdBy: cashierB,
      kind: "void",
      restock: true,
      tax: 700,
      total: 5700,
      refundMethod: "credit",
      refunds: [{ lineNo: 1, method: "credit", amount: 5700 }],
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitCost: 3000,
          trackStock: true,
          restock: true,
        },
      ],
    };

    // Deliver completely OUT OF ORDER: seq 6, 4, 2, 5, 3, then finally seq 1!
    await seedAndProject(companyId, "saleReturns", void1Id, void1Data);
    await seedAndProject(companyId, "saleReturns", ret1Id, ret1Data);
    await seedAndProject(companyId, "sales", sale1Id, sale1Data);
    await seedAndProject(companyId, "sales", sale3Id, sale3Data);
    await seedAndProject(companyId, "sales", sale2Id, sale2Data);

    const summaryId = buildDailySummaryId(branchId, "20261216");
    // Before seq 1 arrives, all later seqs are pending -> summary not written yet.
    expect(
      (await db.doc(`companies/${companyId}/dailySummaries/${summaryId}`).get())
        .exists
    ).toBe(false);

    // Seq 1 arrives and drains 1..6 atomically in order!
    const finalRes = await seedAndProject(
      companyId,
      "openingBalances",
      openId,
      openData
    );
    expect(finalRes.outcome).toBe("applied");
    expect(finalRes.appliedSeq).toBe(6);

    // Duplicate delivery + forced bypassAppliedSeqCheck replay MUST NOT double-count!
    await seedAndProject(companyId, "sales", sale1Id, sale1Data, {
      writeToFirestore: false,
    });
    await seedAndProject(companyId, "sales", sale2Id, sale2Data, {
      writeToFirestore: false,
      bypassAppliedSeqCheck: true,
    });

    const summaryDoc = (
      await db.doc(`companies/${companyId}/dailySummaries/${summaryId}`).get()
    ).data()!;

    // Verify exact server dailySummary == sum of offline device docs
    // Sales: 17100 + 10260 + 5700 = 33060; Gross: 17100 + 11400 + 5700 = 34200; Discounts: 1140
    // Returns: 5700 (partial) + 5700 (void) = 11400; Net sales: 33060 - 11400 = 21660
    // Tax: (2100 + 1260 + 700) - (700 + 700) = 4060 - 1400 = 2660
    // Net revenue ex VAT: 21660 - 2660 = 19000
    // COGS: sales (9000 + 6000 + 3000 = 18000) - returns (3000 + 3000 = 6000) = 12000
    // Gross profit: 19000 - 12000 = 7000
    expect(summaryDoc).toMatchObject({
      id: summaryId,
      companyId,
      branchId,
      businessDay: "20261216",
      day: "2026-12-16",
      salesCount: 3,
      returnsCount: 2,
      voidsCount: 1,
      partialReturnsCount: 1,
      grossTotal: 34200,
      discountsTotal: 1140,
      salesTaxTotal: 4060,
      returnsTaxTotal: 1400,
      taxTotal: 2660,
      salesTotal: 33060,
      returnsTotal: 11400,
      voidsTotal: 5700,
      partialReturnsTotal: 5700,
      netSalesTotal: 21660,
      netRevenueExVat: 19000,
      salesCostTotal: 18000,
      returnsCostTotal: 6000,
      costTotal: 12000,
      grossProfit: 7000,
      expensesTotal: 0,
      netProfit: 7000,
      salesByPayment: { cash: 17100, card: 6000, wallet: 4260, credit: 5700 },
      refundsByPayment: { cash: 5700, card: 0, wallet: 0, credit: 5700 },
      byPayment: { cash: 11400, card: 6000, wallet: 4260, credit: 0 },
      byCashier: {
        [cashierA]: {
          salesCount: 2,
          salesTotal: 22800,
          discountsTotal: 0,
          returnsCount: 1,
          returnsTotal: 5700,
          netSalesTotal: 17100,
        },
        [cashierB]: {
          salesCount: 1,
          salesTotal: 10260,
          discountsTotal: 1140,
          returnsCount: 1,
          returnsTotal: 5700,
          netSalesTotal: 4560,
        },
      },
    });

    // Stock level: 20 - 3 - 2 + 1 - 1 + 1 = 16 units (16000 milli)
    const levelDoc = (
      await db
        .doc(
          `companies/${companyId}/stockLevels/${buildStockLevelId(branchId, prodId)}`
        )
        .get()
    ).data()!;
    expect(levelDoc.quantityMilli).toBe(16000);

    // Full rebuild produces identical dailySummaries & stockLevels!
    const rebuild = await rebuildCompanyStockLevels(db, companyId);
    expect(rebuild.appliedDocs).toBe(6);

    const rebuiltSummary = (
      await db.doc(`companies/${companyId}/dailySummaries/${summaryId}`).get()
    ).data()!;
    expect(rebuiltSummary.salesCount).toBe(3);
    expect(rebuiltSummary.netSalesTotal).toBe(21660);
    expect(rebuiltSummary.grossProfit).toBe(7000);
    expect(rebuiltSummary.byPayment).toEqual(summaryDoc.byPayment);
    expect(rebuiltSummary.byCashier).toEqual(summaryDoc.byCashier);

    const rebuiltLevel = (
      await db
        .doc(
          `companies/${companyId}/stockLevels/${buildStockLevelId(branchId, prodId)}`
        )
        .get()
    ).data()!;
    expect(rebuiltLevel.quantityMilli).toBe(16000);
  });

  it("places sales at 23:59 and 00:01 Africa/Cairo on distinct dailySummaries documents and isolates branches (Step 12 AC #2)", async () => {
    const db = getFirestore();
    const companyId = ulids.next();
    const branchA = ulids.next();
    const branchB = ulids.next();
    const deviceA = ulids.next();
    const deviceB = ulids.next();
    const cashierId = ulids.next();
    const prodId = ulids.next();

    // 23:59 Cairo on 2026-12-16 = 21:59 UTC on 2026-12-16
    const beforeMidnightMs = Date.parse("2026-12-16T21:59:00.000Z");
    // 00:01 Cairo on 2026-12-17 = 22:01 UTC on 2026-12-16 (same UTC date, NEXT Cairo day!)
    const afterMidnightMs = Date.parse("2026-12-16T22:01:00.000Z");

    const saleBeforeId = ulids.next(beforeMidnightMs);
    const saleAfterId = ulids.next(afterMidnightMs);
    const saleBranchBId = ulids.next(beforeMidnightMs + 1000);

    await seedAndProject(companyId, "sales", saleBeforeId, {
      id: saleBeforeId,
      branchId: branchA,
      deviceId: deviceA,
      deviceSeq: 1,
      deviceTimeMs: beforeMidnightMs,
      businessDay: "20261216",
      createdBy: cashierId,
      subTotal: 10000,
      discount: 0,
      tax: 0,
      total: 10000,
      paidTotal: 10000,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 10000,
          unitCost: 6000,
          trackStock: false,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 10000 }],
    });

    // Deliberately send stale businessDay "20261216" on the 00:01 sale to prove
    // the projector derives businessDay authoritatively from Cairo deviceTime!
    await seedAndProject(companyId, "sales", saleAfterId, {
      id: saleAfterId,
      branchId: branchA,
      deviceId: deviceA,
      deviceSeq: 2,
      deviceTimeMs: afterMidnightMs,
      businessDay: "20261216",
      createdBy: cashierId,
      subTotal: 25000,
      discount: 5000,
      tax: 0,
      total: 20000,
      paidTotal: 20000,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 2000,
          baseQuantityMilli: 2000,
          unitPrice: 12500,
          unitCost: 7000,
          trackStock: false,
        },
      ],
      payments: [{ lineNo: 1, method: "card", amount: 20000 }],
    });

    // Separate branch on 2026-12-16
    await seedAndProject(companyId, "sales", saleBranchBId, {
      id: saleBranchBId,
      branchId: branchB,
      deviceId: deviceB,
      deviceSeq: 1,
      deviceTimeMs: beforeMidnightMs + 1000,
      businessDay: "20261216",
      createdBy: cashierId,
      subTotal: 7500,
      discount: 0,
      tax: 0,
      total: 7500,
      paidTotal: 7500,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 7500,
          unitCost: 4000,
          trackStock: false,
        },
      ],
      payments: [{ lineNo: 1, method: "wallet", amount: 7500 }],
    });

    const day1A = (
      await db
        .doc(
          `companies/${companyId}/dailySummaries/${buildDailySummaryId(branchA, "20261216")}`
        )
        .get()
    ).data()!;
    const day2A = (
      await db
        .doc(
          `companies/${companyId}/dailySummaries/${buildDailySummaryId(branchA, "20261217")}`
        )
        .get()
    ).data()!;
    const day1B = (
      await db
        .doc(
          `companies/${companyId}/dailySummaries/${buildDailySummaryId(branchB, "20261216")}`
        )
        .get()
    ).data()!;

    expect(day1A).toMatchObject({
      branchId: branchA,
      businessDay: "20261216",
      day: "2026-12-16",
      salesCount: 1,
      salesTotal: 10000,
      netSalesTotal: 10000,
      costTotal: 6000,
      grossProfit: 4000,
      byPayment: { cash: 10000, card: 0, wallet: 0, credit: 0 },
    });

    expect(day2A).toMatchObject({
      branchId: branchA,
      businessDay: "20261217",
      day: "2026-12-17",
      salesCount: 1,
      grossTotal: 25000,
      discountsTotal: 5000,
      salesTotal: 20000,
      netSalesTotal: 20000,
      costTotal: 14000,
      grossProfit: 6000,
      byPayment: { cash: 0, card: 20000, wallet: 0, credit: 0 },
    });

    expect(day1B).toMatchObject({
      branchId: branchB,
      businessDay: "20261216",
      day: "2026-12-16",
      salesCount: 1,
      salesTotal: 7500,
      netSalesTotal: 7500,
      costTotal: 4000,
      grossProfit: 3500,
      byPayment: { cash: 0, card: 0, wallet: 7500, credit: 0 },
    });
  });

  it("accumulates sales from multiple offline devices at the same branch across separate transactions without losing or duplicating totals", async () => {
    const db = getFirestore();
    const companyId = ulids.next();
    const branchId = ulids.next();
    const deviceA = ulids.next();
    const deviceB = ulids.next();
    const cashierA = ulids.next();
    const cashierB = ulids.next();
    const prodId = ulids.next();

    const dayMs = Date.parse("2026-12-16T14:00:00.000Z"); // 16:00 Cairo
    const saleAId = ulids.next(dayMs);
    const saleBId = ulids.next(dayMs + 5000);

    // Device A syncs first (creates dailySummary rev 1; uses costPrice + paymentMethod fallback)
    await seedAndProject(companyId, "sales", saleAId, {
      id: saleAId,
      branchId,
      deviceId: deviceA,
      deviceSeq: 1,
      deviceTimeMs: dayMs,
      createdBy: cashierA,
      paymentMethod: "cash",
      subTotal: 8000,
      discount: 0,
      tax: 0,
      total: 8000,
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 2000,
          costPrice: 2500, // 2 * 2500 = 5000 COGS
          trackStock: false,
        },
      ],
    });

    // Device B syncs later in a separate tx (hydrates existing dailySummary -> rev 2)
    await seedAndProject(companyId, "sales", saleBId, {
      id: saleBId,
      branchId,
      deviceId: deviceB,
      deviceSeq: 1,
      deviceTimeMs: dayMs + 5000,
      createdBy: cashierB,
      subTotal: 12000,
      discount: 2000,
      tax: 0,
      total: 10000,
      payments: [{ lineNo: 1, method: "card", amount: 10000 }],
      items: [
        {
          lineNo: 1,
          productId: prodId,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitCost: 6000,
          trackStock: false,
        },
      ],
    });

    const summaryId = buildDailySummaryId(branchId, "20261216");
    const summary = (
      await db.doc(`companies/${companyId}/dailySummaries/${summaryId}`).get()
    ).data()!;

    expect(summary).toMatchObject({
      branchId,
      businessDay: "20261216",
      salesCount: 2,
      grossTotal: 20000,
      discountsTotal: 2000,
      salesTotal: 18000,
      netSalesTotal: 18000,
      costTotal: 11000,
      grossProfit: 7000,
      revision: 2,
      byPayment: { cash: 8000, card: 10000, wallet: 0, credit: 0 },
      byCashier: {
        [cashierA]: {
          salesCount: 1,
          salesTotal: 8000,
          discountsTotal: 0,
          returnsCount: 0,
          returnsTotal: 0,
          netSalesTotal: 8000,
        },
        [cashierB]: {
          salesCount: 1,
          salesTotal: 10000,
          discountsTotal: 2000,
          returnsCount: 0,
          returnsTotal: 0,
          netSalesTotal: 10000,
        },
      },
    });
  });
});
