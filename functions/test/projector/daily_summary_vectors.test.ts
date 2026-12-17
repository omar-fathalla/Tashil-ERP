import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import {
  applyDailySummaryDelta,
  buildDailySummaryDocPayload,
  buildDailySummaryId,
  deriveDailySummaryDeltaForDocument,
  formatCairoBusinessDay,
  parseDailySummaryDoc,
  type DailySummaryAccumulator,
} from "../../src/projector/dailySummary";

const COMPANY_ID = "01J0000000C0MPANY000000001";
const DEVICE_ID = "01J0000000DEV1CE0000000001";

interface PaymentExpected {
  cash: number;
  card: number;
  wallet: number;
  credit: number;
}

interface CashierExpected {
  salesCount: number;
  salesTotal: number;
  discountsTotal: number;
  returnsCount: number;
  returnsTotal: number;
  netSalesTotal: number;
}

interface SummaryExpected {
  salesCount: number;
  returnsCount: number;
  voidsCount: number;
  partialReturnsCount: number;
  grossTotal: number;
  discountsTotal: number;
  salesTaxTotal: number;
  returnsTaxTotal: number;
  taxTotal: number;
  salesTotal: number;
  returnsTotal: number;
  voidsTotal: number;
  partialReturnsTotal: number;
  netSalesTotal: number;
  netRevenueExVat: number;
  salesCostTotal: number;
  returnsCostTotal: number;
  costTotal: number;
  grossProfit: number;
  expensesTotal: number;
  netProfit: number;
  salesByPayment: PaymentExpected;
  refundsByPayment: PaymentExpected;
  byPayment: PaymentExpected;
  byCashier: Record<string, CashierExpected>;
}

interface DailySummaryVectorCase {
  name: string;
  branchId: string;
  fromBusinessDay: string;
  toBusinessDay: string;
  sales: Array<{
    id: string;
    deviceTimeMs: number;
    createdBy: string;
    subTotal: number;
    discount: number;
    tax: number;
    total: number;
    changeDue: number;
    items: Array<Record<string, unknown>>;
    payments: Array<{ method: string; amount: number }>;
  }>;
  saleReturns: Array<{
    id: string;
    saleId: string;
    deviceTimeMs: number;
    createdBy: string;
    kind: string;
    restock: boolean;
    subTotal: number;
    tax: number;
    total: number;
    refundMethod: string;
    items: Array<Record<string, unknown>>;
    refunds: Array<{ method: string; amount: number }>;
  }>;
  expenses: Array<{
    id: string;
    deviceTimeMs: number;
    createdBy: string;
    categoryId: string;
    categoryName: string;
    source: string;
    amount: number;
    voidOfId: string | null;
  }>;
  expectedRange: SummaryExpected;
  expectedByDay: Record<string, SummaryExpected>;
}

interface CairoDayVector {
  name: string;
  utcIso: string;
  epochMs: number;
  expectedBusinessDay: string;
}

const vectorFile = path.resolve(
  __dirname,
  "../../../shared/test-vectors/daily-summary.json"
);
const rawVectors = JSON.parse(fs.readFileSync(vectorFile, "utf8")) as {
  cairoBusinessDayVectors: CairoDayVector[];
  cases: DailySummaryVectorCase[];
};

function assertAccumulatorMatches(
  acc: DailySummaryAccumulator,
  expected: SummaryExpected
): void {
  expect(acc.salesCount).toBe(expected.salesCount);
  expect(acc.returnsCount).toBe(expected.returnsCount);
  expect(acc.voidsCount).toBe(expected.voidsCount);
  expect(acc.partialReturnsCount).toBe(expected.partialReturnsCount);
  expect(acc.grossTotal).toBe(expected.grossTotal);
  expect(acc.discountsTotal).toBe(expected.discountsTotal);
  expect(acc.salesTaxTotal).toBe(expected.salesTaxTotal);
  expect(acc.returnsTaxTotal).toBe(expected.returnsTaxTotal);
  expect(acc.taxTotal).toBe(expected.taxTotal);
  expect(acc.salesTotal).toBe(expected.salesTotal);
  expect(acc.returnsTotal).toBe(expected.returnsTotal);
  expect(acc.voidsTotal).toBe(expected.voidsTotal);
  expect(acc.partialReturnsTotal).toBe(expected.partialReturnsTotal);
  expect(acc.netSalesTotal).toBe(expected.netSalesTotal);
  expect(acc.netRevenueExVat).toBe(expected.netRevenueExVat);
  expect(acc.salesCostTotal).toBe(expected.salesCostTotal);
  expect(acc.returnsCostTotal).toBe(expected.returnsCostTotal);
  expect(acc.costTotal).toBe(expected.costTotal);
  expect(acc.grossProfit).toBe(expected.grossProfit);
  expect(acc.expensesTotal).toBe(expected.expensesTotal);
  expect(acc.netProfit).toBe(expected.netProfit);
  expect(acc.salesByPayment).toEqual(expected.salesByPayment);
  expect(acc.refundsByPayment).toEqual(expected.refundsByPayment);
  expect(acc.byPayment).toEqual(expected.byPayment);
  expect(acc.byCashier).toEqual(expected.byCashier);
}

