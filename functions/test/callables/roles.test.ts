import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { PERMISSIONS } from "../../src/core/permissions";
import { isValidUlid } from "../../src/core/ulid";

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

async function freshIdTokenForUid(uid: string): Promise<string> {
  const auth = getAuth();
  const user = await auth.getUser(uid);
  const customToken = await auth.createCustomToken(uid, user.customClaims);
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

describe("upsertRole callable — fine-grained roles, discount caps & auditLogs (TAS2-36)", () => {
  const suffix = Date.now();
  const ownerUid = `roles_owner_${suffix}`;
  const managerUid = `roles_mgr_${suffix}`;
  const delegatedAdminUid = `roles_admin_${suffix}`;

  let companyId = "";
  let customRoleId = "";

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    await auth.createUser({ uid: ownerUid, email: `${ownerUid}@tashil.test` });
    await auth.createUser({
      uid: managerUid,
      email: `${managerUid}@tashil.test`,
    });
    await auth.createUser({
      uid: delegatedAdminUid,
      email: `${delegatedAdminUid}@tashil.test`,
    });

    const ownerToken = await freshIdTokenForUid(ownerUid);
    const created = await callFunction<{ companyId: string }>(
      "createCompany",
      {
        code: `RL${String(suffix).slice(-6)}`,
        legalName: "شركة صلاحيات",
        tradeName: "سوبر ماركت الصلاحيات",
        ownerDisplayName: "صاحب المحل",
        ownerPin: "1234",
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;

    // Add a default manager (who does NOT have `admin.roles`).
    const refreshedOwnerToken = await freshIdTokenForUid(ownerUid);
    const mgrRes = await callFunction<{ memberId: string }>(
      "upsertMember",
      {
        displayName: "مدير بدون صلاحية أدوار",
        uid: managerUid,
        roleId: "manager",
        pin: "2222",
      },
      refreshedOwnerToken
    );
    expect(mgrRes.status).toBe(200);
  });

  it("rejects unauthenticated and invalid payloads", async () => {
    const unauth = await callFunction("upsertRole", {
      name: "مشرف",
      permissions: [PERMISSIONS.posSell],
    });
    expect(unauth.error?.status).toBe("UNAUTHENTICATED");

    const ownerToken = await freshIdTokenForUid(ownerUid);
    const badPerm = await callFunction(
      "upsertRole",
      {
        name: "مشرف",
        permissions: ["unknown.permission"],
      },
      ownerToken
    );
    expect(badPerm.error?.status).toBe("INVALID_ARGUMENT");

    const badDiscount = await callFunction(
      "upsertRole",
      {
        name: "مشرف",
        permissions: [PERMISSIONS.posDiscount],
        maxDiscountBp: 15000,
      },
      ownerToken
    );
    expect(badDiscount.error?.status).toBe("INVALID_ARGUMENT");
  });

  it("blocks callers without admin.roles permission", async () => {
    const managerToken = await freshIdTokenForUid(managerUid);
    const res = await callFunction(
      "upsertRole",
      {
        roleId: "cashier",
        name: "كاشير",
        permissions: [PERMISSIONS.posSell, PERMISSIONS.posDiscount],
        maxDiscountBp: 500,
      },
      managerToken
    );
    expect(res.error?.status).toBe("PERMISSION_DENIED");
  });

  it("creates a custom role with ULID, bumps permissionsVersion, and appends auditLogs", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);
    const res = await callFunction<{
      roleId: string;
      name: string;
      isSystem: boolean;
      permissions: string[];
      maxDiscountBp: number;
      revision: number;
      permissionsVersion: number;
      auditLogId: string;
    }>(
      "upsertRole",
      {
        name: "مشرف وردية",
        nameEn: "Shift Supervisor",
        permissions: [
          PERMISSIONS.posSell,
          PERMISSIONS.posDiscount,
          PERMISSIONS.posCancel,
          PERMISSIONS.posRefund,
          PERMISSIONS.adminRoles,
        ],
        maxDiscountBp: 1500,
      },
      ownerToken
    );

    expect(res.status).toBe(200);
    expect(isValidUlid(res.result!.roleId)).toBe(true);
    expect(res.result!.isSystem).toBe(false);
    expect(res.result!.maxDiscountBp).toBe(1500);
    expect(res.result!.revision).toBe(1);
    expect(isValidUlid(res.result!.auditLogId)).toBe(true);

    customRoleId = res.result!.roleId;

    const db = getFirestore();
    const roleSnap = await db
      .doc(`companies/${companyId}/roles/${customRoleId}`)
      .get();
    expect(roleSnap.exists).toBe(true);
    expect(roleSnap.data()?.maxDiscountBp).toBe(1500);
    expect(roleSnap.data()?.permissions).toEqual(
      [
        PERMISSIONS.adminRoles,
        PERMISSIONS.posCancel,
        PERMISSIONS.posDiscount,
        PERMISSIONS.posRefund,
        PERMISSIONS.posSell,
      ].sort()
    );

    const auditSnap = await db
      .doc(`companies/${companyId}/auditLogs/${res.result!.auditLogId}`)
      .get();
    expect(auditSnap.exists).toBe(true);
    expect(auditSnap.data()?.action).toBe("role.create");
    expect(auditSnap.data()?.entityId).toBe(customRoleId);
    expect(auditSnap.data()?.before).toBeNull();
    expect(auditSnap.data()?.after).toMatchObject({
      name: "مشرف وردية",
      maxDiscountBp: 1500,
    });
  });

  it("updates a system role preserving isSystem=true and incrementing revision", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);
    const res = await callFunction<{
      roleId: string;
      isSystem: boolean;
      permissions: string[];
      maxDiscountBp: number;
      revision: number;
      auditLogId: string;
    }>(
      "upsertRole",
      {
        roleId: "cashier",
        name: "كاشير بخصم محدود",
        permissions: [
          PERMISSIONS.productsView,
          PERMISSIONS.inventoryView,
          PERMISSIONS.posSell,
          PERMISSIONS.posDiscount,
        ],
        maxDiscountBp: 500,
      },
      ownerToken
    );

    expect(res.status).toBe(200);
    expect(res.result!.roleId).toBe("cashier");
    expect(res.result!.isSystem).toBe(true);
    expect(res.result!.revision).toBe(2);
    expect(res.result!.maxDiscountBp).toBe(500);

    const db = getFirestore();
    const auditSnap = await db
      .doc(`companies/${companyId}/auditLogs/${res.result!.auditLogId}`)
      .get();
    expect(auditSnap.data()?.action).toBe("role.update");
    expect(auditSnap.data()?.before).toMatchObject({ name: "كاشير" });
    expect(auditSnap.data()?.after).toMatchObject({
      name: "كاشير بخصم محدود",
      maxDiscountBp: 500,
    });
  });

  it("keeps owner role permissions implicit and blocks privilege escalation by non-owners", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);

    // Owner rename keeps permissions=[] and maxDiscountBp=10000.
    const ownerRename = await callFunction<{
      permissions: string[];
      maxDiscountBp: number;
    }>(
      "upsertRole",
      {
        roleId: "owner",
        name: "صاحب الشركة",
        permissions: [PERMISSIONS.posSell],
        maxDiscountBp: 0,
      },
      ownerToken
    );
    expect(ownerRename.status).toBe(200);
    expect(ownerRename.result!.permissions).toEqual([]);
    expect(ownerRename.result!.maxDiscountBp).toBe(10000);

    // Assign delegatedAdminUid to customRoleId (has admin.roles + pos.*, NOT admin.settings).
    const assign = await callFunction(
      "upsertMember",
      {
        displayName: "مشرف بصلاحية أدوار",
        uid: delegatedAdminUid,
        roleId: customRoleId,
        pin: "3333",
      },
      ownerToken
    );
    expect(assign.status).toBe(200);

    const delegatedToken = await freshIdTokenForUid(delegatedAdminUid);

    // Non-owner cannot edit owner role.
    const touchOwner = await callFunction(
      "upsertRole",
      {
        roleId: "owner",
        name: "اختراق",
        permissions: [],
      },
      delegatedToken
    );
    expect(touchOwner.error?.status).toBe("PERMISSION_DENIED");

    // Non-owner cannot grant a permission they do not hold (`admin.settings`).
    const escalate = await callFunction(
      "upsertRole",
      {
        roleId: "cashier",
        name: "كاشير",
        permissions: [PERMISSIONS.posSell, PERMISSIONS.adminSettings],
      },
      delegatedToken
    );
    expect(escalate.error?.status).toBe("PERMISSION_DENIED");

    // Non-owner with 15% cap (1500 bp) cannot raise own role or cashier to 10000 bp.
    const escalateOwnCap = await callFunction(
      "upsertRole",
      {
        roleId: customRoleId,
        name: "مشرف وردية",
        maxDiscountBp: 10000,
      },
      delegatedToken
    );
    expect(escalateOwnCap.error?.status).toBe("PERMISSION_DENIED");

    const escalateOtherCap = await callFunction(
      "upsertRole",
      {
        roleId: "cashier",
        name: "كاشير",
        permissions: [PERMISSIONS.posSell, PERMISSIONS.posDiscount],
        maxDiscountBp: 2000,
      },
      delegatedToken
    );
    expect(escalateOtherCap.error?.status).toBe("PERMISSION_DENIED");
  });

  it("preserves existing permissions on rename-only update", async () => {
    const ownerToken = await freshIdTokenForUid(ownerUid);
    const renameRes = await callFunction<{
      roleId: string;
      name: string;
      permissions: string[];
      maxDiscountBp: number;
      revision: number;
    }>(
      "upsertRole",
      {
        roleId: "cashier",
        name: "كاشير مسائي",
      },
      ownerToken
    );
    expect(renameRes.status).toBe(200);
    expect(renameRes.result!.name).toBe("كاشير مسائي");
    expect(renameRes.result!.maxDiscountBp).toBe(500);
    expect(renameRes.result!.permissions).toEqual(
      [
        PERMISSIONS.inventoryView,
        PERMISSIONS.posDiscount,
        PERMISSIONS.posSell,
        PERMISSIONS.productsView,
      ].sort()
    );
  });
});
