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
import { hashPin, PIN_REGEX } from "../core/pin";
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
    if (input.roleId === "owner" && caller.roleId !== "owner" && !caller.isSuperAdmin) {
      throw new HttpsError(
        "permission-denied",
        "Only an owner can assign the owner role."
      );
    }

    const memberId = input.memberId ?? nextUlid();
    const newPinHash = input.pin ? hashPin(input.pin) : undefined;
    const uniqueBranchIds = Array.from(new Set(input.branchIds));

    let linkedUserIsSuperAdmin = false;
    if (input.uid) {
      try {
        const userRecord = await auth.getUser(input.uid);
        linkedUserIsSuperAdmin = userRecord.customClaims?.sa === true;
      } catch {
        throw new HttpsError("not-found", "Linked Auth UID does not exist.");
      }
    }

    const txResult = await db.runTransaction(async (tx) => {
      const companyRef = db.doc(`companies/${caller.companyId}`);
      const roleRef = db.doc(`companies/${caller.companyId}/roles/${input.roleId}`);
      const memberRef = db.doc(`companies/${caller.companyId}/members/${memberId}`);
      const branchRefs = uniqueBranchIds.map((bid) =>
        db.doc(`companies/${caller.companyId}/branches/${bid}`)
      );

      const [companySnap, roleSnap, memberSnap, ...branchSnaps] = await Promise.all([
        tx.get(companyRef),
        tx.get(roleRef),
        tx.get(memberRef),
        ...branchRefs.map((ref) => tx.get(ref)),
      ]);

      if (!companySnap.exists) {
        throw new HttpsError("not-found", "Company not found.");
      }
      if (!roleSnap.exists || roleSnap.data()?.deletedAt != null) {
        throw new HttpsError("invalid-argument", `Role '${input.roleId}' does not exist.`);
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
      if (existing && existing.roleId === "owner" && caller.roleId !== "owner" && !caller.isSuperAdmin) {
        throw new HttpsError(
          "permission-denied",
          "Only an owner can modify another owner."
        );
      }

      // Guard against removing or disabling the last active owner.
      const wasActiveOwner = existing?.roleId === "owner" && existing?.status === "active";
      const staysActiveOwner = input.roleId === "owner" && input.status === "active";
      if (wasActiveOwner && !staysActiveOwner) {
        const ownersSnap = await tx.get(
          db
            .collection(`companies/${caller.companyId}/members`)
            .where("roleId", "==", "owner")
            .where("status", "==", "active")
        );
        const otherActiveOwners = ownersSnap.docs.filter((d) => d.id !== memberId);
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
      const resolvedUid = input.uid === undefined ? (existing?.uid ?? null) : input.uid;
      const resolvedPinHash = newPinHash ?? (existing?.pinHash ?? null);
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
          status: input.status,
          revision: prevRevision + 1,
          updatedAt: now,
          updatedBy: caller.memberId,
          deletedAt: null,
          ...(existing ? {} : { createdAt: now }),
        },
        { merge: true }
      );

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
    if (txResult.resolvedUid) {
      if (input.status === "active") {
        updatedClaims = buildMemberClaims({
          companyId: caller.companyId,
          memberId,
          roleId: input.roleId,
          branchIds: uniqueBranchIds,
          enabledModules: caller.enabledModules,
          permissionsVersion: txResult.nextPv,
          isSuperAdmin: linkedUserIsSuperAdmin,
        });
        await applyCustomClaims(auth, txResult.resolvedUid, updatedClaims);
      } else {
        const userRecord = await auth.getUser(txResult.resolvedUid);
        if (userRecord.customClaims?.cid === caller.companyId) {
          await auth.setCustomUserClaims(
            txResult.resolvedUid,
            userRecord.customClaims?.sa === true ? { sa: true } : {}
          );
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
      ...(updatedClaims ? { claims: updatedClaims } : {}),
    };
  }
);
