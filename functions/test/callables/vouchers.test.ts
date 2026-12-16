import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { nextUlid } from "../../src/core/ulid";
import { CASH_CUSTOMER_ID } from "../../src/core/vouchers";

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

describe("Step 13 Vouchers + ShiftClose syncPush & double-void lock (TAS2-46, Emulators)", () => {
  const suffix = Date.now();
  const ownerUid = `vch_owner_${suffix}`;

  let ownerToken: string;
  let companyId: string;
  let branchId: string;
  let ownerMemberId: string;
  let accountantMemberId: string;
  let cashierMemberId: string;
  let customerId: string;
  let supplierId: string;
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
    payload: Record<string, unknown>
  ): Promise<{ seq: number; status: string; reason?: string }> {
    const nowMs = Date.now();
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
        code: `VCH${String(suffix).slice(-6)}`,
        legalName: "شركة السندات والآجل",
        tradeName: "ماركت السندات",
        ownerDisplayName: "مالك السندات",
        modules: [
          "core",
          "sync_admin",
          "cash_shifts",
          "parties",
          "credit",
        ],
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerMemberId = created.result!.memberId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    accountantMemberId = nextUlid();
    await db
      .doc(`companies/${companyId}/members/${accountantMemberId}`)
      .set({
        id: accountantMemberId,
        companyId,
        uid: null,
        displayName: "محاسب السندات",
        roleId: "accountant",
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
        displayName: "كاشير بدون تحصيل",
        roleId: "cashier",
        branchIds: [branchId],
        status: "active",
        revision: 1,
        deletedAt: null,
      });

    customerId = nextUlid();
    supplierId = nextUlid();

    const act1 = await callFunction<{ deviceId: string; customToken: string }>(
      "activateDevice",
      { branchId, label: "SUNMI V3 Device 1" },
      ownerToken
    );
    expect(act1.status).toBe(200);
    device1Id = act1.result!.deviceId;
    device1Token = await signInWithCustomToken(act1.result!.customToken);

    const act2 = await callFunction<{ deviceId: string; customToken: string }>(
      "activateDevice",
      { branchId, label: "SUNMI V3 Device 2" },
      ownerToken
    );
    expect(act2.status).toBe(200);
    device2Id = act2.result!.deviceId;
    device2Token = await signInWithCustomToken(act2.result!.customToken);
  });

  it("enforces voucher validation, credit.collect RBAC, and open-shift checks", async () => {
    // 1. Cashier without credit.collect is rejected
    const forbidden = await pushOne(1, "vouchers", nextUlid(), {
      branchId,
      createdBy: cashierMemberId,
      kind: "receipt",
      customerId,
      supplierId: null,
      amount: 5000,
      method: "card",
    });
    expect(forbidden.status).toBe("failed");
    expect(forbidden.reason).toBe("credit_collect_forbidden");

    // 2. Cash customer rejected
    const cashCust = await pushOne(1, "vouchers", nextUlid(), {
      branchId,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId: CASH_CUSTOMER_ID,
      supplierId: null,
      amount: 5000,
      method: "card",
    });
    expect(cashCust.status).toBe("failed");
    expect(cashCust.reason).toBe("invalid_voucher_party");

    // 3. Cash voucher without shiftId rejected
    const missingShift = await pushOne(1, "vouchers", nextUlid(), {
      branchId,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId,
      supplierId: null,
      amount: 5000,
      method: "cash",
      shiftId: null,
    });
    expect(missingShift.status).toBe("failed");
    expect(missingShift.reason).toBe("voucher_shift_required");

    // 4. Cash voucher pointing to non-existent shift rejected
    const missingShiftTarget = await pushOne(1, "vouchers", nextUlid(), {
      branchId,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId,
      supplierId: null,
      amount: 5000,
      method: "cash",
      shiftId: nextUlid(),
    });
    expect(missingShiftTarget.status).toBe("failed");
    expect(missingShiftTarget.reason).toBe("target_shift_not_found");
  });

  it("accepts cash receipt + cash payment vouchers, closes shift with reconciled expectedCash, and rejects cash vouchers after close", async () => {
    const db = getFirestore();
    const shiftId = nextUlid();

    // Open shift on device 1 with 500.00 EGP opening cash
    const openRes = await pushOne(1, "shifts", shiftId, {
      id: shiftId,
      branchId,
      deviceId: device1Id,
      createdBy: ownerMemberId,
      cashierName: "مالك السندات",
      openingCash: 50000,
    });
    expect(openRes.status).toBe("created");

    // Cash voucher pushed from device 2 against device 1's shift is rejected
    const wrongDevice = await pushOne(2, "vouchers", nextUlid(), {
      branchId,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId,
      supplierId: null,
      amount: 2000,
      method: "cash",
      shiftId,
    });
    expect(wrongDevice.status).toBe("failed");
    expect(wrongDevice.reason).toBe("target_shift_device_mismatch");

    // 1. Customer cash receipt: +150.00 EGP (15000) -> customer balance -15000
    const receiptId = nextUlid();
    const rcvRes = await pushOne(1, "vouchers", receiptId, {
      id: receiptId,
      voucherNo: "RCV-D1-00001",
      branchId,
      deviceId: device1Id,
      createdBy: accountantMemberId,
      cashierName: "محاسب السندات",
      kind: "receipt",
      customerId,
      supplierId: null,
      partyName: "عميل السندات",
      amount: 15000,
      method: "cash",
      shiftId,
      voidOfId: null,
    });
    expect(rcvRes.status).toBe("created");

    // 2. Supplier cash payment: -45.00 EGP (4500) -> supplier balance +4500
    const paymentId = nextUlid();
    const payRes = await pushOne(1, "vouchers", paymentId, {
      id: paymentId,
      voucherNo: "PAY-D1-00002",
      branchId,
      deviceId: device1Id,
      createdBy: accountantMemberId,
      cashierName: "محاسب السندات",
      kind: "payment",
      customerId: null,
      supplierId,
      partyName: "مورد السندات",
      amount: 4500,
      method: "cash",
      shiftId,
      voidOfId: null,
    });
    expect(payRes.status).toBe("created");

    // Wait for projector to materialize both partyBalances
    const custBal = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/partyBalances/customer_${customerId}`)
        .get();
      if (!snap.exists || snap.data()?.balance !== -15000) return null;
      return snap.data()!;
    });
    expect(custBal.balance).toBe(-15000);

    const suppBal = await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/partyBalances/supplier_${supplierId}`)
        .get();
      if (!snap.exists || snap.data()?.balance !== 4500) return null;
      return snap.data()!;
    });
    expect(suppBal.balance).toBe(4500);

    // 3. Close shift with cashVoucherReceipts=15000 and cashVoucherPayments=4500
    // expectedCash = 50000 + 15000 - 4500 = 60500
    const closeRes = await pushOne(1, "shiftCloses", shiftId, {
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
      cashExpenses: 0,
      cashVoucherReceipts: 15000,
      cashVoucherPayments: 4500,
      expectedCash: 60500,
      countedCash: 60500,
      difference: 0,
    });
    expect(closeRes.status).toBe("created");

    // 4. Cash voucher pushed after shift close is rejected
    const afterClose = await pushOne(1, "vouchers", nextUlid(), {
      branchId,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId,
      supplierId: null,
      amount: 1000,
      method: "cash",
      shiftId,
    });
    expect(afterClose.status).toBe("failed");
    expect(afterClose.reason).toBe("target_shift_closed");
  });

  it("acquires voucherVoidLocks atomically and blocks a second void from another device or mismatched void payload", async () => {
    const db = getFirestore();
    const targetCustomer = nextUlid();
    const origId = nextUlid();

    // Commit a non-cash (card) customer receipt of 200.00 EGP (20000)
    const origRes = await pushOne(1, "vouchers", origId, {
      id: origId,
      voucherNo: "RCV-D1-00010",
      branchId,
      deviceId: device1Id,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId: targetCustomer,
      supplierId: null,
      partyName: "عميل الإلغاء",
      amount: 20000,
      method: "card",
      shiftId: null,
      voidOfId: null,
    });
    expect(origRes.status).toBe("created");

    await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/partyBalances/customer_${targetCustomer}`)
        .get();
      return snap.exists && snap.data()?.balance === -20000 ? snap.data() : null;
    });

    // Reject void with wrong amount
    const wrongAmount = await pushOne(1, "vouchers", nextUlid(), {
      branchId,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId: targetCustomer,
      supplierId: null,
      amount: 19999,
      method: "card",
      shiftId: null,
      voidOfId: origId,
    });
    expect(wrongAmount.status).toBe("failed");
    expect(wrongAmount.reason).toBe("voucher_void_amount_mismatch");

    // Device 1 voids the original voucher -> succeeds and writes voucherVoidLocks/{origId}
    const void1Id = nextUlid();
    const void1Res = await pushOne(1, "vouchers", void1Id, {
      id: void1Id,
      voucherNo: "RCV-V-D1-00011",
      branchId,
      deviceId: device1Id,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId: targetCustomer,
      supplierId: null,
      partyName: "عميل الإلغاء",
      amount: 20000,
      method: "card",
      shiftId: null,
      voidOfId: origId,
      note: "خطأ في المبلغ",
    });
    expect(void1Res.status).toBe("created");

    const lockSnap = await db
      .doc(`companies/${companyId}/voucherVoidLocks/${origId}`)
      .get();
    expect(lockSnap.exists).toBe(true);
    expect(lockSnap.data()?.voidId).toBe(void1Id);

    // Wait for projector to reverse customer balance back to 0
    await waitFor(async () => {
      const snap = await db
        .doc(`companies/${companyId}/partyBalances/customer_${targetCustomer}`)
        .get();
      return snap.exists && snap.data()?.balance === 0 ? snap.data() : null;
    });

    // Device 2 tries to void the SAME original voucher -> REJECTED!
    const void2Id = nextUlid();
    const void2Res = await pushOne(2, "vouchers", void2Id, {
      id: void2Id,
      voucherNo: "RCV-V-D2-00001",
      branchId,
      deviceId: device2Id,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId: targetCustomer,
      supplierId: null,
      partyName: "عميل الإلغاء",
      amount: 20000,
      method: "card",
      shiftId: null,
      voidOfId: origId,
      note: "محاولة إلغاء مكررة من جهاز آخر",
    });
    expect(void2Res.status).toBe("failed");
    expect(void2Res.reason).toBe("voucher_already_voided");

    // Rejected void doc was NOT created and customer balance remains 0
    const void2Snap = await db
      .doc(`companies/${companyId}/vouchers/${void2Id}`)
      .get();
    expect(void2Snap.exists).toBe(false);

    const finalBalSnap = await db
      .doc(`companies/${companyId}/partyBalances/customer_${targetCustomer}`)
      .get();
    expect(finalBalSnap.data()?.balance).toBe(0);

    // Voiding the reversal voucher itself is also rejected
    const voidOfVoid = await pushOne(1, "vouchers", nextUlid(), {
      branchId,
      createdBy: accountantMemberId,
      kind: "receipt",
      customerId: targetCustomer,
      supplierId: null,
      amount: 20000,
      method: "card",
      shiftId: null,
      voidOfId: void1Id,
    });
    expect(voidOfVoid.status).toBe("failed");
    expect(voidOfVoid.reason).toBe("cannot_void_reversal");
  });
});
