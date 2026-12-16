import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import {
  applyCustomClaims,
  buildMemberClaims,
  MemberCustomClaims,
  requireCallerPermission,
} from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { PERMISSIONS } from "../core/permissions";
import { derivePinApprovalSecret, hashPin, PIN_REGEX } from "../core/pin";
import { isValidUlid, nextUlid } from "../core/ulid";

const UpsertMemberSchema = z.object({
  memberId: z
    .string()
    .refine(isValidUlid, "memberId must be a valid ULID.")
    .optional(),
  displayName: z.string().trim().min(1).max(120),
  phone: z.string().trim().max(32).nullable().optional(),
  uid: z.string().trim().min(1).nullable().optional(),
  roleId: z.string().trim().min(1).max(64),
  branchIds: z.array(z.string().refine(isValidUlid)).default([]),
  pin: z.string().regex(PIN_REGEX).optional(),
  status: z.enum(["invited", "active", "disabled"]).default("active"),
});

/**
 * Creates or updates a company member (PIN-only or Auth-linked).
 *
 * Security invariants:
 * - Rejects linking a `uid` already assigned to another active member in the
 *   same company.
 * - Never overwrites another company's active `cid` custom claim on `uid`
 *   (cross-tenant users switch explicitly via `refreshClaims({ companyId })`).
 * - Branch-scoped callers (`caller.branchIds.length > 0`) can only manage
 *   members within their own branches and cannot grant roles exceeding their
 *   own permissions.
 * - Refuses to silently restore a soft-deleted member (`deletedAt != null`).
 *
 * Note: updating a member currently bumps company-wide `permissionsVersion`
 * (`pv`) so claims stay coherent; at high scale this can be narrowed to per-user
 * invalidation.
 */
