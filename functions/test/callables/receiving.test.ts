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
  let ownerMemberId: string;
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
    ownerMemberId = created.result!.memberId;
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
            seq: 99,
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
      { seq: 99, status: "failed", reason: "receiving_document_forbidden" },
    ]);
    expect(
      (await db.doc(`companies/${companyId}/purchases/${deniedId}`).get())
        .exists
    ).toBe(false);
  });

  it("voids a purchase via immutable purchaseVoids doc, restores stock exactly, blocks storekeeper without receiving.void, and rejects a second void (TAS2-20)", async () => {
    const db = getFirestore();

    // Create a fresh purchase (seq 4): 1 carton = +12000 base units (total stock 30000 -> 42000).
    const targetPurchaseId = nextUlid();
    const t5 = Date.now() + 5000;
    const purchaseLine = {
      lineNo: 1,
      productId,
      productName: "لبن جهينة 1 لتر",
      productUnitId: cartonUnitId,
      unitName: "كرتونة 12",
      unitFactorMilli: 12000,
      quantityMilli: 1000,
      baseQuantityMilli: 12000,
      purchaseUnitCost: 14400,
      unitCost: 1200,
      lineDiscount: 0,
      vatRateBp: 0,
      lineGross: 14400,
      lineNet: 14400,
      lineTax: 0,
      lineTotal: 14400,
      trackStock: true,
    };
    const purchasePayload: Record<string, unknown> = {
      id: targetPurchaseId,
      purchaseNo: "PUR-00004",
      branchId,
      createdBy: storekeeperMemberId,
      supplierName: "مورد الإلغاء",
      paymentMethod: "cash",
      pricesIncludeVat: false,
      subTotal: 14400,
      discount: 0,
      tax: 0,
      total: 14400,
      lines: [purchaseLine],
    };

    const pushPurchase = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 4,
            collection: "purchases",
            docType: "purchase",
            docId: targetPurchaseId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(purchasePayload),
            prevHash: "",
            deviceTime: t5,
            payload: purchasePayload,
          },
        ],
        deviceNowMs: t5,
      },
      deviceToken
    );
    expect(pushPurchase.status).toBe(200);
    expect(pushPurchase.result?.results[0]?.status).toBe("created");

    await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/stockLevels/${branchId}_${productId}`)
        .get();
      return snap.exists && snap.data()?.quantityMilli === 42000
        ? snap.data()!
        : null;
    });

    const voidLine = {
      lineNo: 1,
      productId,
      productName: "لبن جهينة 1 لتر",
      productUnitId: cartonUnitId,
      unitName: "كرتونة 12",
      unitFactorMilli: 12000,
      quantityMilli: 1000,
      baseQuantityMilli: 12000,
      unitCost: 1200,
      lineTotal: 14400,
      trackStock: true,
    };

    // 1) Storekeeper lacking receiving.void is rejected!
    const deniedVoidId = nextUlid();
    const deniedVoidPayload: Record<string, unknown> = {
      id: deniedVoidId,
      purchaseId: targetPurchaseId,
      purchaseNo: "PUR-00004",
      branchId,
      createdBy: storekeeperMemberId,
      supplierName: "مورد الإلغاء",
      reason: "محاولة بدون صلاحية",
      total: 14400,
      lines: [voidLine],
    };
    const pushDeniedVoid = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 98,
            collection: "purchaseVoids",
            docType: "purchase_void",
            docId: deniedVoidId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(deniedVoidPayload),
            prevHash: "",
            deviceTime: t5 + 1000,
            payload: deniedVoidPayload,
          },
        ],
        deviceNowMs: t5 + 1000,
      },
      deviceToken
    );
    expect(pushDeniedVoid.status).toBe(200);
    expect(pushDeniedVoid.result?.results).toEqual([
      { seq: 98, status: "failed", reason: "receiving_document_forbidden" },
    ]);

    // Capture weighted average cost & revision BEFORE voiding.
    const prodBeforeVoid = (
      await db.doc(`companies/${companyId}/products/${productId}`).get()
    ).data()!;
    const costBeforeVoid = prodBeforeVoid.costPrice as number;
    const revBeforeVoid = prodBeforeVoid.revision as number;

    // 2) Owner voids the purchase (seq 5) -> stock restored 42000 -> 30000 via PURCHASE_RETURN!
    const voidId1 = nextUlid();
    const voidPayload1: Record<string, unknown> = {
      id: voidId1,
      purchaseId: targetPurchaseId,
      purchaseNo: "PUR-00004",
      branchId,
      createdBy: ownerMemberId,
      supplierName: "مورد الإلغاء",
      reason: "إلغاء فاتورة مكررة",
      total: 14400,
      lines: [voidLine],
    };
    const pushVoid1 = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 5,
            collection: "purchaseVoids",
            docType: "purchase_void",
            docId: voidId1,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(voidPayload1),
            prevHash: "",
            deviceTime: t5 + 2000,
            payload: voidPayload1,
          },
        ],
        deviceNowMs: t5 + 2000,
      },
      deviceToken
    );
    expect(pushVoid1.status).toBe(200);
    expect(pushVoid1.result?.results[0]?.status).toBe("created");

    const restoredLevel = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/stockLevels/${branchId}_${productId}`)
        .get();
      return snap.exists && snap.data()?.quantityMilli === 30000
        ? snap.data()!
        : null;
    });
    expect(restoredLevel.quantityMilli).toBe(30000);

    // Reverse PURCHASE_RETURN movement written with -12000 at original unitCost
    // (1200); original purchase stays intact; moving weighted average
    // `products.costPrice` and `revision` remain unchanged by design
    // (`core-schema §5.3`).
    const reverseMovSnap = await db
      .doc(`companies/${companyId}/stockMovements/PURCHASE_RETURN_${voidId1}_1`)
      .get();
    expect(reverseMovSnap.exists).toBe(true);
    expect(reverseMovSnap.data()?.quantityMilli).toBe(-12000);
    expect(reverseMovSnap.data()?.unitCost).toBe(1200);
    const prodAfterVoid = (
      await db.doc(`companies/${companyId}/products/${productId}`).get()
    ).data()!;
    expect(prodAfterVoid.costPrice).toBe(costBeforeVoid);
    expect(prodAfterVoid.revision).toBe(revBeforeVoid);
    expect(
      (
        await db
          .doc(`companies/${companyId}/purchases/${targetPurchaseId}`)
          .get()
      ).exists
    ).toBe(true);

    // 3) Second void of the SAME purchase is rejected atomically with purchase_already_voided!
    const voidId2 = nextUlid();
    const voidPayload2: Record<string, unknown> = {
      id: voidId2,
      purchaseId: targetPurchaseId,
      purchaseNo: "PUR-00004",
      branchId,
      createdBy: ownerMemberId,
      supplierName: "مورد الإلغاء",
      reason: "محاولة إلغاء ثانية",
      total: 14400,
      lines: [voidLine],
    };
    const pushVoid2 = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 97,
            collection: "purchaseVoids",
            docType: "purchase_void",
            docId: voidId2,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(voidPayload2),
            prevHash: "",
            deviceTime: t5 + 3000,
            payload: voidPayload2,
          },
        ],
        deviceNowMs: t5 + 3000,
      },
      deviceToken
    );
    expect(pushVoid2.status).toBe(200);
    expect(pushVoid2.result?.results).toEqual([
      { seq: 97, status: "failed", reason: "purchase_already_voided" },
    ]);
    expect(
      (await db.doc(`companies/${companyId}/purchaseVoids/${voidId2}`).get())
        .exists
    ).toBe(false);
  });

  it("commits partial purchaseReturns at original cost, reduces credit supplier partyBalances, rejects over-return, and blocks void after return (TAS2-43)", async () => {
    const db = getFirestore();
    const supplierId = nextUlid();
    const creditPurchaseId = nextUlid();
    const t6 = Date.now() + 20000;

    // 1) Credit purchase with linked supplierId: 2 cartons (24 base units) @ 120.00/carton
    //    (unitCost = 1000, total = 24000 piastres).
    const creditPurchasePayload: Record<string, unknown> = {
      id: creditPurchaseId,
      purchaseNo: "PUR-00005",
      branchId,
      createdBy: ownerMemberId,
      supplierId,
      supplierName: "مورد الآجل",
      paymentMethod: "credit",
      pricesIncludeVat: false,
      subTotal: 24000,
      discount: 0,
      tax: 0,
      total: 24000,
      lines: [
        {
          lineNo: 1,
          productId,
          productName: "لبن جهينة 1 لتر",
          productUnitId: cartonUnitId,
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
    };

    const pushCreditPurchase = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 6,
            collection: "purchases",
            docType: "purchase",
            docId: creditPurchaseId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(creditPurchasePayload),
            prevHash: "",
            deviceTime: t6,
            payload: creditPurchasePayload,
          },
        ],
        deviceNowMs: t6,
      },
      deviceToken
    );
    expect(pushCreditPurchase.status).toBe(200);
    expect(pushCreditPurchase.result?.results[0]?.status).toBe("created");

    // Wait for projector: stock 30000 + 24000 = 54000; supplier balance = -24000 (we owe 240.00 EGP).
    const balAfterPurchase = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/partyBalances/supplier_${supplierId}`)
        .get();
      return snap.exists && snap.data()?.balance === -24000
        ? snap.data()!
        : null;
    });
    expect(balAfterPurchase.balance).toBe(-24000);
    expect(balAfterPurchase.revision).toBe(1);
    expect(
      (
        await db
          .doc(`companies/${companyId}/accountEntries/PURCHASE_${creditPurchaseId}`)
          .get()
      ).data()
    ).toMatchObject({ debit: 0, credit: 24000, supplierId });

    // Seed an unrelated field on `partyBalances/supplier_${supplierId}` to prove
    // projector updates use `{ merge: true }` and never wipe other fields
    // (`TAS2-43` Finding #3).
    await db
      .doc(`companies/${companyId}/partyBalances/supplier_${supplierId}`)
      .set(
        { creditLimit: 500000, lastPaymentNote: "preserve-me" },
        { merge: true }
      );

    const levelAfterPurchase = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/stockLevels/${branchId}_${productId}`)
        .get();
      return snap.exists && snap.data()?.quantityMilli === 54000
        ? snap.data()!
        : null;
    });
    expect(levelAfterPurchase.quantityMilli).toBe(54000);

    // 2) Partial supplier return: 1 carton (12 base units) at original unitCost 1000 -> total 12000.
    const retId1 = nextUlid();
    const retLine1 = {
      lineNo: 1,
      productId,
      productName: "لبن جهينة 1 لتر",
      productUnitId: cartonUnitId,
      unitName: "كرتونة 12",
      unitFactorMilli: 12000,
      quantityMilli: 1000,
      baseQuantityMilli: 12000,
      unitCost: 1000,
      vatRateBp: 0,
      lineNet: 12000,
      lineTax: 0,
      lineTotal: 12000,
      trackStock: true,
    };
    const retPayload1: Record<string, unknown> = {
      id: retId1,
      returnNo: "PRN-00001",
      purchaseId: creditPurchaseId,
      purchaseNo: "PUR-00005",
      branchId,
      createdBy: ownerMemberId,
      supplierId,
      supplierName: "مورد الآجل",
      paymentMethod: "credit",
      pricesIncludeVat: false,
      reason: "عبوات تالفة",
      subTotal: 12000,
      tax: 0,
      total: 12000,
      lines: [retLine1],
    };

    // Storekeeper lacking receiving.void is blocked
    const deniedRetId = nextUlid();
    const deniedRetPayload = {
      ...retPayload1,
      id: deniedRetId,
      returnNo: "PRN-DENIED",
      createdBy: storekeeperMemberId,
    };
    const pushDenied = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 96,
            collection: "purchaseReturns",
            docType: "purchase_return",
            docId: deniedRetId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(deniedRetPayload),
            prevHash: "",
            deviceTime: t6 + 500,
            payload: deniedRetPayload,
          },
        ],
        deviceNowMs: t6 + 500,
      },
      deviceToken
    );
    expect(pushDenied.result?.results).toEqual([
      { seq: 96, status: "failed", reason: "receiving_document_forbidden" },
    ]);

    const pushRet1 = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 7,
            collection: "purchaseReturns",
            docType: "purchase_return",
            docId: retId1,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(retPayload1),
            prevHash: "",
            deviceTime: t6 + 1000,
            payload: retPayload1,
          },
        ],
        deviceNowMs: t6 + 1000,
      },
      deviceToken
    );
    expect(pushRet1.status).toBe(200);
    expect(pushRet1.result?.results[0]?.status).toBe("created");

    // Wait for projector: stock 54000 - 12000 = 42000; supplier balance -24000 + 12000 = -12000!
    const levelAfterRet1 = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/stockLevels/${branchId}_${productId}`)
        .get();
      return snap.exists && snap.data()?.quantityMilli === 42000
        ? snap.data()!
        : null;
    });
    expect(levelAfterRet1.quantityMilli).toBe(42000);

    const balAfterRet1 = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/partyBalances/supplier_${supplierId}`)
        .get();
      return snap.exists && snap.data()?.balance === -12000
        ? snap.data()!
        : null;
    });
    expect(balAfterRet1.balance).toBe(-12000);
    expect(balAfterRet1.revision).toBe(2);
    expect(balAfterRet1.creditLimit).toBe(500000);
    expect(balAfterRet1.lastPaymentNote).toBe("preserve-me");

    const retMovSnap = await db
      .doc(`companies/${companyId}/stockMovements/PURCHASE_RETURN_${retId1}_1`)
      .get();
    expect(retMovSnap.exists).toBe(true);
    expect(retMovSnap.data()?.quantityMilli).toBe(-12000);
    expect(retMovSnap.data()?.unitCost).toBe(1000);

    const retEntrySnap = await db
      .doc(`companies/${companyId}/accountEntries/PURCHASE_RETURN_${retId1}`)
      .get();
    expect(retEntrySnap.exists).toBe(true);
    expect(retEntrySnap.data()).toMatchObject({
      debit: 12000,
      credit: 0,
      supplierId,
      sourceType: "PURCHASE_RETURN",
    });

    // 3) Over-return (trying to return 2 cartons when only 1 carton remains) rejected!
    const overRetId = nextUlid();
    const overRetPayload: Record<string, unknown> = {
      ...retPayload1,
      id: overRetId,
      returnNo: "PRN-00002",
      subTotal: 24000,
      total: 24000,
      lines: [
        {
          ...retLine1,
          quantityMilli: 2000,
          baseQuantityMilli: 24000,
          lineNet: 24000,
          lineTotal: 24000,
        },
      ],
    };
    const pushOver = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 95,
            collection: "purchaseReturns",
            docType: "purchase_return",
            docId: overRetId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(overRetPayload),
            prevHash: "",
            deviceTime: t6 + 2000,
            payload: overRetPayload,
          },
        ],
        deviceNowMs: t6 + 2000,
      },
      deviceToken
    );
    expect(pushOver.result?.results).toEqual([
      { seq: 95, status: "failed", reason: "purchase_return_qty_exceeded" },
    ]);

    // 4) Voiding the purchase after it already has returns is rejected (`purchase_has_returns`)!
    const voidAfterRetId = nextUlid();
    const voidAfterRetPayload: Record<string, unknown> = {
      id: voidAfterRetId,
      purchaseId: creditPurchaseId,
      purchaseNo: "PUR-00005",
      branchId,
      createdBy: ownerMemberId,
      supplierId,
      supplierName: "مورد الآجل",
      paymentMethod: "credit",
      reason: "إلغاء بعد مرتجع",
      total: 24000,
      lines: [
        {
          lineNo: 1,
          productId,
          productName: "لبن جهينة 1 لتر",
          productUnitId: cartonUnitId,
          unitName: "كرتونة 12",
          unitFactorMilli: 12000,
          quantityMilli: 2000,
          baseQuantityMilli: 24000,
          unitCost: 1000,
          lineTotal: 24000,
          trackStock: true,
        },
      ],
    };
    const pushVoidAfterRet = await callFunction<{
      results: Array<{ seq: number; status: string; reason?: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 94,
            collection: "purchaseVoids",
            docType: "purchase_void",
            docId: voidAfterRetId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(voidAfterRetPayload),
            prevHash: "",
            deviceTime: t6 + 3000,
            payload: voidAfterRetPayload,
          },
        ],
        deviceNowMs: t6 + 3000,
      },
      deviceToken
    );
    expect(pushVoidAfterRet.result?.results).toEqual([
      { seq: 94, status: "failed", reason: "purchase_has_returns" },
    ]);

    // 5) Cumulative 1+1+1 rounding end-to-end (`TAS2-43` Finding #2):
    //    3 units for lineNet 200, exclusive 14% VAT (tax 28, total 228) on
    //    credit -> returns 1+1+1 settle supplier balance -228 -> -152 -> -76 -> 0
    //    with 67 + 67 + 66 = 200 (never over-crediting to +1).
    const roundingSupplierId = nextUlid();
    const divPurchaseId = nextUlid();
    const t8 = t6 + 5000;
    const divPurchasePayload: Record<string, unknown> = {
      id: divPurchaseId,
      purchaseNo: "PUR-00006",
      branchId,
      createdBy: ownerMemberId,
      supplierId: roundingSupplierId,
      supplierName: "مورد التقريب",
      paymentMethod: "credit",
      pricesIncludeVat: false,
      subTotal: 201,
      discount: 1,
      tax: 28,
      total: 228,
      lines: [
        {
          lineNo: 1,
          productId,
          productName: "لبن جهينة 1 لتر",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 3000,
          baseQuantityMilli: 3000,
          purchaseUnitCost: 67,
          unitCost: 67,
          lineDiscount: 1,
          vatRateBp: 1400,
          lineGross: 201,
          lineNet: 200,
          lineTax: 28,
          lineTotal: 228,
          trackStock: true,
        },
      ],
    };

    const pushDivP = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 8,
            collection: "purchases",
            docType: "purchase",
            docId: divPurchaseId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(divPurchasePayload),
            prevHash: "",
            deviceTime: t8,
            payload: divPurchasePayload,
          },
        ],
        deviceNowMs: t8,
      },
      deviceToken
    );
    expect(pushDivP.result?.results[0]?.status).toBe("created");

    const divReturns: Array<{ seq: number; net: number; tax: number }> = [
      { seq: 9, net: 67, tax: 9 },
      { seq: 10, net: 67, tax: 9 },
      { seq: 11, net: 66, tax: 10 },
    ];
    for (const r of divReturns) {
      const rid = nextUlid();
      const payload: Record<string, unknown> = {
        id: rid,
        returnNo: `PRN-DIV-${r.seq}`,
        purchaseId: divPurchaseId,
        purchaseNo: "PUR-00006",
        branchId,
        createdBy: ownerMemberId,
        supplierId: roundingSupplierId,
        supplierName: "مورد التقريب",
        paymentMethod: "credit",
        pricesIncludeVat: false,
        reason: "مرتجع جزئي",
        subTotal: r.net,
        tax: r.tax,
        total: r.net + r.tax,
        lines: [
          {
            lineNo: 1,
            productId,
            productName: "لبن جهينة 1 لتر",
            unitName: "قطعة",
            unitFactorMilli: 1000,
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitCost: 67,
            vatRateBp: 1400,
            lineNet: r.net,
            lineTax: r.tax,
            lineTotal: r.net + r.tax,
            trackStock: true,
          },
        ],
      };
      const pushR = await callFunction<{
        results: Array<{ seq: number; status: string }>;
      }>(
        "syncPush",
        {
          docs: [
            {
              seq: r.seq,
              collection: "purchaseReturns",
              docType: "purchase_return",
              docId: rid,
              hashVersion: HASH_VERSION,
              hash: computePayloadHash(payload),
              prevHash: "",
              deviceTime: t8 + r.seq * 1000,
              payload,
            },
          ],
          deviceNowMs: t8 + r.seq * 1000,
        },
        deviceToken
      );
      expect(pushR.result?.results[0]?.status).toBe("created");
    }

    // Supplier balance settles to EXACTLY 0 (never +1 over-credit)!
    const settledBal = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/partyBalances/supplier_${roundingSupplierId}`)
        .get();
      return snap.exists && snap.data()?.revision === 4 ? snap.data()! : null;
    });
    expect(settledBal.balance).toBe(0);
  });
});
