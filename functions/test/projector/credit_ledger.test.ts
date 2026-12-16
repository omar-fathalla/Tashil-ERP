import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { UlidFactory } from "../../src/core/ulid";
import {
  projectDeviceDocumentCore,
  rebuildCompanyStockLevels,
} from "../../src/projector/projectorEngine";
import {
  buildPartyBalanceId,
  derivePartyLedgerEntriesForDocument,
} from "../../src/projector/registry";
import { PROJECT_ID } from "../helpers/callable_client";

interface VectorEntryExpectation {
  entryId: string;
  partyType: "customer" | "supplier";
  sourceType: string;
  debit: number;
  credit: number;
  deltaBalance: number;
}

interface VectorEntry {
  label: string;
  collection: string;
  docId: string;
  deviceSeq: number;
  data: Record<string, unknown>;
  expectedEntry: VectorEntryExpectation | null;
}

interface CreditLedgerVectors {
  version: number;
  customerLedgerScenario: {
    customerId: string;
    entries: VectorEntry[];
    expectedFinalBalance: number;
    offlineCutoffCheck: {
      cachedServerBalance: number;
      cachedAppliedSeq: number;
      expectedEffectiveBalance: number;
    };
  };
  supplierLedgerScenario: {
    supplierId: string;
    entries: VectorEntry[];
    expectedFinalBalance: number;
    offlineCutoffCheck: {
      cachedServerBalance: number;
      cachedAppliedSeq: number;
      expectedEffectiveBalance: number;
    };
  };
  creditLimitCases: Array<{
    label: string;
    currentBalance: number;
    newCreditAmount: number;
    creditLimit: number;
    expectedProjectedBalance: number;
    expectedIsOverLimit: boolean;
    expectedExceededBy: number;
  }>;
}

const VECTORS_PATH = resolve(
  __dirname,
  "../../../shared/test-vectors/credit-ledger.json"
);
const vectors = JSON.parse(
  readFileSync(VECTORS_PATH, "utf8")
) as CreditLedgerVectors;

