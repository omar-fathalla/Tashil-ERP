import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { nextUlid } from "../../src/core/ulid";
import {
  buildNegativeStockAlertId,
  buildStockLevelId,
  buildStockMovementId,
} from "../../src/projector/registry";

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

async function waitForCondition(
  fn: () => Promise<boolean>,
  timeoutMs = 8000
): Promise<void> {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    if (await fn()) return;
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error(`Timed out after ${timeoutMs}ms waiting for projection.`);
}

describe("Step 09 Inventory syncPush + projector E2E (Emulators, TAS2-15)", () => {
  const suffix = Date.now();
  const ownerUid = `inv_owner_${suffix}`;

  let ownerToken: string;
  let companyId: string;
  let branchId: string;
  let ownerMemberId: string;
  let cashierMemberId: string;
  let deviceId: string;
  let deviceToken: string;

  const prodA = nextUlid();
  const prodB = nextUlid();
  const prodC = nextUlid();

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
        code: `INV${String(suffix).slice(-6)}`,
        legalName: "شركة المخزون للتجارة",
        tradeName: "مخزن تسهيل",
        ownerDisplayName: "أحمد المالك",
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerMemberId = created.result!.memberId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    // Seed an active cashier (lacks inventory.adjust & inventory.count).
    cashierMemberId = nextUlid();
    await db
      .doc(`companies/${companyId}/members/${cashierMemberId}`)
      .set({
        id: cashierMemberId,
        companyId,
        uid: null,
        displayName: "كاشير المخزون",
        roleId: "cashier",
        branchIds: [branchId],
        status: "active",
        revision: 1,
        deletedAt: null,
      });

    // Seed 3 stock-tracked products.
    for (const [id, name, cost] of [
      [prodA, "شاي العروسة", 4000],
      [prodB, "سكر 1 كيلو", 3000],
      [prodC, "زيت عباد الشمس", 6000],
    ] as const) {
      await db.doc(`companies/${companyId}/products/${id}`).set({
        id,
        companyId,
        name,
        sellingPrice: cost + 1000,
        costPrice: cost,
        trackStock: true,
        isActive: true,
        revision: 1,
        deletedAt: null,
      });
    }

    const act = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      { branchId, label: "SUNMI V3 Inventory" },
      ownerToken
    );
    expect(act.status).toBe(200);
    deviceId = act.result!.deviceId;
    deviceToken = await signInWithCustomToken(act.result!.customToken);
  });

  it("Step 09 AC #1 & AC #2: openingBalances -> stockCounts (diffs only, duplicate-safe) -> stockWaste (+ negative alert)", async () => {
    const db = getFirestore();
    const t0 = Date.now();

    // 1. Opening Balance (seq 1): prodA = +10.000 @ 45.00 EGP, prodB = +5.000 @ 30.00 EGP, prodC = +2.000 @ 60.00 EGP.
    const openId = nextUlid();
    const openPayload: Record<string, unknown> = {
      id: openId,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTime: t0,
      businessDay: "20261215",
      createdBy: ownerMemberId,
      notes: "جرد افتتاحي",
      lines: [
        { lineNo: 1, productId: prodA, quantityMilli: 10000, unitCost: 4500 },
        { lineNo: 2, productId: prodB, quantityMilli: 5000, unitCost: 3000 },
        { lineNo: 3, productId: prodC, quantityMilli: 2000, unitCost: 6000 },
      ],
    };
    const openRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 1,
            collection: "openingBalances",
            docType: "opening_balance",
            docId: openId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(openPayload),
            prevHash: "",
            deviceTime: t0,
            payload: openPayload,
          },
        ],
        deviceNowMs: t0,
      },
      deviceToken
    );
    expect(openRes.status).toBe(200);
    expect(openRes.result?.results[0]?.status).toBe("created");

    const levelARef = db.doc(
      `companies/${companyId}/stockLevels/${buildStockLevelId(branchId, prodA)}`
    );
    const levelBRef = db.doc(
      `companies/${companyId}/stockLevels/${buildStockLevelId(branchId, prodB)}`
    );
    const levelCRef = db.doc(
      `companies/${companyId}/stockLevels/${buildStockLevelId(branchId, prodC)}`
    );

    await waitForCondition(async () => {
      const snap = await levelARef.get();
      return snap.exists && snap.data()?.lastSeqByDevice?.[deviceId] === 1;
    });

    expect((await levelARef.get()).data()?.quantityMilli).toBe(10000);
    expect((await levelBRef.get()).data()?.quantityMilli).toBe(5000);
    expect((await levelCRef.get()).data()?.quantityMilli).toBe(2000);
    // Weighted average cost updated on OPENING.
    expect(
      (await db.doc(`companies/${companyId}/products/${prodA}`).get()).data()
        ?.costPrice
    ).toBe(4500);

    // 2. Stock Count (seq 2): prodA +2.000 (diff +2000), prodB unchanged (diff 0), prodC -1.000 (diff -1000).
    const countId = nextUlid();
    const countPayload: Record<string, unknown> = {
      id: countId,
      branchId,
      deviceId,
      deviceSeq: 2,
      deviceTime: t0 + 1000,
      businessDay: "20261215",
      createdBy: ownerMemberId,
      lines: [
        {
          lineNo: 1,
          productId: prodA,
          expectedMilli: 10000,
          countedMilli: 12000,
          diffMilli: 2000,
          unitCost: 4500,
        },
        {
          lineNo: 2,
          productId: prodB,
          expectedMilli: 5000,
          countedMilli: 5000,
          diffMilli: 0,
          unitCost: 3000,
        },
        {
          lineNo: 3,
          productId: prodC,
          expectedMilli: 2000,
          countedMilli: 1000,
          diffMilli: -1000,
          unitCost: 6000,
        },
      ],
    };
    const countHash = computePayloadHash(countPayload);
    const countRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 2,
            collection: "stockCounts",
            docType: "stock_count",
            docId: countId,
            hashVersion: HASH_VERSION,
            hash: countHash,
            prevHash: computePayloadHash(openPayload),
            deviceTime: t0 + 1000,
            payload: countPayload,
          },
        ],
        deviceNowMs: t0 + 1000,
      },
      deviceToken
    );
    expect(countRes.status).toBe(200);
    expect(countRes.result?.results[0]?.status).toBe("created");

    await waitForCondition(async () => {
      const snap = await levelARef.get();
      return snap.data()?.lastSeqByDevice?.[deviceId] === 2;
    });

    // Movements written ONLY for line 1 (+2000) and line 3 (-1000); line 2 (diff=0) has NO movement!
    const m1 = await db
      .doc(
        `companies/${companyId}/stockMovements/${buildStockMovementId("COUNT", countId, 1)}`
      )
      .get();
    const m2 = await db
      .doc(
        `companies/${companyId}/stockMovements/${buildStockMovementId("COUNT", countId, 2)}`
      )
      .get();
    const m3 = await db
      .doc(
        `companies/${companyId}/stockMovements/${buildStockMovementId("COUNT", countId, 3)}`
      )
      .get();
    expect(m1.exists).toBe(true);
    expect(m1.data()?.quantityMilli).toBe(2000);
    expect(m1.data()?.createdBy).toBe(ownerMemberId);
    expect(m2.exists).toBe(false);
    expect(m3.exists).toBe(true);
    expect(m3.data()?.quantityMilli).toBe(-1000);
    expect(m3.data()?.createdBy).toBe(ownerMemberId);

    expect((await levelARef.get()).data()?.quantityMilli).toBe(12000);
    expect((await levelBRef.get()).data()?.quantityMilli).toBe(5000);
    expect((await levelCRef.get()).data()?.quantityMilli).toBe(1000);

    // Re-pushing the exact same stockCount is duplicate-safe (zero double-counting).
    const dupRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 2,
            collection: "stockCounts",
            docType: "stock_count",
            docId: countId,
            hashVersion: HASH_VERSION,
            hash: countHash,
            prevHash: computePayloadHash(openPayload),
            deviceTime: t0 + 1000,
            payload: countPayload,
          },
        ],
        deviceNowMs: t0 + 1500,
      },
      deviceToken
    );
    expect(dupRes.status).toBe(200);
    expect(dupRes.result?.results[0]?.status).toBe("duplicate");
    expect((await levelARef.get()).data()?.quantityMilli).toBe(12000);

    // 3. Stock Waste (seq 3): prodC -2.000 (from 1.000 -> -1.000) -> triggers oversold stockAlert!
    const wasteId = nextUlid();
    const wastePayload: Record<string, unknown> = {
      id: wasteId,
      branchId,
      deviceId,
      deviceSeq: 3,
      deviceTime: t0 + 2000,
      businessDay: "20261215",
      createdBy: ownerMemberId,
      reason: "damaged",
      lines: [
        { lineNo: 1, productId: prodC, quantityMilli: 2000, unitCost: 6000 },
      ],
    };
    const wasteRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 3,
            collection: "stockWaste",
            docType: "stock_waste",
            docId: wasteId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(wastePayload),
            prevHash: countHash,
            deviceTime: t0 + 2000,
            payload: wastePayload,
          },
        ],
        deviceNowMs: t0 + 2000,
      },
      deviceToken
    );
    expect(wasteRes.status).toBe(200);
    expect(wasteRes.result?.results[0]?.status).toBe("created");

    await waitForCondition(async () => {
      const snap = await levelCRef.get();
      return snap.data()?.lastSeqByDevice?.[deviceId] === 3;
    });

    expect((await levelCRef.get()).data()?.quantityMilli).toBe(-1000);
    const alertSnap = await db
      .doc(
        `companies/${companyId}/stockAlerts/${buildNegativeStockAlertId(branchId, prodC)}`
      )
      .get();
    expect(alertSnap.exists).toBe(true);
    expect(alertSnap.data()?.resolved).toBe(false);
    expect(alertSnap.data()?.quantityMilli).toBe(-1000);
  });

  it("rejects unauthorized cashier or missing/foreign createdBy on inventory documents", async () => {
    const db = getFirestore();
    const t0 = Date.now();
    const cashierCountId = nextUlid();
    const foreignWasteId = nextUlid();

    const pCashier: Record<string, unknown> = {
      id: cashierCountId,
      branchId,
      deviceId,
      deviceSeq: 4,
      deviceTime: t0,
      businessDay: "20261215",
      createdBy: cashierMemberId,
      lines: [
        {
          lineNo: 1,
          productId: prodA,
          expectedMilli: 12000,
          countedMilli: 15000,
          diffMilli: 3000,
          unitCost: 4500,
        },
      ],
    };
    const pForeign: Record<string, unknown> = {
      id: foreignWasteId,
      branchId,
      deviceId,
      deviceSeq: 5,
      deviceTime: t0 + 1,
      businessDay: "20261215",
      createdBy: nextUlid(),
      reason: "theft",
      lines: [
        { lineNo: 1, productId: prodA, quantityMilli: 1000, unitCost: 4500 },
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
            collection: "stockCounts",
            docType: "stock_count",
            docId: cashierCountId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(pCashier),
            prevHash: "",
            deviceTime: t0,
            payload: pCashier,
          },
          {
            seq: 5,
            collection: "stockWaste",
            docType: "stock_waste",
            docId: foreignWasteId,
            hashVersion: HASH_VERSION,
            hash: computePayloadHash(pForeign),
            prevHash: "",
            deviceTime: t0 + 1,
            payload: pForeign,
          },
        ],
        deviceNowMs: t0 + 1,
      },
      deviceToken
    );

    expect(res.status).toBe(200);
    expect(res.result?.results).toEqual([
      { seq: 4, status: "failed", reason: "inventory_document_forbidden" },
      { seq: 5, status: "failed", reason: "inventory_document_forbidden" },
    ]);

    expect(
      (await db.doc(`companies/${companyId}/stockCounts/${cashierCountId}`).get())
        .exists
    ).toBe(false);
    expect(
      (await db.doc(`companies/${companyId}/stockWaste/${foreignWasteId}`).get())
        .exists
    ).toBe(false);
  });
});