export const upsertMember = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const parsed = UpsertMemberSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid upsertMember payload.",
        parsed.error.flatten()
      );
    }

    const db = getFirestore();
    const auth = getAuth();
    const caller = await requireCallerPermission({
      db,
      authContext: request.auth
        ? {
            uid: request.auth.uid,
            token: request.auth.token as Record<string, unknown>,
          }
        : undefined,
      permission: PERMISSIONS.adminMembers,
    });

    const input = parsed.data;
    const isPrivilegedOwner = caller.roleId === "owner" || caller.isSuperAdmin;
    if (input.roleId === "owner" && !isPrivilegedOwner) {
      throw new HttpsError(
        "permission-denied",
        "Only an owner can assign the owner role."
      );
    }

    const memberId = input.memberId ?? nextUlid();
    const newPinHash = input.pin ? hashPin(input.pin) : undefined;
    const newApprovalSecret = input.pin
      ? derivePinApprovalSecret(input.pin)
      : undefined;
    const uniqueBranchIds = Array.from(new Set(input.branchIds));

    // Branch-scoped callers cannot assign all-branches (`[]`) or branches
    // outside their own allowed set.
    if (caller.branchIds.length > 0) {
      if (uniqueBranchIds.length === 0) {
        throw new HttpsError(
          "permission-denied",
          "Branch-scoped admins cannot grant all-branch access."
        );
      }
      const allowedSet = new Set(caller.branchIds);
      for (const bid of uniqueBranchIds) {
        if (!allowedSet.has(bid)) {
          throw new HttpsError(
            "permission-denied",
            `Caller cannot assign branch '${bid}'.`
          );
        }
      }
    }

    let linkedUserRecord;
    if (input.uid) {
      try {
        linkedUserRecord = await auth.getUser(input.uid);
      } catch {
        throw new HttpsError("not-found", "Linked Auth UID does not exist.");
      }
    }

    const txResult = await db.runTransaction(async (tx) => {
      const companyRef = db.doc(`companies/${caller.companyId}`);
      const roleRef = db.doc(
        `companies/${caller.companyId}/roles/${input.roleId}`
      );
      const memberRef = db.doc(
        `companies/${caller.companyId}/members/${memberId}`
      );
      const branchRefs = uniqueBranchIds.map((bid) =>
        db.doc(`companies/${caller.companyId}/branches/${bid}`)
      );

      const [companySnap, roleSnap, memberSnap, ...branchSnaps] =
        await Promise.all([
          tx.get(companyRef),
          tx.get(roleRef),
          tx.get(memberRef),
          ...branchRefs.map((ref) => tx.get(ref)),
        ]);

      if (!companySnap.exists) {
        throw new HttpsError("not-found", "Company not found.");
      }
      if (!roleSnap.exists || roleSnap.data()?.deletedAt != null) {
        throw new HttpsError(
          "invalid-argument",
          `Role '${input.roleId}' does not exist.`
        );
      }

      // Non-owner callers cannot assign a role whose permissions exceed their own.
      if (!isPrivilegedOwner) {
        const callerPermSet = new Set(caller.rolePermissions);
        const rawTargetPerms = roleSnap.data()?.permissions;
        const targetPerms = Array.isArray(rawTargetPerms)
          ? rawTargetPerms.filter((p): p is string => typeof p === "string")
          : [];
        for (const perm of targetPerms) {
          if (!callerPermSet.has(perm)) {
            throw new HttpsError(
              "permission-denied",
              `Cannot assign role '${input.roleId}': includes permission '${perm}' that caller lacks.`
            );
          }
        }
      }

      for (let i = 0; i < branchSnaps.length; i++) {
        const snap = branchSnaps[i]!;
        if (!snap.exists || snap.data()?.deletedAt != null) {
          throw new HttpsError(
            "invalid-argument",
            `Branch '${uniqueBranchIds[i]}' does not exist.`
          );
        }
      }

      const existing = memberSnap.exists ? memberSnap.data()! : null;
      if (existing && existing.deletedAt != null) {
        throw new HttpsError(
          "failed-precondition",
          "Cannot update a deleted member record."
        );
      }
      if (existing && existing.roleId === "owner" && !isPrivilegedOwner) {
        throw new HttpsError(
          "permission-denied",
          "Only an owner can modify another owner."
        );
      }
      // Branch-scoped callers cannot edit members who hold all-branch or
      // out-of-scope branch access.
      if (existing && caller.branchIds.length > 0) {
        const existingBranches = Array.isArray(existing.branchIds)
          ? existing.branchIds.filter((b): b is string => typeof b === "string")
          : [];
        const allowedSet = new Set(caller.branchIds);
        if (
          existingBranches.length === 0 ||
          existingBranches.some((b) => !allowedSet.has(b))
        ) {
          throw new HttpsError(
            "permission-denied",
            "Cannot modify a member outside caller's branch scope."
          );
        }
      }

      const resolvedUid =
        input.uid === undefined ? (existing?.uid ?? null) : input.uid;

      // Reject linking a UID already assigned to another non-deleted member in
      // this company.
      if (typeof resolvedUid === "string" && resolvedUid.length > 0) {
        const dupUidSnap = await tx.get(
          db
            .collection(`companies/${caller.companyId}/members`)
            .where("uid", "==", resolvedUid)
        );
        const conflict = dupUidSnap.docs.find(
          (d) => d.id !== memberId && d.data().deletedAt == null
        );
        if (conflict) {
          throw new HttpsError(
            "already-exists",
            `Auth UID is already linked to member '${conflict.id}' in this company.`
          );
        }
      }

      // Guard against removing or disabling the last active owner.
      const wasActiveOwner =
        existing?.roleId === "owner" && existing?.status === "active";
      const staysActiveOwner =
        input.roleId === "owner" && input.status === "active";
      if (wasActiveOwner && !staysActiveOwner) {
        const ownersSnap = await tx.get(
          db
            .collection(`companies/${caller.companyId}/members`)
            .where("roleId", "==", "owner")
            .where("status", "==", "active")
        );
        const otherActiveOwners = ownersSnap.docs.filter(
          (d) => d.id !== memberId
        );
        if (otherActiveOwners.length === 0) {
          throw new HttpsError(
            "failed-precondition",
            "Cannot demote or disable the last active owner."
          );
        }
      }

      const now = FieldValue.serverTimestamp();
      const prevRevision =
        typeof existing?.revision === "number" ? existing.revision : 0;
      const prevPv =
        typeof companySnap.data()?.permissionsVersion === "number"
          ? (companySnap.data()!.permissionsVersion as number)
          : 1;
      const nextPv = prevPv + 1;
      const resolvedPinHash = newPinHash ?? (existing?.pinHash ?? null);
      const resolvedPinApprovalParams =
        newApprovalSecret?.pinApprovalParams ??
        (existing?.pinApprovalParams ?? null);
      const companyName = String(companySnap.data()?.tradeName ?? "");

      tx.set(
        memberRef,
        {
          id: memberId,
          companyId: caller.companyId,
          uid: resolvedUid,
          displayName: input.displayName,
          phone: input.phone ?? existing?.phone ?? null,
          roleId: input.roleId,
          branchIds: uniqueBranchIds,
          pinHash: resolvedPinHash,
          pinApprovalParams: resolvedPinApprovalParams,
          status: input.status,
          revision: prevRevision + 1,
          updatedAt: now,
          updatedBy: caller.memberId,
          deletedAt: null,
          ...(existing ? {} : { createdAt: now }),
        },
        { merge: true }
      );

      if (newApprovalSecret) {
        tx.set(
          db.doc(
            `companies/${caller.companyId}/memberApprovalSecrets/${memberId}`
          ),
          {
            memberId,
            companyId: caller.companyId,
            approvalKeyB64: newApprovalSecret.approvalKeyB64,
            pinApprovalParams: newApprovalSecret.pinApprovalParams,
            updatedAt: now,
          }
        );
      }

      tx.update(companyRef, {
        permissionsVersion: nextPv,
        updatedAt: now,
      });

      const previousUid =
        typeof existing?.uid === "string" ? existing.uid : null;
      if (previousUid && previousUid !== resolvedUid) {
        tx.set(
          db.doc(`users/${previousUid}/companies/${caller.companyId}`),
          {
            status: "disabled",
            updatedAt: now,
          },
          { merge: true }
        );
      }

      if (typeof resolvedUid === "string" && resolvedUid.length > 0) {
        tx.set(
          db.doc(`users/${resolvedUid}/companies/${caller.companyId}`),
          {
            companyId: caller.companyId,
            memberId,
            companyName,
            roleId: input.roleId,
            status: input.status,
            updatedAt: now,
            ...(existing ? {} : { createdAt: now }),
          },
          { merge: true }
        );
      }

      return {
        resolvedUid: typeof resolvedUid === "string" ? resolvedUid : null,
        previousUid,
        nextPv,
      };
    });

    let updatedClaims: MemberCustomClaims | undefined;
    let claimsApplied = false;
    if (txResult.resolvedUid) {
      const targetUser =
        linkedUserRecord && linkedUserRecord.uid === txResult.resolvedUid
          ? linkedUserRecord
          : await auth.getUser(txResult.resolvedUid);
      const existingCid = targetUser.customClaims?.cid as string | undefined;

      // Tenant isolation: only write claims if the user has no active company
      // claim or already has this company active. Users active in another
      // company keep their existing claims and switch via refreshClaims.
      const canModifyClaims =
        !existingCid || existingCid === caller.companyId;

      if (canModifyClaims) {
        if (input.status === "active") {
          updatedClaims = buildMemberClaims({
            companyId: caller.companyId,
            memberId,
            roleId: input.roleId,
            branchIds: uniqueBranchIds,
            enabledModules: caller.enabledModules,
            permissionsVersion: txResult.nextPv,
            isSuperAdmin: targetUser.customClaims?.sa === true,
          });
          await applyCustomClaims(auth, txResult.resolvedUid, updatedClaims);
          claimsApplied = true;
        } else if (existingCid === caller.companyId) {
          await auth.setCustomUserClaims(
            txResult.resolvedUid,
            targetUser.customClaims?.sa === true ? { sa: true } : {}
          );
          claimsApplied = true;
        }
      }
    }

    if (txResult.previousUid && txResult.previousUid !== txResult.resolvedUid) {
      const prevUser = await auth.getUser(txResult.previousUid);
      if (prevUser.customClaims?.cid === caller.companyId) {
        await auth.setCustomUserClaims(
          txResult.previousUid,
          prevUser.customClaims?.sa === true ? { sa: true } : {}
        );
      }
    }

    return {
      memberId,
      companyId: caller.companyId,
      roleId: input.roleId,
      status: input.status,
      permissionsVersion: txResult.nextPv,
      claimsApplied,
      ...(updatedClaims ? { claims: updatedClaims } : {}),
    };
  }
);
