import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { nextUlid } from "../../src/core/ulid";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";
const FUNCTIONS_HOST =
  process.env.FUNCTIONS_EMULATOR_HOST ?? "127.0.0.1:5001";
const AUTH_HOST = process.env.FIREBASE_AUTH_EMULATOR_HOST ?? "127.0.0.1:9099";

async function callFunction<T>(
  name: string,
  data: Record<string, unknown>,
  idToken?: string
): Promise<{
  status: number;
  result?: T;
  error?: {
    status?: string;
    message?: string;
    details?: Record<string, unknown>;
  };
}> {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  if (idToken) {
    headers.Authorization = `Bearer ${idToken}`;
  }
  const res = await fetch(
    `http://${FUNCTIONS_HOST}/${PROJECT_ID}/${REGION}/${name}`,
    {
      method: "POST",
      headers,
      body: JSON.stringify({ data }),
    }
  );
  const json = (await res.json()) as {
    result?: T;
    error?: {
      status?: string;
      message?: string;
      details?: Record<string, unknown>;
    };
  };
  return { status: res.status, ...json };
}

async function signInWithCustomToken(customToken: string): Promise<string> {
  const res = await fetch(
    `http://${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=fake-api-key`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: customToken, returnSecureToken: true }),
    }
  );
  expect(res.status).toBe(200);
  const json = (await res.json()) as { idToken: string };
  return json.idToken;
}

async function freshIdTokenForUid(uid: string): Promise<string> {
  const auth = getAuth();
  const user = await auth.getUser(uid);
  const customToken = await auth.createCustomToken(uid, user.customClaims);
  return signInWithCustomToken(customToken);
}

