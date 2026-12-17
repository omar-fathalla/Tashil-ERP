import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { nextUlid } from "../../src/core/ulid";
import { formatCairoBusinessDay } from "../../src/projector/dailySummary";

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

interface SyncPushResponse {
  results: Array<{ seq: number; status: string; reason?: string }>;
}

describe("Step 14 Expenses syncPush, drawer shiftClose, void locks & dailySummary projection (TAS2-40, Emulators)", () => {
  const suffix = Date.now();
  const ownerUid = `exp_owner_${suffix}`;

  let ownerToken: string;
  let companyId: string;
  let branchId: string;
  let ownerMemberId: string;
  let managerMemberId: string;
  let cashierMemberId: string;
  let categoryId: string;
  let device1Id: string;
  let device1Token: string;
  let device2Id: string;
  let device2Token: string;

  let seq1 = 0;
  let prevHash1 = "";
  let seq2 = 0;
  let prevHash2 = "";

  async function pushOne(
    device: 1 | 2,
    collection: string,
    docId: string,
    payload: Record<string, unknown>,
    deviceTimeMs?: number
  ): Promise<{ seq: number; status: string; reason?: string }> {
    const nowMs = deviceTimeMs ?? Date.now();
    const seq = (device === 1 ? seq1 : seq2) + 1;
    const prevHash = device === 1 ? prevHash1 : prevHash2;
    const token = device === 1 ? device1Token : device2Token;
    const hash = computePayloadHash(payload);
    const res = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [
          {
            seq,
            collection,
            docId,
            deviceTime: nowMs,
            hash,
            prevHash,
            hashVersion: HASH_VERSION,
            payload,
          },
        ],
      },
      token
    );
    expect(res.status).toBe(200);
    const item = res.result!.results[0]!;
    if (item.status === "created" || item.status === "duplicate") {
      if (device === 1) {
        seq1 = seq;
        prevHash1 = hash;
      } else {
        seq2 = seq;
        prevHash2 = hash;
      }
    }
    return item;
  }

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
        code: `EXP${String(suffix).slice(-6)}`,
        legalName: "شركة المصروفات",
        tradeName: "ماركت المصروفات",
        ownerDisplayName: "مالك المصروفات",
        modules: ["core", "sync_admin", "cash_shifts", "expenses", "reports"],
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerMemberId = created.result!.memberId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    categoryId = nextUlid();
    const catRes = await callFunction(
      "upsertMaster",
      {
        collection: "expenseCategories",
        id: categoryId,
        data: { name: "نظافة وضيافة", isActive: true },
      },
      ownerToken
    );
    expect(catRes.status).toBe(200);

    managerMemberId = nextUlid();
    await db
      .doc(`companies/${companyId}/members/${managerMemberId}`)
      .set({
        id: managerMemberId,
        companyId,
        uid: null,
        displayName: "مدير المصروفات",
        roleId: "manager",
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
        displayName: "كاشير بدون مصروفات",
        roleId: "cashier",
        branchIds: [branchId],
        status: "active",
        revision: 1,
        deletedAt: null,
      });

    const act1 = await callFunction<{ deviceId: string; customToken: string }>(
      "activateDevice",
      { branchId, label: "SUNMI V3 Expense 1" },
      ownerToken
    );
    expect(act1.status).toBe(200);
    device1Id = act1.result!.deviceId;
    device1Token = await signInWithCustomToken(act1.result!.customToken);

    const act2 = await callFunction<{ deviceId: string; customToken: string }>(
      "activateDevice",
      { branchId, label: "SUNMI V3 Expense 2" },
      ownerToken
    );
    expect(act2.status).toBe(200);
    device2Id = act2.result!.deviceId;
    device2Token = await signInWithCustomToken(act2.result!.customToken);
  });

  it("enforces expenses.create RBAC and payload/shift invariants", async () => {
    const forbidden = await pushOne(1, "expenses", nextUlid(), {
      branchId,
      createdBy: cashierMemberId,
      categoryId,
      source: "safe",
      amount: 3000,
    });
    expect(forbidden.status).toBe("failed");
    expect(forbidden.reason).toBe("expenses_create_forbidden");

    const missingShift = await pushOne(1, "expenses", nextUlid(), {
      branchId,
      createdBy: managerMemberId,
      categoryId,
      source: "drawer",
      shiftId: null,
      amount: 3000,
    });
    expect(missingShift.status).toBe("failed");
    expect(missingShift.reason).toBe("expense_shift_required");
  });

  it("records drawer + safe expenses, projects dailySummaries.expensesTotal, reconciles shiftClose, and enforces atomic expenseVoidLocks", async () => {
    const db = getFirestore();
    const nowMs = Date.now();
    const businessDay = formatCairoBusinessDay(nowMs);
    const shiftId = nextUlid();

    // Open shift with 500.00 EGP (50000)
    const openRes = await pushOne(
      1,
      "shifts",
      shiftId,
      {
        id: shiftId,
        branchId,
        deviceId: device1Id,
        createdBy: ownerMemberId,
        cashierName: "مالك المصروفات",
        openingCash: 50000,
      },
      nowMs
    );
    expect(openRes.status).toBe("created");

    // 1. Drawer expense: 75.00 EGP (7500)
    const exp1Id = nextUlid();
    const exp1Res = await pushOne(
      1,
      "expenses",
      exp1Id,
      {
        id: exp1Id,
        expenseNo: "EXP-D1-00001",
        branchId,
        deviceId: device1Id,
        createdBy: managerMemberId,
        cashierName: "مدير المصروفات",
        categoryId,
        categoryName: "نظافة وضيافة",
        source: "drawer",
        shiftId,
        amount: 7500,
        note: "منظفات للفرع",
        voidOfId: null,
      },
      nowMs + 1000
    );
    expect(exp1Res.status).toBe("created");

    // 2. Safe expense: 120.00 EGP (12000)
    const exp2Id = nextUlid();
    const exp2Res = await pushOne(
      1,
      "expenses",
      exp2Id,
      {
        id: exp2Id,
        expenseNo: "EXP-D1-00002",
        branchId,
        deviceId: device1Id,
        createdBy: managerMemberId,
        cashierName: "مدير المصروفات",
        categoryId,
        categoryName: "نظافة وضيافة",
        source: "safe",
        shiftId: null,
        amount: 12000,
        note: "صيانة",
        voidOfId: null,
      },
      nowMs + 2000
    );
    expect(exp2Res.status).toBe("created");

    // Wait for dailySummary projector: expensesTotal = 7500 + 12000 = 19500
    const summaryAfterCreate = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/dailySummaries/${branchId}_${businessDay}`)
        .get();
      return snap.exists && snap.data()?.expensesTotal === 19500
        ? snap.data()!
        : null;
    });
    expect(summaryAfterCreate.expensesTotal).toBe(19500);

    // 3. Close shift with cashExpenses = 7500 (expectedCash = 50000 - 7500 = 42500)
    const closeRes = await pushOne(
      1,
      "shiftCloses",
      shiftId,
      {
        id: shiftId,
        shiftId,
        branchId,
        deviceId: device1Id,
        createdBy: ownerMemberId,
        openingCash: 50000,
        cashSalesNet: 0,
        cashRefunds: 0,
        cashIn: 0,
        cashOut: 0,
        cashExpenses: 7500,
        expectedCash: 42500,
        countedCash: 42500,
        difference: 0,
      },
      nowMs + 3000
    );
    expect(closeRes.status).toBe("created");

    // 4. Void the closed-shift drawer expense via safe -> succeeds & acquires lock
    const void1Id = nextUlid();
    const void1Res = await pushOne(
      1,
      "expenses",
      void1Id,
      {
        id: void1Id,
        expenseNo: "EXP-V-D1-00003",
        branchId,
        deviceId: device1Id,
        createdBy: managerMemberId,
        categoryId,
        source: "safe",
        shiftId: null,
        amount: -7500,
        note: "إلغاء خطأ",
        voidOfId: exp1Id,
      },
      nowMs + 4000
    );
    expect(void1Res.status).toBe("created");

    const lockSnap = await db
      .doc(`companies/${companyId}/expenseVoidLocks/${exp1Id}`)
      .get();
    expect(lockSnap.exists).toBe(true);
    expect(lockSnap.data()?.voidId).toBe(void1Id);

    // Wait for dailySummary projector: expensesTotal drops to 12000
    await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/dailySummaries/${branchId}_${businessDay}`)
        .get();
      return snap.exists && snap.data()?.expensesTotal === 12000
        ? snap.data()!
        : null;
    });

    // 5. Second void of exp1Id from Device 2 is REJECTED (`expense_already_voided`)
    const void2Id = nextUlid();
    const void2Res = await pushOne(
      2,
      "expenses",
      void2Id,
      {
        id: void2Id,
        branchId,
        deviceId: device2Id,
        createdBy: managerMemberId,
        categoryId,
        source: "safe",
        shiftId: null,
        amount: -7500,
        note: "محاولة إلغاء مكررة",
        voidOfId: exp1Id,
      },
      nowMs + 5000
    );
    expect(void2Res.status).toBe("failed");
    expect(void2Res.reason).toBe("expense_already_voided");

    const void2Snap = await db
      .doc(`companies/${companyId}/expenses/${void2Id}`)
      .get();
    expect(void2Snap.exists).toBe(false);
  });
});
