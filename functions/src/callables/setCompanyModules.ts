import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import {
  applyCustomClaims,
  buildDeviceClaims,
  buildMemberClaims,
} from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { ALL_MODULE_IDS, validateModules } from "../core/modules";
import { isValidUlid } from "../core/ulid";

const SetCompanyModulesSchema = z.object({
  companyId: z.string().refine(isValidUlid, "companyId must be a valid ULID."),
  modules: z.array(z.string()).min(1),
});

export const setCompanyModules = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }
    if (request.auth.token.sa !== true) {
      throw new HttpsError(
        "permission-denied",
        "Only super admins can modify company modules."
      );
    }

    const parsed = SetCompanyModulesSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid setCompanyModules payload.",
        parsed.error.flatten()
      );
    }

    const { companyId, modules } = parsed.data;
    const validation = validateModules(modules);
    if (!validation.valid) {
      throw new HttpsError(
        "failed-precondition",
        "Module dependency validation failed.",
        {
          unknownModules: validation.unknownModules,
          missingDependencies: validation.missingDependencies,
        }
      );
    }

    const db = getFirestore();
    const auth = getAuth();
    const enabledSet = new Set<string>(validation.modules);

    const nextPv = await db.runTransaction(async (tx) => {
      const companyRef = db.doc(`companies/${companyId}`);
      const companySnap = await tx.get(companyRef);
      if (!companySnap.exists) {
        throw new HttpsError("not-found", "Company not found.");
      }

      const prevPv =
        typeof companySnap.data()?.permissionsVersion === "number"
          ? (companySnap.data()!.permissionsVersion as number)
          : 1;
      const pv = prevPv + 1;
      const now = FieldValue.serverTimestamp();

      for (const modId of ALL_MODULE_IDS) {
        tx.set(
          db.doc(`companies/${companyId}/modules/${modId}`),
          {
            id: modId,
            companyId,
            enabled: enabledSet.has(modId),
            revision: FieldValue.increment(1),
            updatedAt: now,
            updatedBy: `sa_${request.auth!.uid}`,
          },
          { merge: true }
        );
      }

      tx.update(companyRef, {
        permissionsVersion: pv,
        updatedAt: now,
      });

      return pv;
    });

    // Refresh claims for all active members with Auth UIDs and active devices.
    let refreshedUsers = 0;
    const [membersSnap, devicesSnap] = await Promise.all([
      db
        .collection(`companies/${companyId}/members`)
        .where("status", "==", "active")
        .get(),
      db
        .collection(`companies/${companyId}/devices`)
        .where("status", "==", "active")
        .get(),
    ]);

    for (const memberDoc of membersSnap.docs) {
      const data = memberDoc.data();
      if (typeof data.uid !== "string" || data.uid.length === 0) continue;
      let userRecord;
      try {
        userRecord = await auth.getUser(data.uid);
      } catch {
        continue;
      }
      // Only overwrite claims if this user's active company is this company.
      if (userRecord.customClaims?.cid && userRecord.customClaims.cid !== companyId) {
        continue;
      }
      const branchIds = Array.isArray(data.branchIds)
        ? data.branchIds.filter((b): b is string => typeof b === "string")
        : [];
      const claims = buildMemberClaims({
        companyId,
        memberId: memberDoc.id,
        roleId: String(data.roleId ?? "cashier"),
        branchIds,
        enabledModules: validation.modules,
        permissionsVersion: nextPv,
        isSuperAdmin: userRecord.customClaims?.sa === true,
      });
      await applyCustomClaims(auth, data.uid, claims);
      refreshedUsers++;
    }

    for (const deviceDoc of devicesSnap.docs) {
      const data = deviceDoc.data();
      const deviceUid = `device_${deviceDoc.id}`;
      try {
        await auth.getUser(deviceUid);
      } catch {
        continue;
      }
      const claims = buildDeviceClaims({
        companyId,
        deviceId: deviceDoc.id,
        branchId: String(data.branchId ?? ""),
        enabledModules: validation.modules,
        permissionsVersion: nextPv,
      });
      await applyCustomClaims(auth, deviceUid, claims);
      refreshedUsers++;
    }

    return {
      companyId,
      modules: validation.modules,
      permissionsVersion: nextPv,
      refreshedUsers,
    };
  }
);
