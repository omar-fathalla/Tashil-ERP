import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { beforeAll, beforeEach, describe, expect, it } from "vitest";
import { UlidFactory } from "../../src/core/ulid";
import { projectDeviceDocumentCore } from "../../src/projector/projectorEngine";
import { PROJECT_ID } from "../helpers/callable_client";

const ulids = new UlidFactory();
const COMPANY_ID = ulids.next();
const BRANCH_ID = ulids.next();
const DEVICE_ID = ulids.next();
const PRODUCT_ID = ulids.next();
const ACTOR_ID = ulids.next();
const UNIT_ID = ulids.next();

function ensureDb() {
  if (getApps().length === 0) {
    initializeApp({ projectId: PROJECT_ID });
  }
  return getFirestore();
}

describe("stockLevels.lastSaleAt projection (TAS2-27)", () => {
  const db = ensureDb();

  beforeAll(async () => {
    await db.doc(`companies/${COMPANY_ID}`).set({
      id: COMPANY_ID,
      code: "STK27",
      legalName: "Stock Test",
      tradeName: "Stock Test",
      modules: ["core", "sync_admin", "products", "inventory", "pos"],
    });
  });

  beforeEach(async () => {
    const levelRef = db.doc(
      `companies/${COMPANY_ID}/stockLevels/${BRANCH_ID}_${PRODUCT_ID}`
    );
    await levelRef.delete();
    await db
      .doc(`companies/${COMPANY_ID}/projectionState/${DEVICE_ID}`)
      .delete();
    await db.doc(`companies/${COMPANY_ID}/products/${PRODUCT_ID}`).set({
      id: PRODUCT_ID,
      name: "قهوة 250 جم",
      baseUnitId: UNIT_ID,
      sellingPrice: 12000,
      costPrice: 8000,
      trackStock: true,
      isActive: true,
      revision: 1,
    });
  });

  it("sets lastSaleAt on SALE movements and preserves it on non-sale movements", async () => {
    const openingMs = 1790000000000;
    const saleMs = 1795000000000;
    const wasteMs = 1796000000000;

    // Seq 1: OPENING -> lastSaleAt stays null
    const openingId = ulids.next();
    const openingDoc = {
      id: openingId,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      deviceSeq: 1,
      deviceTime: openingMs,
      businessDay: "20260921",
      createdBy: ACTOR_ID,
      items: [
        {
          lineNo: 1,
          productId: PRODUCT_ID,
          quantityMilli: 10000,
          unitCost: 8000,
        },
      ],
    };
    await db
      .doc(`companies/${COMPANY_ID}/openingBalances/${openingId}`)
      .set(openingDoc);
    await projectDeviceDocumentCore(db, {
      companyId: COMPANY_ID,
      collection: "openingBalances",
      docId: openingId,
      data: openingDoc,
    });

    const levelRef = db.doc(
      `companies/${COMPANY_ID}/stockLevels/${BRANCH_ID}_${PRODUCT_ID}`
    );
    let levelSnap = await levelRef.get();
    expect(levelSnap.data()?.quantityMilli).toBe(10000);
    expect(levelSnap.data()?.lastSaleAt).toBeNull();

    // Seq 2: SALE -> updates lastSaleAt to saleMs
    const saleId = ulids.next();
    const saleDoc = {
      id: saleId,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      deviceSeq: 2,
      deviceTime: saleMs,
      businessDay: "20261118",
      createdBy: ACTOR_ID,
      subTotal: 24000,
      discount: 0,
      tax: 0,
      total: 24000,
      paidTotal: 24000,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: PRODUCT_ID,
          baseQuantityMilli: 2000,
          quantityMilli: 2000,
          unitCost: 8000,
          lineTotal: 24000,
        },
      ],
      payments: [{ method: "cash", amount: 24000 }],
    };
    await db.doc(`companies/${COMPANY_ID}/sales/${saleId}`).set(saleDoc);
    await projectDeviceDocumentCore(db, {
      companyId: COMPANY_ID,
      collection: "sales",
      docId: saleId,
      data: saleDoc,
    });

    levelSnap = await levelRef.get();
    expect(levelSnap.data()?.quantityMilli).toBe(8000);
    expect((levelSnap.data()?.lastSaleAt as Timestamp).toMillis()).toBe(saleMs);

    // Seq 3: WASTE -> preserves lastSaleAt = saleMs (does NOT overwrite with wasteMs)
    const wasteId = ulids.next();
    const wasteDoc = {
      id: wasteId,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      deviceSeq: 3,
      deviceTime: wasteMs,
      businessDay: "20261130",
      createdBy: ACTOR_ID,
      reason: "تالف",
      items: [
        {
          lineNo: 1,
          productId: PRODUCT_ID,
          quantityMilli: 1000,
          unitCost: 8000,
        },
      ],
    };
    await db.doc(`companies/${COMPANY_ID}/stockWaste/${wasteId}`).set(wasteDoc);
    await projectDeviceDocumentCore(db, {
      companyId: COMPANY_ID,
      collection: "stockWaste",
      docId: wasteId,
      data: wasteDoc,
    });

    levelSnap = await levelRef.get();
    expect(levelSnap.data()?.quantityMilli).toBe(7000);
    expect((levelSnap.data()?.lastSaleAt as Timestamp).toMillis()).toBe(saleMs);
  });
});