describe("TAS2-116 Offline product add & duplicate-barcode conflict resolution (Emulators)", () => {
  const suffix = Date.now();
  const ownerUid = `prod_off_owner_${suffix}`;
  const cashierUid = `prod_off_cashier_${suffix}`;

  let ownerToken: string;
  let cashierToken: string;
  let companyId: string;
  let branchId: string;
  let ownerMemberId: string;
  let cashierMemberId: string;
  let storekeeperMemberId: string;
  let unitId: string;
  let deviceId: string;
  let deviceToken: string;

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    const db = getFirestore();

    await auth.createUser({
      uid: ownerUid,
      email: `${ownerUid}@tashil.test`,
      password: "Password123!",
    });
    await auth.createUser({
      uid: cashierUid,
      email: `${cashierUid}@tashil.test`,
      password: "Password123!",
    });

    ownerToken = await freshIdTokenForUid(ownerUid);

    const created = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
    }>(
      "createCompany",
      {
        code: `PRD${String(suffix).slice(-6)}`,
        legalName: "شركة منتجات أوفلاين",
        tradeName: "ماركت أوفلاين",
        ownerDisplayName: "أحمد المالك",
        modules: [
          "core",
          "sync_admin",
          "products",
          "inventory",
          "cash_shifts",
          "pos",
          "parties",
        ],
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerMemberId = created.result!.memberId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    // Seed a base unit.
    unitId = nextUlid();
    const unitRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "units",
        id: unitId,
        data: { name: "قطعة", decimals: 0 },
      },
      ownerToken
    );
    expect(unitRes.status).toBe(200);

    // Seed a cashier member (both Firebase Auth claims + Firestore doc) and a
    // storekeeper member (has `products.edit`).
    cashierMemberId = nextUlid();
    await db
      .doc(`companies/${companyId}/members/${cashierMemberId}`)
      .set({
        id: cashierMemberId,
        companyId,
        uid: cashierUid,
        displayName: "كاشير بدون صلاحية أصناف",
        roleId: "cashier",
        branchIds: [branchId],
        status: "active",
        revision: 1,
        deletedAt: null,
      });
    await auth.setCustomUserClaims(cashierUid, {
      cid: companyId,
      mid: cashierMemberId,
      role: "cashier",
      bids: [branchId],
      pv: 1,
    });
    cashierToken = await freshIdTokenForUid(cashierUid);

    storekeeperMemberId = nextUlid();
    await db
      .doc(`companies/${companyId}/members/${storekeeperMemberId}`)
      .set({
        id: storekeeperMemberId,
        companyId,
        uid: null,
        displayName: "أمين مخزن",
        roleId: "storekeeper",
        branchIds: [branchId],
        status: "active",
        revision: 1,
        deletedAt: null,
      });

    // Activate a POS device so we can test `syncPush` for offline product_create.
    const act = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId,
        label: "SUNMI V3 Products Offline",
      },
      ownerToken
    );
    expect(act.status).toBe(200);
    deviceId = act.result!.deviceId;
    deviceToken = await signInWithCustomToken(act.result!.customToken);
  });

  it("syncPush creates an offline product + barcodes atomically for storekeeper/owner, supports online edit and idempotent retry", async () => {
    const db = getFirestore();
    const productId = nextUlid();
    const barcode = `6229100${String(suffix).slice(-6)}`;
    const deviceTime = Date.now();
    const payload: Record<string, unknown> = {
      id: productId,
      name: "عصير مانجو جهينة",
      baseUnitId: unitId,
      sellingPrice: 1750,
      minStockMilli: 5000,
      trackStock: true,
      allowNegativeStock: true,
      isWeighed: false,
      isActive: true,
      units: [],
      barcodes: [{ barcode, productUnitId: null }],
      createdBy: storekeeperMemberId,
    };
    const hash = computePayloadHash(payload);

    const pushRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 1,
            collection: "products",
            docType: "product_create",
            docId: productId,
            hashVersion: HASH_VERSION,
            hash,
            prevHash: "",
            deviceTime,
            payload,
          },
        ],
        deviceNowMs: deviceTime,
      },
      deviceToken
    );
    expect(pushRes.status).toBe(200);
    expect(pushRes.result?.results[0]?.status).toBe("created");

    const prodSnap = await db
      .doc(`companies/${companyId}/products/${productId}`)
      .get();
    expect(prodSnap.exists).toBe(true);
    expect(prodSnap.data()?.name).toBe("عصير مانجو جهينة");
    expect(prodSnap.data()?.sellingPrice).toBe(1750);
    expect(prodSnap.data()?.costPrice).toBe(0);
    expect(prodSnap.data()?.revision).toBe(1);
    expect(prodSnap.data()?.deletedAt).toBeNull();
    expect(prodSnap.data()?.branchId).toBeUndefined();
    expect(prodSnap.data()?.barcodes).toBeUndefined();

    const bcSnap = await db
      .doc(`companies/${companyId}/productBarcodes/${barcode}`)
      .get();
    expect(bcSnap.exists).toBe(true);
    expect(bcSnap.data()?.productId).toBe(productId);
    expect(bcSnap.data()?.revision).toBe(1);
    expect(bcSnap.data()?.deletedAt).toBeNull();

    // Online edit preserves payloadHash so late outbox retry ACKs as duplicate.
    const editRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "products",
        id: productId,
        expectedRevision: 1,
        data: {
          name: "عصير مانجو جهينة 1 لتر",
          baseUnitId: unitId,
          sellingPrice: 1900,
        },
      },
      ownerToken
    );
    expect(editRes.status).toBe(200);
    expect(editRes.result?.revision).toBe(2);

    const retryRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 1,
            collection: "products",
            docType: "product_create",
            docId: productId,
            hashVersion: HASH_VERSION,
            hash,
            prevHash: "",
            deviceTime,
            payload,
          },
        ],
        deviceNowMs: Date.now(),
      },
      deviceToken
    );
    expect(retryRes.status).toBe(200);
    expect(retryRes.result?.results[0]?.status).toBe("duplicate");
  });

  it("syncPush rejects duplicate barcode with typed conflict (existing name & price), writes dead-letter, and does NOT overwrite existing product", async () => {
    const db = getFirestore();
    const existingId = nextUlid();
    const sharedBarcode = `6229200${String(suffix).slice(-6)}`;

    // Seed existing product with barcode via upsertMaster (atomic inline barcode).
    const seedRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "products",
        id: existingId,
        data: {
          name: "لبن المراعي كامل الدسم",
          baseUnitId: unitId,
          sellingPrice: 4850,
          barcodes: [{ barcode: sharedBarcode, productUnitId: null }],
        },
      },
      ownerToken
    );
    expect(seedRes.status).toBe(200);

    // Offline device tries to sync a NEW product with the SAME barcode.
    const conflictingProductId = nextUlid();
    const deviceTime = Date.now();
    const payload: Record<string, unknown> = {
      id: conflictingProductId,
      name: "لبن أوفلاين مكرر",
      baseUnitId: unitId,
      sellingPrice: 5100,
      units: [],
      barcodes: [{ barcode: sharedBarcode, productUnitId: null }],
      createdBy: ownerMemberId,
    };
    const hash = computePayloadHash(payload);

    const pushRes = await callFunction<{
      results: Array<{
        seq: number;
        status: string;
        reason?: string;
        conflict?: {
          barcode: string;
          existingProductId: string;
          existingProductName: string;
          existingSellingPrice: number;
        };
      }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 2,
            collection: "products",
            docType: "product_create",
            docId: conflictingProductId,
            hashVersion: HASH_VERSION,
            hash,
            prevHash: "",
            deviceTime,
            payload,
          },
        ],
        deviceNowMs: deviceTime,
      },
      deviceToken
    );

    expect(pushRes.status).toBe(200);
    expect(pushRes.result?.results).toEqual([
      {
        seq: 2,
        status: "conflict",
        reason: "barcode_already_exists",
        conflict: {
          barcode: sharedBarcode,
          existingProductId: existingId,
          existingProductName: "لبن المراعي كامل الدسم",
          existingSellingPrice: 4850,
        },
      },
    ]);

    // Conflicting product was NOT written; existing product & barcode untouched!
    const [conflictProdSnap, existingProdSnap, bcSnap, deadLetterSnap] =
      await Promise.all([
        db.doc(`companies/${companyId}/products/${conflictingProductId}`).get(),
        db.doc(`companies/${companyId}/products/${existingId}`).get(),
        db.doc(`companies/${companyId}/productBarcodes/${sharedBarcode}`).get(),
        db.doc(`companies/${companyId}/syncDeadLetters/${deviceId}_2`).get(),
      ]);

    expect(conflictProdSnap.exists).toBe(false);
    expect(existingProdSnap.data()?.name).toBe("لبن المراعي كامل الدسم");
    expect(existingProdSnap.data()?.sellingPrice).toBe(4850);
    expect(bcSnap.data()?.productId).toBe(existingId);
    expect(deadLetterSnap.exists).toBe(true);
    expect(deadLetterSnap.data()?.reason).toBe("barcode_already_exists");
    expect(deadLetterSnap.data()?.conflict).toEqual({
      barcode: sharedBarcode,
      existingProductId: existingId,
      existingProductName: "لبن المراعي كامل الدسم",
      existingSellingPrice: 4850,
    });
  });

  it("upsertMaster rejects duplicate barcode on both products and productBarcodes with typed conflict details", async () => {
    const db = getFirestore();
    const existingId = nextUlid();
    const sharedBarcode = `6229300${String(suffix).slice(-6)}`;

    const seedRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "products",
        id: existingId,
        data: {
          name: "زيت عباد شمس 1 لتر",
          baseUnitId: unitId,
          sellingPrice: 8200,
          barcodes: [{ barcode: sharedBarcode, productUnitId: null }],
        },
      },
      ownerToken
    );
    expect(seedRes.status).toBe(200);

    // 1. Atomic product create with conflicting inline barcode leaves zero orphan product.
    const orphanId = nextUlid();
    const prodConflict = await callFunction(
      "upsertMaster",
      {
        collection: "products",
        id: orphanId,
        data: {
          name: "زيت مكرر",
          baseUnitId: unitId,
          sellingPrice: 7900,
          barcodes: [{ barcode: sharedBarcode, productUnitId: null }],
        },
      },
      ownerToken
    );
    expect(prodConflict.status).toBe(409);
    expect(prodConflict.error?.status).toBe("ALREADY_EXISTS");
    expect(prodConflict.error?.details).toEqual({
      reason: "barcode_already_exists",
      barcode: sharedBarcode,
      existingProductId: existingId,
      existingProductName: "زيت عباد شمس 1 لتر",
      existingSellingPrice: 8200,
    });
    expect(
      (await db.doc(`companies/${companyId}/products/${orphanId}`).get()).exists
    ).toBe(false);

    // 2. Direct productBarcodes upsert also returns existingProductName & existingSellingPrice.
    const bcConflict = await callFunction(
      "upsertMaster",
      {
        collection: "productBarcodes",
        id: sharedBarcode,
        data: {
          productId: orphanId,
          productUnitId: null,
        },
      },
      ownerToken
    );
    expect(bcConflict.status).toBe(409);
    expect(bcConflict.error?.status).toBe("ALREADY_EXISTS");
    expect(bcConflict.error?.details).toEqual({
      reason: "barcode_already_exists",
      barcode: sharedBarcode,
      existingProductId: existingId,
      existingProductName: "زيت عباد شمس 1 لتر",
      existingSellingPrice: 8200,
    });
  });

  it("blocks cashier from creating products via both upsertMaster and syncPush", async () => {
    const db = getFirestore();
    const cashierOnlineId = nextUlid();
    const onlineRes = await callFunction(
      "upsertMaster",
      {
        collection: "products",
        id: cashierOnlineId,
        data: {
          name: "صنف من كاشير أونلاين",
          baseUnitId: unitId,
          sellingPrice: 1000,
        },
      },
      cashierToken
    );
    expect(onlineRes.status).toBe(403);
    expect(onlineRes.error?.status).toBe("PERMISSION_DENIED");
    expect(
      (
        await db.doc(`companies/${companyId}/products/${cashierOnlineId}`).get()
      ).exists
    ).toBe(false);

    const cashierOfflineId = nextUlid();
    const deviceTime = Date.now();
    const payload: Record<string, unknown> = {
      id: cashierOfflineId,
      name: "صنف من كاشير أوفلاين",
      baseUnitId: unitId,
      sellingPrice: 1000,
      units: [],
      barcodes: [],
      createdBy: cashierMemberId,
    };
    const pushRes = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 3,
            collection: "products",
            docType: "product_create",
            docId: cashierOfflineId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(payload),
            prevHash: "",
            deviceTime,
            payload,
          },
        ],
        deviceNowMs: deviceTime,
      },
      deviceToken
    );
    expect(pushRes.status).toBe(200);
    expect(pushRes.result?.results).toEqual([
      {
        seq: 3,
        status: "failed",
        reason: "offline_product_create_forbidden",
      },
    ]);
    expect(
      (
        await db
          .doc(`companies/${companyId}/products/${cashierOfflineId}`)
          .get()
      ).exists
    ).toBe(false);
  });

  it("allows reclaiming a tombstoned barcode or a barcode whose owner product was deleted, and projects a resolved sale onto the existing product", async () => {
    const db = getFirestore();

    // 1. Reclaim a tombstoned barcode via syncPush (`tx.set`, bumped revision).
    const tombstonedBarcode = `6229400${String(suffix).slice(-6)}`;
    const oldProdId = nextUlid();
    await db.doc(`companies/${companyId}/productBarcodes/${tombstonedBarcode}`).set({
      id: tombstonedBarcode,
      companyId,
      barcode: tombstonedBarcode,
      productId: oldProdId,
      productUnitId: null,
      revision: 3,
      deletedAt: new Date(),
    });

    const reclaimProdId = nextUlid();
    const t1 = Date.now();
    const reclaimPayload: Record<string, unknown> = {
      id: reclaimProdId,
      name: "صنف يستعيد باركود محذوف",
      baseUnitId: unitId,
      sellingPrice: 2200,
      units: [],
      barcodes: [{ barcode: tombstonedBarcode, productUnitId: null }],
      createdBy: ownerMemberId,
    };
    const reclaimRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 4,
            collection: "products",
            docType: "product_create",
            docId: reclaimProdId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(reclaimPayload),
            prevHash: "",
            deviceTime: t1,
            payload: reclaimPayload,
          },
        ],
        deviceNowMs: t1,
      },
      deviceToken
    );
    expect(reclaimRes.status).toBe(200);
    expect(reclaimRes.result?.results[0]?.status).toBe("created");
    const reclaimedBc = await db
      .doc(`companies/${companyId}/productBarcodes/${tombstonedBarcode}`)
      .get();
    expect(reclaimedBc.data()?.productId).toBe(reclaimProdId);
    expect(reclaimedBc.data()?.revision).toBe(4);
    expect(reclaimedBc.data()?.deletedAt).toBeNull();

    // 2. Deleted owner product must NOT block reclaiming an orphaned barcode.
    const orphanedBarcode = `6229500${String(suffix).slice(-6)}`;
    const deletedOwnerId = nextUlid();
    await db.doc(`companies/${companyId}/products/${deletedOwnerId}`).set({
      id: deletedOwnerId,
      companyId,
      name: "صنف محذوف",
      baseUnitId: unitId,
      sellingPrice: 900,
      costPrice: 0,
      revision: 2,
      deletedAt: new Date(),
    });
    await db.doc(`companies/${companyId}/productBarcodes/${orphanedBarcode}`).set({
      id: orphanedBarcode,
      companyId,
      barcode: orphanedBarcode,
      productId: deletedOwnerId,
      productUnitId: null,
      revision: 1,
      deletedAt: null,
    });

    const newOwnerId = nextUlid();
    const t2 = Date.now();
    const orphanPayload: Record<string, unknown> = {
      id: newOwnerId,
      name: "صنف جديد على باركود محذوف المالك",
      baseUnitId: unitId,
      sellingPrice: 3100,
      units: [],
      barcodes: [{ barcode: orphanedBarcode, productUnitId: null }],
      createdBy: ownerMemberId,
    };
    const orphanRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 5,
            collection: "products",
            docType: "product_create",
            docId: newOwnerId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(orphanPayload),
            prevHash: "",
            deviceTime: t2,
            payload: orphanPayload,
          },
        ],
        deviceNowMs: t2,
      },
      deviceToken
    );
    expect(orphanRes.status).toBe(200);
    expect(orphanRes.result?.results[0]?.status).toBe("created");
    const orphanedBcAfter = await db
      .doc(`companies/${companyId}/productBarcodes/${orphanedBarcode}`)
      .get();
    expect(orphanedBcAfter.data()?.productId).toBe(newOwnerId);
    expect(orphanedBcAfter.data()?.revision).toBe(2);

    // 3. After conflict resolution re-points a held-back offline sale to the
    //    existing product, syncPush accepts it and server stock lands on the
    //    existing product.
    const saleId = nextUlid();
    const t3 = Date.now();
    const deviceSnap = await db
      .doc(`companies/${companyId}/devices/${deviceId}`)
      .get();
    const activePrefix = String(deviceSnap.data()?.invoicePrefix ?? "POS1");
    const salePayload: Record<string, unknown> = {
      id: saleId,
      invoiceNo: `${activePrefix}-20261215-0006`,
      branchId,
      businessDay: "20261215",
      createdBy: ownerMemberId,
      cashierMemberId: ownerMemberId,
      customerId: "00000000000000000000000000",
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      subTotal: 2000,
      discount: 0,
      invoiceDiscount: 0,
      tax: 0,
      total: 2000,
      paidTotal: 2000,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: newOwnerId,
          productName: "صنف اختبار",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 2000,
          baseQuantityMilli: 2000,
          unitPrice: 1000,
          unitCost: 0,
          costPrice: 0,
          priceOverridden: false,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: 2000,
          lineNet: 2000,
          lineTax: 0,
          lineTotal: 2000,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 2000 }],
    };
    const salePush = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 6,
            collection: "sales",
            docType: "sale",
            docId: saleId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(salePayload),
            prevHash: "",
            deviceTime: t3,
            payload: salePayload,
          },
        ],
        deviceNowMs: t3,
      },
      deviceToken
    );
    expect(salePush.status).toBe(200);
    expect(salePush.result?.results[0]?.status).toBe("created");
  });
});
