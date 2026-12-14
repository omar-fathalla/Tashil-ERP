import type { Auth } from "firebase-admin/auth";
import type { Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { ModuleId } from "./modules";
import { hasPermission, Permission } from "./permissions";

/**
 * Custom Claims shapes locked in core-schema §2.7.
 * Firebase Auth enforces a strict 1000-byte JSON limit on custom claims.
 */
export const MAX_CUSTOM_CLAIMS_BYTES = 1000;
export const MAX_CLAIM_BRANCH_IDS = 20;

export interface MemberCustomClaims {
  cid: string;
  mid: string;
  role: string;
  bids?: string[];
  mods: ModuleId[];
  pv: number;
  sa?: true;
}

export interface DeviceCustomClaims {
  cid: string;
  role: "device";
  did: string;
  bid: string;
  mods: ModuleId[];
  pv: number;
}

export type TashilCustomClaims =
  | MemberCustomClaims
  | DeviceCustomClaims
  | { sa: true };

export function buildMemberClaims(options: {
  companyId: string;
  memberId: string;
  roleId: string;
  branchIds: readonly string[];
  enabledModules: readonly ModuleId[];
  permissionsVersion: number;
  isSuperAdmin?: boolean;
}): MemberCustomClaims {
  const mods = [...options.enabledModules].sort();
  const base: MemberCustomClaims = {
    cid: options.companyId,
    mid: options.memberId,
    role: options.roleId,
    mods,
    pv: options.permissionsVersion,
  };

  if (options.isSuperAdmin) {
    base.sa = true;
  }

  // Omit `bids` if >20 branches or if adding it exceeds Firebase's 1000-byte
  // claims limit; Security Rules fall back to `members/{mid}.branchIds`.
  if (options.branchIds.length <= MAX_CLAIM_BRANCH_IDS) {
    const withBids: MemberCustomClaims = {
      ...base,
      bids: [...options.branchIds],
    };
    if (claimsByteLength(withBids) <= MAX_CUSTOM_CLAIMS_BYTES) {
      return withBids;
    }
  }

  if (claimsByteLength(base) > MAX_CUSTOM_CLAIMS_BYTES) {
    throw new HttpsError(
      "internal",
      "Computed member custom claims exceed Firebase 1000-byte limit."
    );
  }
  return base;
}

export function buildDeviceClaims(options: {
  companyId: string;
  deviceId: string;
  branchId: string;
  enabledModules: readonly ModuleId[];
  permissionsVersion: number;
}): DeviceCustomClaims {
  const claims: DeviceCustomClaims = {
    cid: options.companyId,
    role: "device",
    did: options.deviceId,
    bid: options.branchId,
    mods: [...options.enabledModules].sort(),
    pv: options.permissionsVersion,
  };
  if (claimsByteLength(claims) > MAX_CUSTOM_CLAIMS_BYTES) {
    throw new HttpsError(
      "internal",
      "Computed device custom claims exceed Firebase 1000-byte limit."
    );
  }
  return claims;
}

export function claimsByteLength(claims: object): number {
  return Buffer.byteLength(JSON.stringify(claims), "utf8");
}

export async function applyCustomClaims(
  auth: Auth,
  uid: string,
  claims: TashilCustomClaims
): Promise<void> {
  if (claimsByteLength(claims) > MAX_CUSTOM_CLAIMS_BYTES) {
    throw new HttpsError(
      "internal",
      "Custom claims exceed Firebase 1000-byte limit."
    );
  }
  await auth.setCustomUserClaims(uid, claims);
}

export async function getEnabledCompanyModules(
  db: Firestore,
  companyId: string
): Promise<ModuleId[]> {
  const snap = await db
    .collection(`companies/${companyId}/modules`)
    .where("enabled", "==", true)
    .get();
  return snap.docs.map((doc) => doc.id as ModuleId).sort();
}

export interface VerifiedCallerContext {
  uid: string;
  companyId: string;
  memberId: string;
  roleId: string;
  rolePermissions: string[];
  branchIds: string[];
  enabledModules: ModuleId[];
  permissionsVersion: number;
  isSuperAdmin: boolean;
}

/**
 * Verifies authenticated caller claims, active company status, active member
 * doc, enabled module, and role permission (core-schema §1.8).
 */
export async function requireCallerPermission(options: {
  db: Firestore;
  authContext: { uid: string; token: Record<string, unknown> } | undefined;
  permission: Permission;
  targetCompanyId?: string;
}): Promise<VerifiedCallerContext> {
  const { db, authContext, permission, targetCompanyId } = options;
  if (!authContext) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const token = authContext.token;
  const isSuperAdmin = token.sa === true;
  const companyId =
    targetCompanyId ?? (typeof token.cid === "string" ? token.cid : "");
  if (!companyId) {
    throw new HttpsError(
      "permission-denied",
      "Caller has no active company claim."
    );
  }
  if (!isSuperAdmin && token.cid !== companyId) {
    throw new HttpsError(
      "permission-denied",
      "Cannot operate on a different company."
    );
  }

  const companySnap = await db.doc(`companies/${companyId}`).get();
  if (!companySnap.exists) {
    throw new HttpsError("not-found", "Company not found.");
  }
  const companyData = companySnap.data()!;
  if (companyData.status !== "active") {
    throw new HttpsError(
      "failed-precondition",
      `Company is ${String(companyData.status)}; writes are blocked.`
    );
  }

  const enabledModules = await getEnabledCompanyModules(db, companyId);
  const permissionsVersion =
    typeof companyData.permissionsVersion === "number"
      ? companyData.permissionsVersion
      : 1;

  if (isSuperAdmin && !token.mid) {
    return {
      uid: authContext.uid,
      companyId,
      memberId: `sa_${authContext.uid}`,
      roleId: "owner",
      rolePermissions: [],
      branchIds: [],
      enabledModules,
      permissionsVersion,
      isSuperAdmin: true,
    };
  }

  const memberId = typeof token.mid === "string" ? token.mid : "";
  if (!memberId) {
    throw new HttpsError(
      "permission-denied",
      "Caller has no member identity claim."
    );
  }

  const memberSnap = await db
    .doc(`companies/${companyId}/members/${memberId}`)
    .get();
  if (!memberSnap.exists) {
    throw new HttpsError("permission-denied", "Member record not found.");
  }
  const memberData = memberSnap.data()!;
  if (memberData.status !== "active" || memberData.deletedAt != null) {
    throw new HttpsError("permission-denied", "Member is not active.");
  }
  if (memberData.uid !== authContext.uid) {
    throw new HttpsError("permission-denied", "Member UID mismatch.");
  }

  const roleId = String(memberData.roleId ?? "");
  let rolePermissions: string[] = [];
  if (roleId !== "owner") {
    const roleSnap = await db
      .doc(`companies/${companyId}/roles/${roleId}`)
      .get();
    if (!roleSnap.exists || roleSnap.data()?.deletedAt != null) {
      throw new HttpsError("permission-denied", "Member role not found.");
    }
    const rawPerms = roleSnap.data()?.permissions;
    rolePermissions = Array.isArray(rawPerms)
      ? rawPerms.filter((p): p is string => typeof p === "string")
      : [];
  }

  const allowed = hasPermission({
    roleId,
    rolePermissions,
    enabledModules,
    permission,
  });
  if (!allowed) {
    throw new HttpsError(
      "permission-denied",
      `Missing permission '${permission}' or its module is disabled.`
    );
  }

  const rawBranches = memberData.branchIds;
  const branchIds = Array.isArray(rawBranches)
    ? rawBranches.filter((b): b is string => typeof b === "string")
    : [];

  return {
    uid: authContext.uid,
    companyId,
    memberId,
    roleId,
    rolePermissions,
    branchIds,
    enabledModules,
    permissionsVersion,
    isSuperAdmin,
  };
}
