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
  error?: { status?: string; message?: string };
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
    error?: { status?: string; message?: string };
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

async function waitFor<T>(
  check: () => Promise<T | null>,
  timeoutMs = 10_000
): Promise<T> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const result = await check();
    if (result !== null) return result;
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error(`waitFor timed out after ${timeoutMs}ms`);
}

describe("Step 10 Receiving syncPush + projector weighted-average cost (TAS2-18, Emulators)", () => {
  const suffix = Date.now();
  const ownerUid = `recv_owner_${suffix}`;

  let ownerToken: string;
  let companyId: string;
  let branchId: string;
  let storekeeperMemberId: string;
  let cashierMemberId: string;
  let unitId: string;
  let productId: string;
  let cartonUnitId: string;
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
    ownerToken = await freshIdTokenForUid(ownerUid);

    const created = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
    }>(
      "createCompany",
      {
        code: `RCV${String(suffix).slice(-6)}`,
        legalName: "شركة استلام البضائع",
        tradeName: "سوبر ماركت الاستلام",
        ownerDisplayName: "أحمد المالك",
        modules: [
          "core",
          "sync_admin",
          "products",
          "inventory",
          "receiving",
          "parties",
        ],
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    unitId = nextUlid();
    await callFunction(
      "upsertMaster",
      {
        collection: "units",
        id: unitId,
        data: { name: "قطعة", decimals: 0 },
      },
      ownerToken
    );

    productId = nextUlid();
    cartonUnitId = nextUlid();
    const prodRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "products",
        id: productId,
        data: {
          name: "لبن جهينة 1 لتر",
          baseUnitId: unitId,
          sellingPrice: 4500,
          units: [
            {
              id: cartonUnitId,
              name: "كرتونة 12",
              factorMilli: 12000,
              sellingPrice: 52000,
              isDefaultSale: false,
              isDefaultPurchase: true,
            },
          ],
        },
      },
      ownerToken
    );
    expect(prodRes.status).toBe(200);

    storekeeperMemberId = nextUlid();
    await db
      .doc(`companies/${companyId}/members/${storekeeperMemberId}`)
      .set({
        id: storekeeperMemberId,
        companyId,
        uid: null,
        displayName: "أمين المخزن",
        roleId: "storekeeper",
        branchIds: [branchId],
        status: "active",
        revision: 1,
        deletedAt: null,
      });

    cashierMemberId = nextUlid();
    await db
      .doc(`companies/${companyId}/members/${cashierMemberId}`)
      .set({
        id: cashierMemberId,
        companyId,
        uid: null,
        displayName: "كاشير",
        roleId: "cashier",
        branchIds: [branchId],
        status: "active",
        revision: 1,
        deletedAt: null,
      });

    const act = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      { branchId, label: "SUNMI V3 Receiving" },
      ownerToken
    );
    expect(act.status).toBe(200);
    deviceToken = await signInWithCustomToken(act.result!.customToken);
  });

  it("projects carton purchase (factor 12 -> +12x base units) and updates weighted-average costPrice + product revision across sequential purchases", async () => {
    const db = getFirestore();

    // Purchase 1 (oldQty == 0): 1 carton (factor 12 -> 12 base units = 12000)
    // @ 120.00 EGP/carton (12000 piastres -> 1000 piastres/base unit).
    const p1Id = nextUlid();
    const t1 = Date.now();
    const p1Payload: Record<string, unknown> = {
      id: p1Id,
      purchaseNo: `PUR-D1-00001`,
      branchId,
      createdBy: storekeeperMemberId,
      supplierName: "مورد الألبان",
      paymentMethod: "cash",
      subTotal: 12000,
      discount: 0,
      tax: 0,
      total: 12000,
      lines: [
        {
          lineNo: 1,
          productId,
          productName: "لبن جهينة 1 لتر",
          productUnitId: cartonUnitId,
          unitName: "كرتونة 12",
          unitFactorMilli: 12000,
          quantityMilli: 1000,
          baseQuantityMilli: 12000,
          purchaseUnitCost: 12000,
          unitCost: 1000,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: 12000,
          lineNet: 12000,
          lineTax: 0,
          lineTotal: 12000,
          trackStock: true,
        },
      ],
    };

    const push1 = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 1,
            collection: "purchases",
            docType: "purchase",
            docId: p1Id,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(p1Payload),
            prevHash: "",
            deviceTime: t1,
            payload: p1Payload,
          },
        ],
        deviceNowMs: t1,
      },
      deviceToken
    );
    expect(push1.status).toBe(200);
    expect(push1.result?.results[0]?.status).toBe("created");

    // Wait for projector to apply seq=1: stockLevels == 12000, costPrice == 1000, rev == 2.
    const level1 = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/stockLevels/${branchId}_${productId}`)
        .get();
      if (!snap.exists || snap.data()?.quantityMilli !== 12000) return null;
      return snap.data()!;
    });
    expect(level1.quantityMilli).toBe(12000);

    const prodAfter1 = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/products/${productId}`)
        .get();
      if (!snap.exists || snap.data()?.costPrice !== 1000) return null;
      return snap.data()!;
    });
    expect(prodAfter1.costPrice).toBe(1000);
    expect(prodAfter1.revision).toBe(2);

    // Purchase 2 (oldQty = 12 @ 1000): 1 carton (12 base units) @ 192.00 EGP/carton
    // (1600 piastres/base unit) -> new weighted average = (12*1000 + 12*1600) / 24 = 1300!
    const p2Id = nextUlid();
    const t2 = Date.now() + 1000;
    const p2Payload: Record<string, unknown> = {
      id: p2Id,
      purchaseNo: `PUR-D1-00002`,
      branchId,
      createdBy: storekeeperMemberId,
      supplierName: "مورد الألبان",
      paymentMethod: "credit",
      subTotal: 19200,
      discount: 0,
      tax: 0,
      total: 19200,
      lines: [
        {
          lineNo: 1,
          productId,
          productName: "لبن جهينة 1 لتر",
          productUnitId: cartonUnitId,
          unitName: "كرتونة 12",
          unitFactorMilli: 12000,
          quantityMilli: 1000,
          baseQuantityMilli: 12000,
          purchaseUnitCost: 19200,
          unitCost: 1600,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: 19200,
          lineNet: 19200,
          lineTax: 0,
          lineTotal: 19200,
          trackStock: true,
        },
      ],
    };

    const push2 = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 2,
            collection: "purchases",
            docType: "purchase",
            docId: p2Id,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(p2Payload),
            prevHash: "",
            deviceTime: t2,
            payload: p2Payload,
          },
        ],
        deviceNowMs: t2,
      },
      deviceToken
    );
    expect(push2.status).toBe(200);
    expect(push2.result?.results[0]?.status).toBe("created");

    const level2 = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/stockLevels/${branchId}_${productId}`)
        .get();
      if (!snap.exists || snap.data()?.quantityMilli !== 24000) return null;
      return snap.data()!;
    });
    expect(level2.quantityMilli).toBe(24000);

    const prodAfter2 = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/products/${productId}`)
        .get();
      if (!snap.exists || snap.data()?.costPrice !== 1300) return null;
      return snap.data()!;
    });
    expect(prodAfter2.costPrice).toBe(1300);
    expect(prodAfter2.revision).toBe(3);

    // Deterministic stock movement exists with sourceType == PURCHASE.
    const movSnap = await db
      .doc(`companies/${companyId}/stockMovements/PURCHASE_${p2Id}_1`)
      .get();
    expect(movSnap.exists).toBe(true);
    expect(movSnap.data()?.quantityMilli).toBe(12000);
    expect(movSnap.data()?.unitCost).toBe(1600);
    expect(movSnap.data()?.createdBy).toBe(storekeeperMemberId);

    // Purchase #3 (discounted + exclusive 14% VAT): 6 base units @ 10.00 EGP
    // minus 6.00 EGP discount = 54.00 EGP net -> effective unitCost = 900
    // (NOT gross 1000), tax = 756, total = 6156.
    // Weighted avg: (24*1300 + 6*900) / 30 = 36600 / 30 = 1220, revision -> 4!
    const p3Id = nextUlid();
    const t3 = t2 + 1000;
    const p3Payload: Record<string, unknown> = {
      id: p3Id,
      purchaseNo: "PUR-00003",
      branchId,
      createdBy: storekeeperMemberId,
      supplierName: "مورد خصم وضريبة",
      paymentMethod: "cash",
      pricesIncludeVat: false,
      subTotal: 6000,
      discount: 600,
      tax: 756,
      total: 6156,
      lines: [
        {
          lineNo: 1,
          productId,
          productName: "لبن جهينة 1 لتر",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 6000,
          baseQuantityMilli: 6000,
          purchaseUnitCost: 1000,
          unitCost: 900,
          lineDiscount: 600,
          vatRateBp: 1400,
          lineGross: 6000,
          lineNet: 5400,
          lineTax: 756,
          lineTotal: 6156,
          trackStock: true,
        },
      ],
    };

    const push3 = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 3,
            collection: "purchases",
            docType: "purchase",
            docId: p3Id,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(p3Payload),
            prevHash: "",
            deviceTime: t3,
            payload: p3Payload,
          },
        ],
        deviceNowMs: t3,
      },
      deviceToken
    );
    expect(push3.status).toBe(200);
    expect(push3.result?.results[0]?.status).toBe("created");

    const prodAfter3 = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/products/${productId}`)
        .get();
      if (!snap.exists || snap.data()?.costPrice !== 1220) return null;
      return snap.data()!;
    });
    expect(prodAfter3.costPrice).toBe(1220);
    expect(prodAfter3.revision).toBe(4);

    const mov3Snap = await db
      .doc(`companies/${companyId}/stockMovements/PURCHASE_${p3Id}_1`)
      .get();
    expect(mov3Snap.exists).toBe(true);
    expect(mov3Snap.data()?.unitCost).toBe(900);
  });

  it("rejects purchase push from cashier lacking receiving.create", async () => {
    const db = getFirestore();
    const deniedId = nextUlid();
    const t = Date.now() + 3000;
    const payload: Record<string, unknown> = {
      id: deniedId,
      purchaseNo: "PUR-00004",
      branchId,
      createdBy: cashierMemberId,
      supplierName: "مورد",
      paymentMethod: "cash",
      pricesIncludeVat: false,
      subTotal: 1000,
      discount: 0,
      tax: 0,
      total: 1000,
      lines: [
        {
          lineNo: 1,
          productId,
          productName: "لبن جهينة 1 لتر",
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
        },
      ],
    };

    const res = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 4,
            collection: "purchases",
            docType: "purchase",
            docId: deniedId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(payload),
            prevHash: "",
            deviceTime: t,
            payload,
          },
        ],
        deviceNowMs: t,
      },
      deviceToken
    );
    expect(res.status).toBe(200);
    expect(res.result?.results).toEqual([
      { seq: 4, status: "failed", reason: "receiving_document_forbidden" },
    ]);
    expect(
      (await db.doc(`companies/${companyId}/purchases/${deniedId}`).get())
        .exists
    ).toBe(false);
  });
});
