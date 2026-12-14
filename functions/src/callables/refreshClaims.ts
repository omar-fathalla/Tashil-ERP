import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import {
  applyCustomClaims,
  buildDeviceClaims,
  buildMemberClaims,
  getEnabledCompanyModules,
} from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { isValidUlid } from "../core/ulid";

const RefreshClaimsSchema = z
  .object({
    companyId: z
      .string()
      .refine(isValidUlid, "companyId must be a valid ULID.")
      .optional(),
  })
  .optional();

/**
 * Recomputes caller Custom Claims from Firestore.
 *
 * Also serves as the idempotent recovery path if `createCompany` commits in
 * Firestore but a transient Auth error prevents setting initial owner claims.
 *
 * Security checks:
 * - Company must be `status === "active"`.
 * - Revoked devices (`status !== "active"` or `revokedAt != null`) are rejected
 *   with `permission-denied` (per sync-strategy §3.2 they rely on their existing
 *   session to flush pre-revocation sales and never mint fresh claims).
 */
export const refreshClaims = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }

    const rawData =
      request.data === null ||
      request.data === undefined ||
      (typeof request.data === "object" &&
        Object.keys(request.data as Record<string, unknown>).length === 0)
        ? undefined
        : request.data;

    const parsed = RefreshClaimsSchema.safeParse(rawData);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid refreshClaims payload.",
        parsed.error.flatten()
      );
    }

    const db = getFirestore();
    const auth = getAuth();
    const uid = request.auth.uid;
    const token = request.auth.token;
    const isSuperAdmin = token.sa === true;

    // Device self-refresh
    if (token.role === "device") {
      const companyId = typeof token.cid === "string" ? token.cid : "";
      const deviceId = typeof token.did === "string" ? token.did : "";
      if (!companyId || !deviceId) {
        throw new HttpsError("permission-denied", "Invalid device claims.");
      }

      const [companySnap, deviceSnap] = await Promise.all([
        db.doc(`companies/${companyId}`).get(),
        db.doc(`companies/${companyId}/devices/${deviceId}`).get(),
      ]);
      if (!companySnap.exists || !deviceSnap.exists) {
        throw new HttpsError("not-found", "Company or device not found.");
      }
      if (companySnap.data()?.status !== "active") {
        throw new HttpsError(
          "permission-denied",
          "Company is not active."
        );
      }
      const deviceData = deviceSnap.data()!;
      if (
        deviceData.status !== "active" ||
        deviceData.revokedAt != null ||
        deviceData.immediateLockout === true
      ) {
        throw new HttpsError(
          "permission-denied",
          "Revoked or inactive devices cannot refresh claims."
        );
      }

      const enabledModules = await getEnabledCompanyModules(db, companyId);
      const pv =
        typeof companySnap.data()?.permissionsVersion === "number"
          ? (companySnap.data()!.permissionsVersion as number)
          : 1;

      const claims = buildDeviceClaims({
        companyId,
        deviceId,
        branchId: String(deviceData.branchId ?? ""),
        enabledModules,
        permissionsVersion: pv,
      });
      await applyCustomClaims(auth, uid, claims);
      return { claims };
    }

    // Staff member self-refresh (or switching active company / post-create recovery)
    const targetCompanyId =
      parsed.data?.companyId ??
      (typeof token.cid === "string" ? token.cid : undefined);

    if (!targetCompanyId) {
      throw new HttpsError(
        "failed-precondition",
        "No companyId specified and no active company claim found."
      );
    }

    const [companySnap, membershipMirrorSnap] = await Promise.all([
      db.doc(`companies/${targetCompanyId}`).get(),
      db.doc(`users/${uid}/companies/${targetCompanyId}`).get(),
    ]);

    if (!companySnap.exists) {
      throw new HttpsError("not-found", "Company not found.");
    }
    if (companySnap.data()?.status !== "active") {
      throw new HttpsError(
        "permission-denied",
        "Company is not active."
      );
    }
    if (!membershipMirrorSnap.exists) {
      throw new HttpsError(
        "permission-denied",
        "User does not belong to this company."
      );
    }

    const memberId = String(membershipMirrorSnap.data()?.memberId ?? "");
    const memberSnap = await db
      .doc(`companies/${targetCompanyId}/members/${memberId}`)
      .get();

    if (
      !memberSnap.exists ||
      memberSnap.data()?.uid !== uid ||
      memberSnap.data()?.status !== "active" ||
      memberSnap.data()?.deletedAt != null
    ) {
      throw new HttpsError("permission-denied", "Membership is not active.");
    }

    const enabledModules = await getEnabledCompanyModules(db, targetCompanyId);
    const pv =
      typeof companySnap.data()?.permissionsVersion === "number"
        ? (companySnap.data()!.permissionsVersion as number)
        : 1;
    const rawBranches = memberSnap.data()?.branchIds;
    const branchIds = Array.isArray(rawBranches)
      ? rawBranches.filter((b): b is string => typeof b === "string")
      : [];

    const claims = buildMemberClaims({
      companyId: targetCompanyId,
      memberId,
      roleId: String(memberSnap.data()!.roleId ?? "cashier"),
      branchIds,
      enabledModules,
      permissionsVersion: pv,
      isSuperAdmin,
    });
    await applyCustomClaims(auth, uid, claims);
    return { claims };
  }
);