describe("shared/test-vectors/daily-summary.json in TypeScript (TAS2-104)", () => {
  for (const v of rawVectors.cairoBusinessDayVectors) {
    it(`formatCairoBusinessDay matches vector: ${v.name}`, () => {
      expect(Date.parse(v.utcIso)).toBe(v.epochMs);
      expect(formatCairoBusinessDay(v.epochMs)).toBe(v.expectedBusinessDay);
    });
  }

  for (const tc of rawVectors.cases) {
    it(`dailySummary projector matches vector: ${tc.name}`, () => {
      const byDay = new Map<string, DailySummaryAccumulator>();
      const rangeAcc = parseDailySummaryDoc(
        buildDailySummaryId(tc.branchId, tc.fromBusinessDay),
        tc.branchId,
        tc.fromBusinessDay
      );

      const getOrCreateDay = (businessDay: string): DailySummaryAccumulator => {
        const existing = byDay.get(businessDay);
        if (existing) return existing;
        const fresh = parseDailySummaryDoc(
          buildDailySummaryId(tc.branchId, businessDay),
          tc.branchId,
          businessDay
        );
        byDay.set(businessDay, fresh);
        return fresh;
      };

      let seq = 0;

      for (const s of tc.sales) {
        seq++;
        const delta = deriveDailySummaryDeltaForDocument({
          companyId: COMPANY_ID,
          collection: "sales",
          docId: s.id,
          deviceId: DEVICE_ID,
          deviceSeq: seq,
          occurredAtMs: s.deviceTimeMs,
          businessDay: "19990101", // Intentionally stale: projector derives Cairo day from occurredAtMs.
          data: {
            branchId: tc.branchId,
            createdBy: s.createdBy,
            subTotal: s.subTotal,
            discount: s.discount,
            tax: s.tax,
            total: s.total,
            changeDue: s.changeDue,
            items: s.items,
            payments: s.payments,
          },
        });
        expect(delta).not.toBeNull();
        applyDailySummaryDelta(getOrCreateDay(delta!.businessDay), delta!);
        if (
          delta!.businessDay >= tc.fromBusinessDay &&
          delta!.businessDay <= tc.toBusinessDay
        ) {
          applyDailySummaryDelta(rangeAcc, delta!);
        }
      }

      for (const r of tc.saleReturns) {
        seq++;
        const delta = deriveDailySummaryDeltaForDocument({
          companyId: COMPANY_ID,
          collection: "saleReturns",
          docId: r.id,
          deviceId: DEVICE_ID,
          deviceSeq: seq,
          occurredAtMs: r.deviceTimeMs,
          businessDay: "19990101", // Intentionally stale: projector derives Cairo day from occurredAtMs.
          data: {
            branchId: tc.branchId,
            saleId: r.saleId,
            createdBy: r.createdBy,
            kind: r.kind,
            restock: r.restock,
            subTotal: r.subTotal,
            tax: r.tax,
            total: r.total,
            refundMethod: r.refundMethod,
            items: r.items,
            refunds: r.refunds,
          },
        });
        expect(delta).not.toBeNull();
        applyDailySummaryDelta(getOrCreateDay(delta!.businessDay), delta!);
        if (
          delta!.businessDay >= tc.fromBusinessDay &&
          delta!.businessDay <= tc.toBusinessDay
        ) {
          applyDailySummaryDelta(rangeAcc, delta!);
        }
      }

      for (const e of tc.expenses) {
        seq++;
        const delta = deriveDailySummaryDeltaForDocument({
          companyId: COMPANY_ID,
          collection: "expenses",
          docId: e.id,
          deviceId: DEVICE_ID,
          deviceSeq: seq,
          occurredAtMs: e.deviceTimeMs,
          businessDay: "19990101", // Intentionally stale: projector derives Cairo day from occurredAtMs.
          data: {
            branchId: tc.branchId,
            createdBy: e.createdBy,
            categoryId: e.categoryId,
            categoryName: e.categoryName,
            source: e.source,
            amount: e.amount,
            voidOfId: e.voidOfId,
          },
        });
        expect(delta).not.toBeNull();
        applyDailySummaryDelta(getOrCreateDay(delta!.businessDay), delta!);
        if (
          delta!.businessDay >= tc.fromBusinessDay &&
          delta!.businessDay <= tc.toBusinessDay
        ) {
          applyDailySummaryDelta(rangeAcc, delta!);
        }
      }

      // 1) Verify combined range totals.
      assertAccumulatorMatches(rangeAcc, tc.expectedRange);

      // 2) Verify each per-day summary AND Firestore payload round-trip.
      for (const [dayKey, expectedDay] of Object.entries(tc.expectedByDay)) {
        const dayAcc = getOrCreateDay(dayKey);
        assertAccumulatorMatches(dayAcc, expectedDay);

        const payload = buildDailySummaryDocPayload(dayAcc, COMPANY_ID);
        const rehydrated = parseDailySummaryDoc(
          dayAcc.id,
          tc.branchId,
          dayKey,
          payload
        );
        assertAccumulatorMatches(rehydrated, expectedDay);
      }

      // 3) Order-independence check: applying all deltas in reverse order
      //    (expenses -> saleReturns -> sales) yields identical range totals.
      const reversedAcc = parseDailySummaryDoc(
        buildDailySummaryId(tc.branchId, tc.fromBusinessDay),
        tc.branchId,
        tc.fromBusinessDay
      );
      const allDeltas = [
        ...tc.expenses.map((e, i) =>
          deriveDailySummaryDeltaForDocument({
            companyId: COMPANY_ID,
            collection: "expenses",
            docId: e.id,
            deviceId: DEVICE_ID,
            deviceSeq: 1000 + i,
            occurredAtMs: e.deviceTimeMs,
            businessDay: "19990101",
            data: {
              branchId: tc.branchId,
              createdBy: e.createdBy,
              categoryId: e.categoryId,
              categoryName: e.categoryName,
              source: e.source,
              amount: e.amount,
              voidOfId: e.voidOfId,
            },
          })
        ),
        ...tc.saleReturns.map((r, i) =>
          deriveDailySummaryDeltaForDocument({
            companyId: COMPANY_ID,
            collection: "saleReturns",
            docId: r.id,
            deviceId: DEVICE_ID,
            deviceSeq: 2000 + i,
            occurredAtMs: r.deviceTimeMs,
            businessDay: "19990101",
            data: {
              branchId: tc.branchId,
              saleId: r.saleId,
              createdBy: r.createdBy,
              kind: r.kind,
              restock: r.restock,
              subTotal: r.subTotal,
              tax: r.tax,
              total: r.total,
              refundMethod: r.refundMethod,
              items: r.items,
              refunds: r.refunds,
            },
          })
        ),
        ...tc.sales.map((s, i) =>
          deriveDailySummaryDeltaForDocument({
            companyId: COMPANY_ID,
            collection: "sales",
            docId: s.id,
            deviceId: DEVICE_ID,
            deviceSeq: 3000 + i,
            occurredAtMs: s.deviceTimeMs,
            businessDay: "19990101",
            data: {
              branchId: tc.branchId,
              createdBy: s.createdBy,
              subTotal: s.subTotal,
              discount: s.discount,
              tax: s.tax,
              total: s.total,
              changeDue: s.changeDue,
              items: s.items,
              payments: s.payments,
            },
          })
        ),
      ].reverse();
      for (const delta of allDeltas) {
        if (
          delta &&
          delta.businessDay >= tc.fromBusinessDay &&
          delta.businessDay <= tc.toBusinessDay
        ) {
          applyDailySummaryDelta(reversedAcc, delta);
        }
      }
      assertAccumulatorMatches(reversedAcc, tc.expectedRange);
    });
  }
});
