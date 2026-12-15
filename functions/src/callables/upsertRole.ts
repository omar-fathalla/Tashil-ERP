import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { requireCallerPermission } from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { PERMISSIONS } from "../core/permissions";
import { computeRoleMutation, UpsertRoleSchema } from "../core/roleLogic";
import { nextUlid } from "../core/ulid";

/**
 * Creates a custom role or updates permissions/display name/discount cap of an
 * existing role (`core-schema §2.4`, `TAS2-36`).
 */
export const upsertRole = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const parsed = UpsertRoleSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid upsertRole payload.",
        parsed.error.flatten()
      );
    }

    const db = getFirestore();
    const caller = await requireCallerPermission({
      db,
      authContext: request.auth
        ? {
            uid: request.auth.uid,
            token: request.auth.token as Record<string, unknown>,
          }
        : undefined,
      permission: PERMISSIONS.adminRoles,
    });

    const input = parsed.data;
    const roleId = input.roleId ?? nextUlid();
    const auditId = nextUlid();
    const isPrivilegedOwner = caller.roleId === "owner" || caller.isSuperAdmin;

    const txResult = await db.runTransaction(async (tx) => {
      const companyRef = db.doc(`companies/${caller.companyId}`);
      const roleRef = db.doc(`companies/${caller.companyId}/roles/${roleId}`);
      const auditRef = db.doc(
        `companies/${caller.companyId}/auditLogs/${auditId}`
      );
      const callerRoleRef = db.doc(
        `companies/${caller.companyId}/roles/${caller.roleId}`
      );

      const [companySnap, existingSnap, callerRoleSnap] = await Promise.all([
        tx.get(companyRef),
        tx.get(roleRef),
        isPrivilegedOwner
          ? Promise.resolve(null)
          : callerRoleRef.path === roleRef.path
            ? Promise.resolve(null)
            : tx.get(callerRoleRef),
      ]);

      const companyData = companySnap.data();
      if (!companySnap.exists || companyData?.status !== "active") {
        throw new HttpsError("failed-precondition", "Company is not active.");
      }

      const existing = existingSnap.exists ? existingSnap.data() : undefined;
      let callerMaxDiscountBp = 10000;
      let callerPermissions = caller.rolePermissions;
      if (!isPrivilegedOwner) {
        const effectiveCallerRoleData =
          callerRoleRef.path === roleRef.path
            ? existing
            : callerRoleSnap?.exists
              ? callerRoleSnap.data()
              : undefined;
        if (!effectiveCallerRoleData || effectiveCallerRoleData.deletedAt != null) {
          throw new HttpsError("permission-denied", "Caller role not found.");
        }
        callerMaxDiscountBp =
          typeof effectiveCallerRoleData.maxDiscountBp === "number"
            ? effectiveCallerRoleData.maxDiscountBp
            : 0;
        const rawPerms = effectiveCallerRoleData.permissions;
        callerPermissions = Array.isArray(rawPerms)
          ? rawPerms.filter((p): p is string => typeof p === "string")
          : [];
      }

      const mutation = computeRoleMutation({
        roleId,
        input,
        existing,
        callerRoleId: caller.roleId,
        callerPermissions,
        callerMaxDiscountBp,
        callerIsSuperAdmin: caller.isSuperAdmin,
      });

      const now = FieldValue.serverTimestamp();
      const roleDoc: Record<string, unknown> = {
        id: roleId,
        companyId: caller.companyId,
        name: input.name,
        nameEn: mutation.nameEn,
        isSystem: mutation.isSystem,
        permissions: mutation.permissions,
        maxDiscountBp: mutation.maxDiscountBp,
        revision: mutation.revision,
        updatedAt: now,
        updatedBy: caller.memberId,
        deletedAt: null,
      };
      if (mutation.isCreate) {
        roleDoc.createdAt = now;
        tx.create(roleRef, roleDoc);
      } else {
        tx.set(roleRef, roleDoc, { merge: true });
      }

      const currentPv =
        typeof companyData.permissionsVersion === "number"
          ? companyData.permissionsVersion
          : 1;
      const nextPv = currentPv + 1;
      tx.update(companyRef, {
        permissionsVersion: nextPv,
        updatedAt: now,
      });

      tx.create(auditRef, {
        id: auditId,
        companyId: caller.companyId,
        actorUid: caller.uid,
        actorMemberId: caller.memberId,
        deviceId: null,
        action: mutation.action,
        entityType: "role",
        entityId: roleId,
        before: mutation.beforeSnapshot,
        after: mutation.afterSnapshot,
        at: now,
      });

      return { ...mutation, permissionsVersion: nextPv };
    });

    return {
      roleId,
      name: input.name,
      isSystem: txResult.isSystem,
      permissions: txResult.permissions,
      maxDiscountBp: txResult.maxDiscountBp,
      revision: txResult.revision,
      permissionsVersion: txResult.permissionsVersion,
      auditLogId: auditId,
    };
  }
);
