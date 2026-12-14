import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { verifyPin } from "../../src/core/pin";
import { isValidUlid, nextUlid } from "../../src/core/ulid";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";
const FUNCTIONS_HOST =
  process.env.FUNCTIONS_EMULATOR_HOST ?? "127.0.0.1:5001";
const AUTH_HOST = process.env.FIREBASE_AUTH_EMULATOR_HOST ?? "127.0.0.1:9099";

async function callFunction<T>(
  name: string,
  data: Record<string, unknown>,
  idToken?: string
): Promise<{ status: number; result?: T; error?: { status?: string; message?: string } }> {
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

describe("Core tenancy callables (Auth + Firestore + Functions Emulators)", () => {
  const ownerUid = `owner_${Date.now()}`;
  const managerUid = `manager_${Date.now()}`;
  const superAdminUid = `sa_${Date.now()}`;

  let companyId = "";
  let branchId = "";
  let ownerMemberId = "";
  let deviceId = "";

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    await auth.createUser({ uid: ownerUid, email: `${ownerUid}@tashil.test` });
    await auth.createUser({ uid: managerUid, email: `${managerUid}@tashil.test` });
    await auth.createUser({
      uid: superAdminUid,
      email: `${superAdminUid}@tashil.test`,
    });
    await auth.setCustomUserClaims(superAdminUid, { sa: true });
  });

  it("createCompany creates company, roles, branch, owner member, and owner claims", async () => {
    const token = await freshIdTokenForUid(ownerUid);
    const code = `SHOP${String(Date.now()).slice(-6)}`;

    const res = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
      code: string;
      modules: string[];
      claims: {
        cid: string;
        mid: string;
        role: string;
        mods: string[];
        pv: number;
      };
    }>(
      "createCompany",
      {
        code,
        legalName: "شركة السعادة للتجارة",
        tradeName: "سوبر ماركت السعادة",
        branchName: "فرع مدينة نصر",
        branchCode: "NASR1",
        ownerDisplayName: "أحمد محمود",
        ownerPin: "2580",
      },
      token
    );

    expect(res.status).toBe(200);
    expect(res.result).toBeDefined();
    companyId = res.result!.companyId;
    branchId = res.result!.branchId;
    ownerMemberId = res.result!.memberId;

    expect(isValidUlid(companyId)).toBe(true);
    expect(isValidUlid(branchId)).toBe(true);
    expect(isValidUlid(ownerMemberId)).toBe(true);
    expect(res.result!.claims.cid).toBe(companyId);
    expect(res.result!.claims.mid).toBe(ownerMemberId);
    expect(res.result!.claims.role).toBe("owner");
    expect(res.result!.claims.pv).toBe(1);
    expect(res.result!.claims.mods).toEqual(
      expect.arrayContaining(["core", "sync_admin", "products", "inventory", "cash_shifts", "pos"])
    );

    // Verify Auth custom claims persisted on the user record.
    const authUser = await getAuth().getUser(ownerUid);
    expect(authUser.customClaims).toMatchObject({
      cid: companyId,
      mid: ownerMemberId,
      role: "owner",
      pv: 1,
    });

    // Verify Firestore documents exist (company, 5 roles, owner pin hash).
    const db = getFirestore();
    const rolesSnap = await db.collection(`companies/${companyId}/roles`).get();
    expect(rolesSnap.docs.map((d) => d.id).sort()).toEqual([
      "accountant",
      "cashier",
      "manager",
      "owner",
      "storekeeper",
    ]);
    const ownerDoc = await db
      .doc(`companies/${companyId}/members/${ownerMemberId}`)
      .get();
    expect(verifyPin("2580", String(ownerDoc.data()?.pinHash))).toBe(true);

    // Duplicate company code must be rejected.
    const dupRes = await callFunction(
      "createCompany",
      {
        code,
        legalName: "Duplicate",
        tradeName: "Duplicate",
        ownerDisplayName: "Dup",
      },
      token
    );
    expect(dupRes.status).toBe(409);
    expect(dupRes.error?.status).toBe("ALREADY_EXISTS");
  });

  it("upsertMember creates PIN-only cashier and Auth-linked manager, and blocks last-owner demotion", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);

    // 1. PIN-only cashier (no Firebase Auth UID).
    const cashierRes = await callFunction<{ memberId: string; roleId: string }>(
      "upsertMember",
      {
        displayName: "كاشير وردية الصبح",
        roleId: "cashier",
        branchIds: [branchId],
        pin: "4321",
      },
      ownerToken
    );
    expect(cashierRes.status).toBe(200);
    const cashierDoc = await getFirestore()
      .doc(`companies/${companyId}/members/${cashierRes.result!.memberId}`)
      .get();
    expect(cashierDoc.data()?.uid).toBeNull();
    expect(verifyPin("4321", String(cashierDoc.data()?.pinHash))).toBe(true);

    // 2. Auth-linked manager receives immediate Custom Claims.
    const managerRes = await callFunction<{
      memberId: string;
      claims: { cid: string; mid: string; role: string; bids: string[]; pv: number };
    }>(
      "upsertMember",
      {
        displayName: "مدير الفرع",
        uid: managerUid,
        roleId: "manager",
        branchIds: [branchId],
        pin: "9876",
      },
      ownerToken
    );
    expect(managerRes.status).toBe(200);
    expect(managerRes.result!.claims).toMatchObject({
      cid: companyId,
      role: "manager",
      bids: [branchId],
    });
    const managerUser = await getAuth().getUser(managerUid);
    expect(managerUser.customClaims?.role).toBe("manager");

    // 3. Guard against demoting the last active owner.
    const demoteRes = await callFunction(
      "upsertMember",
      {
        memberId: ownerMemberId,
        displayName: "أحمد محمود",
        uid: ownerUid,
        roleId: "manager",
        branchIds: [],
      },
      ownerToken
    );
    expect(demoteRes.status).toBe(400);
    expect(demoteRes.error?.status).toBe("FAILED_PRECONDITION");
  });

  it("setCompanyModules enforces dependencies and refreshes member claims", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);
    const saToken = await freshIdTokenForUid(superAdminUid);

    // Non-super-admin cannot change modules.
    const forbidden = await callFunction(
      "setCompanyModules",
      { companyId, modules: ["core", "sync_admin"] },
      ownerToken
    );
    expect(forbidden.status).toBe(403);
    expect(forbidden.error?.status).toBe("PERMISSION_DENIED");

    // Missing dependencies for `pos` must be rejected.
    const invalidDeps = await callFunction(
      "setCompanyModules",
      { companyId, modules: ["core", "sync_admin", "pos"] },
      saToken
    );
    expect(invalidDeps.status).toBe(400);
    expect(invalidDeps.error?.status).toBe("FAILED_PRECONDITION");

    // Valid module set updates modules, bumps pv, and refreshes owner + manager claims.
    const validRes = await callFunction<{
      modules: string[];
      permissionsVersion: number;
      refreshedUsers: number;
    }>(
      "setCompanyModules",
      {
        companyId,
        modules: [
          "core",
          "sync_admin",
          "products",
          "inventory",
          "cash_shifts",
          "pos",
          "parties",
          "credit",
        ],
      },
      saToken
    );
    expect(validRes.status).toBe(200);
    expect(validRes.result!.modules).toContain("credit");
    expect(validRes.result!.refreshedUsers).toBeGreaterThanOrEqual(2);

    const refreshedOwner = await getAuth().getUser(ownerUid);
    expect(refreshedOwner.customClaims?.mods).toContain("credit");
    expect(refreshedOwner.customClaims?.pv).toBe(validRes.result!.permissionsVersion);
  });

  it("activateDevice reserves invoicePrefix, mints customToken with device claims, and rejects warehouses", async () => {
    const managerToken = await freshIdTokenForUid(managerUid);

    const res = await callFunction<{
      deviceId: string;
      deviceUid: string;
      invoicePrefix: string;
      customToken: string;
      claims: { cid: string; role: string; did: string; bid: string; pv: number };
    }>(
      "activateDevice",
      {
        branchId,
        label: "SUNMI V3 Counter 1",
        serialNo: "V3-SN-001",
      },
      managerToken
    );

    expect(res.status).toBe(200);
    deviceId = res.result!.deviceId;
    expect(isValidUlid(deviceId)).toBe(true);
    expect(res.result!.deviceUid).toBe(`device_${deviceId}`);
    expect(res.result!.invoicePrefix).toBe("D1");
    expect(res.result!.claims).toMatchObject({
      cid: companyId,
      role: "device",
      did: deviceId,
      bid: branchId,
    });

    // Returned customToken must sign in cleanly on Auth Emulator with device claims.
    const deviceIdToken = await signInWithCustomToken(res.result!.customToken);
    expect(deviceIdToken.length).toBeGreaterThan(20);

    // Activating on a warehouse branch must fail (core-schema §2.3).
    const warehouseId = nextUlid();
    await getFirestore()
      .doc(`companies/${companyId}/branches/${warehouseId}`)
      .set({
        id: warehouseId,
        companyId,
        name: "المخزن الرئيسي",
        code: "WH1",
        kind: "warehouse",
        isActive: true,
        deletedAt: null,
        revision: 1,
      });

    const ownerToken = await freshIdTokenForUid(ownerUid);
    const whRes = await callFunction(
      "activateDevice",
      { branchId: warehouseId, label: "Invalid POS" },
      ownerToken
    );
    expect(whRes.status).toBe(400);
    expect(whRes.error?.status).toBe("FAILED_PRECONDITION");
  });

  it("revokeDevice supports soft revocation (sync-strategy §3.2) and immediate lockout", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);

    const softRes = await callFunction<{
      deviceId: string;
      status: string;
      immediateLockout: boolean;
    }>(
      "revokeDevice",
      {
        deviceId,
        reason: "End of shift handover",
        immediateLockout: false,
      },
      ownerToken
    );
    expect(softRes.status).toBe(200);
    expect(softRes.result!.status).toBe("revoked");
    expect(softRes.result!.immediateLockout).toBe(false);

    // Auth account remains enabled during soft revocation so queued receipts flush.
    const softDeviceUser = await getAuth().getUser(`device_${deviceId}`);
    expect(softDeviceUser.disabled).toBe(false);

    // Immediate lockout disables the Auth account for stolen devices.
    const hardRes = await callFunction<{ immediateLockout: boolean }>(
      "revokeDevice",
      {
        deviceId,
        reason: "Device stolen",
        immediateLockout: true,
      },
      ownerToken
    );
    expect(hardRes.status).toBe(200);
    expect(hardRes.result!.immediateLockout).toBe(true);
    const lockedUser = await getAuth().getUser(`device_${deviceId}`);
    expect(lockedUser.disabled).toBe(true);
  });

  it("refreshClaims recomputes member claims from Firestore", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);
    const res = await callFunction<{
      claims: { cid: string; mid: string; role: string; mods: string[]; pv: number };
    }>("refreshClaims", {}, ownerToken);

    expect(res.status).toBe(200);
    expect(res.result!.claims.cid).toBe(companyId);
    expect(res.result!.claims.mid).toBe(ownerMemberId);
    expect(res.result!.claims.role).toBe("owner");
    expect(res.result!.claims.mods).toContain("credit");
  });
});
