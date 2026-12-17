import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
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

describe("Admin operations callables — resolveDeadLetter & retryProjectionFailure (TAS2-73)", () => {
  const suffix = Date.now();
  const ownerUid = `ops_owner_${suffix}`;
  const cashierUid = `ops_cashier_${suffix}`;
  const attackerUid = `ops_attacker_${suffix}`;
  const superAdminUid = `ops_sa_${suffix}`;

  let companyId = "";
  let branchId = "";
  let deviceId = "";
  let productId = "";

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    const db = getFirestore();

    for (const uid of [ownerUid, cashierUid, attackerUid, superAdminUid]) {
      await auth.createUser({ uid, email: `${uid}@tashil.test` });
    }
    await auth.setCustomUserClaims(superAdminUid, { sa: true });

    const ownerInitToken = await freshIdTokenForUid(ownerUid);
    const createRes = await callFunction<{
      companyId: string;
      branchId: string;
    }>(
      "createCompany",
      {
        code: `OPS${suffix.toString().slice(-5)}`,
        legalName: "شركة عمليات تسهيل",
        tradeName: "عمليات تسهيل",
        ownerDisplayName: "المالك",
        ownerPin: "2580",
        branchName: "الفرع الرئيسي",
        branchCode: "MAIN",
      },
      ownerInitToken
    );
    expect(createRes.status).toBe(200);
    companyId = createRes.result!.companyId;
    branchId = createRes.result!.branchId;

    const ownerToken = await freshIdTokenForUid(ownerUid);

    // Create a cashier without `admin.settings` permission.
    const cashierRes = await callFunction<{ memberId: string }>(
      "upsertMember",
      {
        displayName: "كاشير تجريبي",
        uid: cashierUid,
        roleId: "cashier",
        branchIds: [branchId],
        status: "active",
      },
      ownerToken
    );
    expect(cashierRes.status).toBe(200);

    // Create attacker company so attacker has valid claims for another tenant.
    const attackerInitToken = await freshIdTokenForUid(attackerUid);
    const attackerCo = await callFunction<{ companyId: string }>(
      "createCompany",
      {
        code: `ATK${suffix.toString().slice(-5)}`,
        legalName: "شركة أخرى",
        tradeName: "أخرى",
        ownerDisplayName: "مهاجم",
        ownerPin: "2580",
        branchName: "فرع",
        branchCode: "ATK",
      },
      attackerInitToken
    );
    expect(attackerCo.status).toBe(200);

    // Activate a POS device so we have a valid deviceId for projection retry tests.
    const devRes = await callFunction<{ deviceId: string }>(
      "activateDevice",
      {
        branchId,
        label: "كاشير 1",
      },
      ownerToken
    );
    expect(devRes.status).toBe(200);
    deviceId = devRes.result!.deviceId;

    // Seed a product for retryProjectionFailure test.
    productId = nextUlid();
    await db.doc(`companies/${companyId}/products/${productId}`).set({
      id: productId,
      companyId,
      name: "منتج اختبار",
      baseUnitId: nextUlid(),
      sellingPrice: 1000,
      costPrice: 600,
      trackStock: true,
      isActive: true,
      revision: 1,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });

  it("rejects unauthenticated, non-privileged cashier, and cross-tenant callers", async () => {
    const db = getFirestore();
    const dlId = `${deviceId}_901`;
    await db.doc(`companies/${companyId}/syncDeadLetters/${dlId}`).set({
      id: dlId,
      companyId,
      branchId,
      deviceId,
      seq: 901,
      collection: "sales",
      docId: nextUlid(),
      reason: "hash_conflict",
      createdAt: FieldValue.serverTimestamp(),
    });

    // Unauthenticated
    const unauthRes = await callFunction("resolveDeadLetter", {
      companyId,
      deadLetterId: dlId,
    });
    expect(unauthRes.status).toBe(401);

    // Cashier lacks `admin.settings`
    const cashierToken = await freshIdTokenForUid(cashierUid);
    const cashierRes = await callFunction(
      "resolveDeadLetter",
      { deadLetterId: dlId },
      cashierToken
    );
    expect(cashierRes.status).toBe(403);

    // Cross-tenant owner cannot resolve another company's dead letter
    const attackerToken = await freshIdTokenForUid(attackerUid);
    const attackerRes = await callFunction(
      "resolveDeadLetter",
      { companyId, deadLetterId: dlId },
      attackerToken
    );
    expect(attackerRes.status).toBe(403);
  });

  it("resolves a dead letter idempotently and writes an auditLogs record", async () => {
    const db = getFirestore();
    const dlId = `${deviceId}_902`;
    await db.doc(`companies/${companyId}/syncDeadLetters/${dlId}`).set({
      id: dlId,
      companyId,
      branchId,
      deviceId,
      seq: 902,
      collection: "sales",
      docId: nextUlid(),
      reason: "hash_conflict",
      createdAt: FieldValue.serverTimestamp(),
    });

    const ownerToken = await freshIdTokenForUid(ownerUid);
    const res1 = await callFunction<{
      deadLetterId: string;
      status: string;
      alreadyResolved: boolean;
    }>(
      "resolveDeadLetter",
      {
        deadLetterId: dlId,
        resolutionNote: "تمت مراجعة الفاتورة المكررة يدوياً",
      },
      ownerToken
    );
    expect(res1.status).toBe(200);
    expect(res1.result).toMatchObject({
      deadLetterId: dlId,
      status: "resolved",
      alreadyResolved: false,
    });

    const dlSnap = await db
      .doc(`companies/${companyId}/syncDeadLetters/${dlId}`)
      .get();
    expect(dlSnap.data()?.status).toBe("resolved");
    expect(dlSnap.data()?.resolutionNote).toBe(
      "تمت مراجعة الفاتورة المكررة يدوياً"
    );
    expect(dlSnap.data()?.resolvedAt).toBeDefined();

    const auditsSnap = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("targetId", "==", dlId)
      .where("action", "==", "sync.dead_letter_resolved")
      .get();
    expect(auditsSnap.size).toBe(1);

    // Idempotent second call does not create duplicate audit entries.
    const res2 = await callFunction<{ alreadyResolved: boolean }>(
      "resolveDeadLetter",
      { deadLetterId: dlId },
      ownerToken
    );
    expect(res2.status).toBe(200);
    expect(res2.result?.alreadyResolved).toBe(true);
    const auditsAfter = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("targetId", "==", dlId)
      .where("action", "==", "sync.dead_letter_resolved")
      .get();
    expect(auditsAfter.size).toBe(1);
  });

  it("retries a failed projection document via retryProjectionFailure and resolves it", async () => {
    const db = getFirestore();
    const openId = nextUlid();
    const failureId = `openingBalances_${openId}`;
    const nowMs = Date.now();

    // Seed a valid openingBalances document that failed projection earlier.
    await db.doc(`companies/${companyId}/openingBalances/${openId}`).set({
      id: openId,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTime: Timestamp.fromMillis(nowMs),
      deviceTimeMs: nowMs,
      businessDay: "20261217",
      lines: [
        {
          lineNo: 1,
          productId,
          quantityMilli: 5000,
          unitCost: 600,
        },
      ],
      createdBy: "owner",
    });

    await db
      .doc(`companies/${companyId}/projectionFailures/${failureId}`)
      .set({
        id: failureId,
        companyId,
        collection: "openingBalances",
        docId: openId,
        deviceId,
        deviceSeq: 1,
        branchId,
        errorKind: "transient",
        errorMessage: "Simulated timeout",
        status: "failed",
        attempts: 3,
        lastFailedAt: FieldValue.serverTimestamp(),
      });

    // Super admin operating across tenant boundary without membership doc.
    const saToken = await freshIdTokenForUid(superAdminUid);
    const retryRes = await callFunction<{
      status: string;
      resolved: boolean;
      outcome: string;
    }>(
      "retryProjectionFailure",
      {
        companyId,
        failureId,
        action: "retry",
      },
      saToken
    );

    expect(retryRes.status).toBe(200);
    expect(retryRes.result).toMatchObject({
      status: "resolved",
      resolved: true,
    });

    const failureSnap = await db
      .doc(`companies/${companyId}/projectionFailures/${failureId}`)
      .get();
    expect(failureSnap.data()?.status).toBe("resolved");

    // Verify stockLevels was actually projected (+5 units = 5000 milli).
    const stockSnap = await db
      .doc(`companies/${companyId}/stockLevels/${branchId}_${productId}`)
      .get();
    expect(stockSnap.exists).toBe(true);
    expect(stockSnap.data()?.quantityMilli).toBe(5000);
  });

  it("allows dismissing a non-retryable projection failure and logs audit entry", async () => {
    const db = getFirestore();
    const failureId = `gap_${deviceId}_99`;
    await db
      .doc(`companies/${companyId}/projectionFailures/${failureId}`)
      .set({
        id: failureId,
        companyId,
        collection: "projection_gap",
        docId: `${deviceId}_99`,
        deviceId,
        deviceSeq: 99,
        branchId,
        errorKind: "permanent",
        errorMessage: "Missing sequence gap",
        status: "failed",
        attempts: 1,
        lastFailedAt: FieldValue.serverTimestamp(),
      });

    const ownerToken = await freshIdTokenForUid(ownerUid);
    const dismissRes = await callFunction<{
      status: string;
      resolved: boolean;
      outcome: string;
    }>(
      "retryProjectionFailure",
      {
        failureId,
        action: "dismiss",
        note: "تم التحقق من التسلسل",
      },
      ownerToken
    );

    expect(dismissRes.status).toBe(200);
    expect(dismissRes.result).toMatchObject({
      status: "resolved",
      resolved: true,
      outcome: "dismissed",
    });

    const auditsSnap = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("targetId", "==", failureId)
      .where("action", "==", "projector.failure_dismissed")
      .get();
    expect(auditsSnap.size).toBe(1);
  });
});
