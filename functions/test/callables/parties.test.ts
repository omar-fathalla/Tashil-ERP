import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { CASH_CUSTOMER_ID, CASH_CUSTOMER_NAME } from "../../src/core/parties";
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

describe("Step 08 Parties callables: Cash Customer, upsertMaster, ensureCashCustomer & offline customer_create (Emulators)", () => {
  const suffix = Date.now();
  const ownerUid = `parties_owner_${suffix}`;
  const superAdminUid = `parties_sa_${suffix}`;

  let ownerToken: string;
  let superAdminToken: string;
  let companyId: string;
  let branchId: string;
  let memberId: string;
  let deviceId: string;
  let deviceToken: string;

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();

    await auth.createUser({
      uid: ownerUid,
      email: `${ownerUid}@tashil.test`,
      password: "Password123!",
    });
    await auth.createUser({
      uid: superAdminUid,
      email: `${superAdminUid}@tashil.test`,
      password: "Password123!",
    });
    await auth.setCustomUserClaims(superAdminUid, { sa: true });

    ownerToken = await freshIdTokenForUid(ownerUid);
    superAdminToken = await freshIdTokenForUid(superAdminUid);

    const created = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
      cashCustomerId: string;
    }>(
      "createCompany",
      {
        code: `PRT${String(suffix).slice(-6)}`,
        legalName: "شركة أطراف للتجارة",
        tradeName: "سوبر ماركت الأطراف",
        ownerDisplayName: "محمود صاحب المحل",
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
    memberId = created.result!.memberId;
    expect(created.result!.cashCustomerId).toBe(CASH_CUSTOMER_ID);

    ownerToken = await freshIdTokenForUid(ownerUid);

    // Activate a POS device so we can test offline `customer_create` via syncPush.
    const act = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId,
        label: "SUNMI V3 Parties",
      },
      ownerToken
    );
    expect(act.status).toBe(200);
    deviceId = act.result!.deviceId;
    deviceToken = await signInWithCustomToken(act.result!.customToken);
  });

  it("AC #2: createCompany seeds default Cash Customer and upsertMaster blocks delete/deactivate", async () => {
    const db = getFirestore();
    const cashSnap = await db
      .doc(`companies/${companyId}/customers/${CASH_CUSTOMER_ID}`)
      .get();
    expect(cashSnap.exists).toBe(true);
    expect(cashSnap.data()?.name).toBe(CASH_CUSTOMER_NAME);
    expect(cashSnap.data()?.isSystem).toBe(true);
    expect(cashSnap.data()?.revision).toBe(1);
    expect(cashSnap.data()?.deletedAt).toBeNull();

    // Deleting cash customer must fail with FAILED_PRECONDITION.
    const delRes = await callFunction(
      "upsertMaster",
      {
        collection: "customers",
        id: CASH_CUSTOMER_ID,
        delete: true,
        expectedRevision: 1,
      },
      ownerToken
    );
    expect(delRes.status).toBe(400);
    expect(delRes.error?.status).toBe("FAILED_PRECONDITION");

    // Deactivating cash customer must also fail.
    const deactRes = await callFunction(
      "upsertMaster",
      {
        collection: "customers",
        id: CASH_CUSTOMER_ID,
        expectedRevision: 1,
        data: {
          name: CASH_CUSTOMER_NAME,
          phone: "",
          isActive: false,
        },
      },
      ownerToken
    );
    expect(deactRes.status).toBe(400);
    expect(deactRes.error?.status).toBe("FAILED_PRECONDITION");
  });

  it("ensureCashCustomer backfills legacy companies missing a Cash Customer idempotently", async () => {
    const db = getFirestore();
    const legacyCompanyId = nextUlid();
    await db.doc(`companies/${legacyCompanyId}`).set({
      id: legacyCompanyId,
      code: "LEG01",
      legalName: "شركة قديمة",
      tradeName: "محل قديم",
      status: "active",
      revision: 1,
    });

    const firstRun = await callFunction<{
      migrated: Array<{ companyId: string; action: string; revision: number }>;
    }>(
      "ensureCashCustomer",
      { companyId: legacyCompanyId },
      superAdminToken
    );
    expect(firstRun.status).toBe(200);
    expect(firstRun.result?.migrated).toEqual([
      {
        companyId: legacyCompanyId,
        customerId: CASH_CUSTOMER_ID,
        action: "created",
        revision: 1,
      },
    ]);

    const secondRun = await callFunction<{
      migrated: Array<{ companyId: string; action: string; revision: number }>;
    }>(
      "ensureCashCustomer",
      { companyId: legacyCompanyId },
      superAdminToken
    );
    expect(secondRun.status).toBe(200);
    expect(secondRun.result?.migrated[0]?.action).toBe("exists");
  });

  it("AC #1: syncPush converts offline customer_create into reference revision=1 with same ULID, then supports online edits & idempotent retry", async () => {
    const db = getFirestore();
    const offlineCustomerId = nextUlid();
    const deviceTime = Date.now();
    const payload: Record<string, unknown> = {
      id: offlineCustomerId,
      name: "أحمد عبد الله (أوفلاين)",
      phone: "+20 100-777-8899",
      buyerType: "P",
      creditLimit: 25000,
      isActive: true,
      deviceId,
      deviceSeq: 1,
      deviceTime,
      createdBy: memberId,
    };
    const hash = computePayloadHash(payload);

    // 1. Device pushes offline `customer_create` via syncPush.
    const pushRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 1,
            collection: "customers",
            docType: "customer_create",
            docId: offlineCustomerId,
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

    // 2. Firestore document is now a canonical reference doc (`revision = 1`,
    //    normalized phone `01007778899`, same ULID, `deletedAt: null`).
    const docRef = db.doc(
      `companies/${companyId}/customers/${offlineCustomerId}`
    );
    const snap = await docRef.get();
    expect(snap.exists).toBe(true);
    expect(snap.data()?.id).toBe(offlineCustomerId);
    expect(snap.data()?.name).toBe("أحمد عبد الله (أوفلاين)");
    expect(snap.data()?.phone).toBe("01007778899");
    expect(snap.data()?.creditLimit).toBe(25000);
    expect(snap.data()?.revision).toBe(1);
    expect(snap.data()?.deletedAt).toBeNull();
    expect(snap.data()?.updatedAt).toBeDefined();

    // 3. Admin/Owner edits the synced customer online via upsertMaster
    //    (`expectedRevision: 1 -> revision: 2`).
    const editRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "customers",
        id: offlineCustomerId,
        expectedRevision: 1,
        data: {
          name: "أحمد عبد الله (معدّل)",
          phone: "٠١٠١٩٩٩٨٨٧٧",
          buyerType: "P",
          creditLimit: 50000,
          isActive: true,
        },
      },
      ownerToken
    );
    expect(editRes.status).toBe(200);
    expect(editRes.result?.revision).toBe(2);

    const editedSnap = await docRef.get();
    expect(editedSnap.data()?.phone).toBe("01019998877");
    expect(editedSnap.data()?.revision).toBe(2);

    // 4. Late retry of the original `customer_create` outbox row still ACKs as
    //    `duplicate` (never a false conflict!).
    const retryRes = await callFunction<{
      results: Array<{ seq: number; status: string }>;
    }>(
      "syncPush",
      {
        docs: [
          {
            seq: 1,
            collection: "customers",
            docType: "customer_create",
            docId: offlineCustomerId,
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
});