describe("Credit ledger derivation & shared test vectors (TAS2-39)", () => {
  const ulids = new UlidFactory();
  const companyId = ulids.next();
  const deviceId = ulids.next();
  const occurredAtMs = Date.parse("2026-12-16T12:00:00.000Z");

  it("matches every customer ledger vector in shared/test-vectors/credit-ledger.json", () => {
    const scenario = vectors.customerLedgerScenario;
    let runningBalance = 0;

    for (const item of scenario.entries) {
      const derived = derivePartyLedgerEntriesForDocument({
        companyId,
        collection: item.collection,
        docId: item.docId,
        deviceId,
        deviceSeq: item.deviceSeq,
        occurredAtMs,
        businessDay: "20261216",
        data: item.data,
      });

      if (item.expectedEntry === null) {
        expect(derived, item.label).toEqual([]);
        continue;
      }

      expect(derived, item.label).toHaveLength(1);
      const entry = derived[0]!;
      expect(entry.entryId, item.label).toBe(item.expectedEntry.entryId);
      expect(entry.partyType, item.label).toBe(item.expectedEntry.partyType);
      expect(entry.partyId, item.label).toBe(scenario.customerId);
      expect(entry.partyBalanceId, item.label).toBe(
        buildPartyBalanceId("customer", scenario.customerId)
      );
      expect(entry.sourceType, item.label).toBe(item.expectedEntry.sourceType);
      expect(entry.debit, item.label).toBe(item.expectedEntry.debit);
      expect(entry.credit, item.label).toBe(item.expectedEntry.credit);
      expect(entry.deltaBalance, item.label).toBe(
        item.expectedEntry.deltaBalance
      );
      runningBalance += entry.deltaBalance;
    }

    expect(runningBalance).toBe(scenario.expectedFinalBalance);

    // Offline cutoff invariant: cached server balance at appliedSeq + unprojected local deltas
    const cutoff = scenario.offlineCutoffCheck;
    let effective = cutoff.cachedServerBalance;
    for (const item of scenario.entries) {
      if (item.deviceSeq <= cutoff.cachedAppliedSeq) continue;
      const derived = derivePartyLedgerEntriesForDocument({
        companyId,
        collection: item.collection,
        docId: item.docId,
        deviceId,
        deviceSeq: item.deviceSeq,
        occurredAtMs,
        businessDay: "20261216",
        data: item.data,
      });
      for (const e of derived) {
        effective += e.deltaBalance;
      }
    }
    expect(effective).toBe(cutoff.expectedEffectiveBalance);
  });

  it("matches every supplier ledger vector in shared/test-vectors/credit-ledger.json", () => {
    const scenario = vectors.supplierLedgerScenario;
    let runningBalance = 0;

    for (const item of scenario.entries) {
      const derived = derivePartyLedgerEntriesForDocument({
        companyId,
        collection: item.collection,
        docId: item.docId,
        deviceId,
        deviceSeq: item.deviceSeq,
        occurredAtMs,
        businessDay: "20261216",
        data: item.data,
      });

      if (item.expectedEntry === null) {
        expect(derived, item.label).toEqual([]);
        continue;
      }

      expect(derived, item.label).toHaveLength(1);
      const entry = derived[0]!;
      expect(entry.entryId, item.label).toBe(item.expectedEntry.entryId);
      expect(entry.partyType, item.label).toBe(item.expectedEntry.partyType);
      expect(entry.partyId, item.label).toBe(scenario.supplierId);
      expect(entry.sourceType, item.label).toBe(item.expectedEntry.sourceType);
      expect(entry.debit, item.label).toBe(item.expectedEntry.debit);
      expect(entry.credit, item.label).toBe(item.expectedEntry.credit);
      expect(entry.deltaBalance, item.label).toBe(
        item.expectedEntry.deltaBalance
      );
      runningBalance += entry.deltaBalance;
    }

    expect(runningBalance).toBe(scenario.expectedFinalBalance);
  });

  it("ignores cash_customer and fallback refundMethod without refunds array", () => {
    const cashCustomerSale = derivePartyLedgerEntriesForDocument({
      companyId,
      collection: "sales",
      docId: ulids.next(),
      deviceId,
      deviceSeq: 1,
      occurredAtMs,
      businessDay: "20261216",
      data: {
        branchId: ulids.next(),
        customerId: "cash_customer",
        total: 5000,
        payments: [{ lineNo: 1, method: "credit", amount: 5000 }],
      },
    });
    expect(cashCustomerSale).toEqual([]);

    const custId = ulids.next();
    const retId = ulids.next();
    const legacyCreditReturn = derivePartyLedgerEntriesForDocument({
      companyId,
      collection: "saleReturns",
      docId: retId,
      deviceId,
      deviceSeq: 2,
      occurredAtMs,
      businessDay: "20261216",
      data: {
        branchId: ulids.next(),
        customerId: custId,
        refundMethod: "credit",
        total: 2500,
      },
    });
    expect(legacyCreditReturn).toHaveLength(1);
    expect(legacyCreditReturn[0]!.credit).toBe(2500);
    expect(legacyCreditReturn[0]!.deltaBalance).toBe(-2500);
  });
});

const hasFirestoreEmulator = Boolean(process.env.FIRESTORE_EMULATOR_HOST);

