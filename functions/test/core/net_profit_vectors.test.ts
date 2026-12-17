import * as fs from "node:fs";
import * as path from "node:path";
import { describe, expect, it } from "vitest";
import {
  applyDailySummaryDelta,
  buildDailySummaryDocPayload,
  buildDailySummaryId,
  deriveDailySummaryDeltaForDocument,
  parseDailySummaryDoc,
  type DailySummaryAccumulator,
} from "../../src/projector/dailySummary";

interface NetProfitVectorCase {
  readonly name: string;
  readonly branchId: string;
  readonly fromBusinessDay: string;
  readonly toBusinessDay: string;
  readonly sales: ReadonlyArray<{
    readonly id: string;
    readonly deviceTimeMs: number;
    readonly businessDay: string;
    readonly subTotal: number;
    readonly discount: number;
    readonly tax: number;
    readonly total: number;
    readonly items: ReadonlyArray<{
      readonly baseQuantityMilli: number;
      readonly unitCost: number;
    }>;
    readonly payments: ReadonlyArray<{
      readonly method: string;
      readonly amount: number;
    }>;
  }>;
  readonly saleReturns: ReadonlyArray<{
    readonly id: string;
    readonly saleId: string;
    readonly deviceTimeMs: number;
    readonly businessDay: string;
    readonly kind: string;
    readonly restock: boolean;
    readonly subTotal: number;
    readonly tax: number;
    readonly total: number;
    readonly refundMethod: string;
    readonly items: ReadonlyArray<{
      readonly baseQuantityMilli: number;
      readonly unitCost: number;
      readonly restock: boolean;
    }>;
    readonly refunds: ReadonlyArray<{
      readonly method: string;
      readonly amount: number;
    }>;
  }>;
  readonly expenses: ReadonlyArray<{
    readonly id: string;
    readonly deviceTimeMs: number;
    readonly businessDay: string;
    readonly categoryId: string;
    readonly categoryName: string;
    readonly source: string;
    readonly amount: number;
    readonly voidOfId: string | null;
  }>;
  readonly expected: {
    readonly salesCount: number;
    readonly returnsCount: number;
    readonly salesTotal: number;
    readonly returnsTotal: number;
    readonly netSalesTotal: number;
    readonly taxTotal: number;
    readonly netRevenueExVat: number;
    readonly costTotal: number;
    readonly grossProfit: number;
    readonly expensesTotal: number;
    readonly netProfit: number;
  };
}

interface NetProfitVectorFile {
  readonly cases: ReadonlyArray<NetProfitVectorCase>;
}

const VECTORS_PATH = path.resolve(
  __dirname,
  "../../../shared/test-vectors/net-profit.json"
);
const VECTOR_FILE = JSON.parse(
  fs.readFileSync(VECTORS_PATH, "utf8")
) as NetProfitVectorFile;

const COMPANY_ID = "01J0000000C0MPANY000000001";
const DEVICE_ID = "01J0000000DEV1CE0000000001";
const CASHIER_ID = "01J0000000CASH1ER000000001";

describe("shared/test-vectors/net-profit.json (TAS2-48)", () => {
  for (const tc of VECTOR_FILE.cases) {
    it(`matches shared vector: ${tc.name}`, () => {
      const byDay = new Map<string, DailySummaryAccumulator>();
      let seq = 0;

      const getAcc = (businessDay: string): DailySummaryAccumulator => {
        const id = buildDailySummaryId(tc.branchId, businessDay);
        let acc = byDay.get(id);
        if (!acc) {
          acc = parseDailySummaryDoc(id, tc.branchId, businessDay);
          byDay.set(id, acc);
        }
        return acc;
      };

      for (const s of tc.sales) {
        seq++;
        const delta = deriveDailySummaryDeltaForDocument({
          companyId: COMPANY_ID,
          collection: "sales",
          docId: s.id,
          deviceId: DEVICE_ID,
          deviceSeq: seq,
          occurredAtMs: s.deviceTimeMs,
          businessDay: s.businessDay,
          data: {
            branchId: tc.branchId,
            createdBy: CASHIER_ID,
            subTotal: s.subTotal,
            discount: s.discount,
            tax: s.tax,
            total: s.total,
            changeDue: 0,
            items: s.items,
            payments: s.payments,
          },
        });
        expect(delta).not.toBeNull();
        const acc = getAcc(delta!.businessDay);
        applyDailySummaryDelta(acc, delta!);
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
          businessDay: r.businessDay,
          data: {
            branchId: tc.branchId,
            createdBy: CASHIER_ID,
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
        const acc = getAcc(delta!.businessDay);
        applyDailySummaryDelta(acc, delta!);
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
          businessDay: e.businessDay,
          data: {
            branchId: tc.branchId,
            createdBy: CASHIER_ID,
            categoryId: e.categoryId,
            source: e.source,
            amount: e.amount,
            voidOfId: e.voidOfId,
          },
        });
        expect(delta).not.toBeNull();
        const acc = getAcc(delta!.businessDay);
        applyDailySummaryDelta(acc, delta!);
      }

      let salesCount = 0;
      let returnsCount = 0;
      let salesTotal = 0;
      let returnsTotal = 0;
      let netSalesTotal = 0;
      let taxTotal = 0;
      let netRevenueExVat = 0;
      let costTotal = 0;
      let grossProfit = 0;
      let expensesTotal = 0;
      let netProfit = 0;

      for (const acc of byDay.values()) {
        const doc = buildDailySummaryDocPayload(acc, COMPANY_ID);
        expect(doc.netProfit).toBe(acc.grossProfit - acc.expensesTotal);
        salesCount += acc.salesCount;
        returnsCount += acc.returnsCount;
        salesTotal += acc.salesTotal;
        returnsTotal += acc.returnsTotal;
        netSalesTotal += acc.netSalesTotal;
        taxTotal += acc.taxTotal;
        netRevenueExVat += acc.netRevenueExVat;
        costTotal += acc.costTotal;
        grossProfit += acc.grossProfit;
        expensesTotal += acc.expensesTotal;
        netProfit += acc.netProfit;
      }

      expect({
        salesCount,
        returnsCount,
        salesTotal,
        returnsTotal,
        netSalesTotal,
        taxTotal,
        netRevenueExVat,
        costTotal,
        grossProfit,
        expensesTotal,
        netProfit,
      }).toEqual({
        salesCount: tc.expected.salesCount,
        returnsCount: tc.expected.returnsCount,
        salesTotal: tc.expected.salesTotal,
        returnsTotal: tc.expected.returnsTotal,
        netSalesTotal: tc.expected.netSalesTotal,
        taxTotal: tc.expected.taxTotal,
        netRevenueExVat: tc.expected.netRevenueExVat,
        costTotal: tc.expected.costTotal,
        grossProfit: tc.expected.grossProfit,
        expensesTotal: tc.expected.expensesTotal,
        netProfit: tc.expected.netProfit,
      });
    });
  }
});