describe.skipIf(!hasFirestoreEmulator)(
  "Credit ledger Firestore projector & rebuild integration (TAS2-39)",
  () => {
    const ulids = new UlidFactory();
    let db: FirebaseFirestore.Firestore;

    beforeAll(() => {
      if (getApps().length === 0) {
        initializeApp({ projectId: PROJECT_ID });
      }
      db = getFirestore();
    });

    it("projects customer credit sales/returns + supplier credit purchases atomically with lastSeqByDevice, idempotency, and deterministic rebuild", async () => {
      const companyId = ulids.next();
      const branchId = ulids.next();
      const deviceId = ulids.next();
      const customerId = ulids.next();
      const supplierId = ulids.next();
      const productId = ulids.next();
      const cashierId = ulids.next();
      const baseMs = Date.parse("2026-12-16T10:00:00.000Z");

      // Seed tracked product so stock projection also runs cleanly in same tx
      await db.doc(`companies/${companyId}/products/${productId}`).set({
        id: productId,
        companyId,
        name: "شاي 250 جم",
        trackStock: true,
        costPrice: 3000,
        revision: 1,
      });

      const purchaseId = ulids.next();
      const sale1Id = ulids.next();
      const sale2Id = ulids.next();
      const saleReturnId = ulids.next();
      const receiptVoucherId = ulids.next();
      const paymentVoucherId = ulids.next();

      const purchaseData: Record<string, unknown> = {
        id: purchaseId,
        companyId,
        branchId,
        deviceId,
        deviceSeq: 1,
        deviceTime: baseMs,
        businessDay: "20261216",
        createdBy: cashierId,
        supplierId,
        paymentMethod: "credit",
        total: 50000,
        lines: [
          {
            lineNo: 1,
            productId,
            quantityMilli: 10000,
            baseQuantityMilli: 10000,
            unitCost: 5000,
          },
        ],
      };

      const sale1Data: Record<string, unknown> = {
        id: sale1Id,
        companyId,
        branchId,
        deviceId,
        deviceSeq: 2,
        deviceTime: baseMs + 60_000,
        businessDay: "20261216",
        createdBy: cashierId,
        customerId,
        total: 15000,
        subTotal: 15000,
        discount: 0,
        tax: 0,
        paidTotal: 15000,
        changeDue: 0,
        payments: [{ lineNo: 1, method: "credit", amount: 15000 }],
        items: [
          {
            lineNo: 1,
            productId,
            quantityMilli: 2000,
            baseQuantityMilli: 2000,
            unitCost: 5000,
            lineTotal: 15000,
          },
        ],
      };

      const sale2Data: Record<string, unknown> = {
        id: sale2Id,
        companyId,
        branchId,
        deviceId,
        deviceSeq: 3,
        deviceTime: baseMs + 120_000,
        businessDay: "20261216",
        createdBy: cashierId,
        customerId,
        total: 10000,
        subTotal: 10000,
        discount: 0,
        tax: 0,
        paidTotal: 10000,
        changeDue: 0,
        payments: [
          { lineNo: 1, method: "cash", amount: 6000 },
          { lineNo: 2, method: "credit", amount: 4000 },
        ],
        items: [
          {
            lineNo: 1,
            productId,
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitCost: 5000,
            lineTotal: 10000,
          },
        ],
      };

      const saleReturnData: Record<string, unknown> = {
        id: saleReturnId,
        companyId,
        branchId,
        deviceId,
        deviceSeq: 4,
        deviceTime: baseMs + 180_000,
        businessDay: "20261216",
        createdBy: cashierId,
        customerId,
        saleId: sale2Id,
        kind: "void",
        restock: true,
        refundMethod: "cash",
        total: 10000,
        refunds: [
          { method: "cash", amount: 6000 },
          { method: "credit", amount: 4000 },
        ],
        items: [
          {
            lineNo: 1,
            productId,
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitCost: 5000,
            lineTotal: 10000,
          },
        ],
      };

      const receiptVoucherData: Record<string, unknown> = {
        id: receiptVoucherId,
        voucherNo: "RCV-D1-00005",
        companyId,
        branchId,
        deviceId,
        deviceSeq: 5,
        deviceTime: baseMs + 240_000,
        businessDay: "20261216",
        createdBy: cashierId,
        kind: "receipt",
        customerId,
        supplierId: null,
        amount: 5000,
        method: "cash",
      };

      const paymentVoucherData: Record<string, unknown> = {
        id: paymentVoucherId,
        voucherNo: "PAY-D1-00006",
        companyId,
        branchId,
        deviceId,
        deviceSeq: 6,
        deviceTime: baseMs + 300_000,
        businessDay: "20261216",
        createdBy: cashierId,
        kind: "payment",
        customerId: null,
        supplierId,
        amount: 20000,
        method: "cash",
      };

      // Write source documents into Firestore (simulating syncPush)
      await Promise.all([
        db.doc(`companies/${companyId}/purchases/${purchaseId}`).set(purchaseData),
        db.doc(`companies/${companyId}/sales/${sale1Id}`).set(sale1Data),
        db.doc(`companies/${companyId}/sales/${sale2Id}`).set(sale2Data),
        db
          .doc(`companies/${companyId}/saleReturns/${saleReturnId}`)
          .set(saleReturnData),
        db
          .doc(`companies/${companyId}/vouchers/${receiptVoucherId}`)
          .set(receiptVoucherData),
        db
          .doc(`companies/${companyId}/vouchers/${paymentVoucherId}`)
          .set(paymentVoucherData),
      ]);

      // Deliver seq 3 out-of-order BEFORE seq 1 & 2, then seq 1, 2, 4, 5, 6
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "sales",
        docId: sale2Id,
        data: sale2Data,
      });
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "purchases",
        docId: purchaseId,
        data: purchaseData,
      });
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "sales",
        docId: sale1Id,
        data: sale1Data,
      });
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "saleReturns",
        docId: saleReturnId,
        data: saleReturnData,
      });
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "vouchers",
        docId: receiptVoucherId,
        data: receiptVoucherData,
      });
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "vouchers",
        docId: paymentVoucherId,
        data: paymentVoucherData,
      });

      // Re-projecting sale1Id and receiptVoucherId must be 100% idempotent
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "sales",
        docId: sale1Id,
        data: sale1Data,
      });
      await projectDeviceDocumentCore(db, {
        companyId,
        collection: "vouchers",
        docId: receiptVoucherId,
        data: receiptVoucherData,
      });

      const custBalSnap = await db
        .doc(`companies/${companyId}/partyBalances/customer_${customerId}`)
        .get();
      expect(custBalSnap.exists).toBe(true);
      // 15000 + 4000 - 4000 - 5000 = 10000
      expect(custBalSnap.data()?.balance).toBe(10000);
      expect(custBalSnap.data()?.lastSeqByDevice).toEqual({ [deviceId]: 5 });

      const suppBalSnap = await db
        .doc(`companies/${companyId}/partyBalances/supplier_${supplierId}`)
        .get();
      expect(suppBalSnap.exists).toBe(true);
      // -50000 + 20000 = -30000
      expect(suppBalSnap.data()?.balance).toBe(-30000);
      expect(suppBalSnap.data()?.lastSeqByDevice).toEqual({ [deviceId]: 6 });

      // Account entries exist with deterministic IDs
      const [e1, e2, e3, e4, e5, e6] = await Promise.all([
        db.doc(`companies/${companyId}/accountEntries/PURCHASE_${purchaseId}`).get(),
        db.doc(`companies/${companyId}/accountEntries/SALE_${sale1Id}`).get(),
        db.doc(`companies/${companyId}/accountEntries/SALE_${sale2Id}`).get(),
        db
          .doc(`companies/${companyId}/accountEntries/SALE_RETURN_${saleReturnId}`)
          .get(),
        db
          .doc(`companies/${companyId}/accountEntries/VOUCHER_${receiptVoucherId}`)
          .get(),
        db
          .doc(`companies/${companyId}/accountEntries/VOUCHER_${paymentVoucherId}`)
          .get(),
      ]);
      expect(e1.exists && e1.data()?.credit === 50000).toBe(true);
      expect(e2.exists && e2.data()?.debit === 15000).toBe(true);
      expect(e3.exists && e3.data()?.debit === 4000).toBe(true);
      expect(e4.exists && e4.data()?.credit === 4000).toBe(true);
      expect(e5.exists && e5.data()?.credit === 5000).toBe(true);
      expect(e6.exists && e6.data()?.debit === 20000).toBe(true);

      // Full rebuild wipes and reproduces identical balances & entries
      await rebuildCompanyStockLevels(db, companyId);

      const rebuiltCust = await db
        .doc(`companies/${companyId}/partyBalances/customer_${customerId}`)
        .get();
      const rebuiltSupp = await db
        .doc(`companies/${companyId}/partyBalances/supplier_${supplierId}`)
        .get();
      expect(rebuiltCust.data()?.balance).toBe(10000);
      expect(rebuiltCust.data()?.lastSeqByDevice).toEqual({ [deviceId]: 5 });
      expect(rebuiltSupp.data()?.balance).toBe(-30000);
      expect(rebuiltSupp.data()?.lastSeqByDevice).toEqual({ [deviceId]: 6 });
    });
  }
);
