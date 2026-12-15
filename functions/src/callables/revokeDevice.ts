import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { requireCallerPermission } from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { PERMISSIONS } from "../core/permissions";
import { isValidUlid, nextUlid } from "../core/ulid";

const RevokeDeviceSchema = z.object({
  deviceId: z.string().refine(isValidUlid, "deviceId must be a valid ULID."),
  reason: z.string().trim().min(1).max(200),
  /**
   * Per sync-strategy §3.2:
   * - `false` (default): sets `revokedAt` so queued pre-revocation sales can
   *   still flush without being trapped on the device.
   * - `true` (stolen device): immediately disables the Auth account and revokes
   *   refresh tokens, recording the decision in `auditLogs`.
   */
  immediateLockout: z.boolean().default(false),
});

export const revokeDevice = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const parsed = RevokeDeviceSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid revokeDevice payload.",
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
      permission: PERMISSIONS.adminDevices,
    });

    const input = parsed.data;
    const auditId = nextUlid();

    await db.runTransaction(async (tx) => {
      const deviceRef = db.doc(
        `companies/${caller.companyId}/devices/${input.deviceId}`
      );
      const deviceSnap = await tx.get(deviceRef);
      if (!deviceSnap.exists) {
        throw new HttpsError("not-found", "Device not found.");
      }

      const data = deviceSnap.data()!;
      const branchId = String(data.branchId ?? "");
      if (caller.branchIds.length > 0 && !caller.branchIds.includes(branchId)) {
        throw new HttpsError(
          "permission-denied",
          "Caller cannot revoke devices in another branch."
        );
      }

      const now = FieldValue.serverTimestamp();
      const prevRevision =
        typeof data.revision === "number" ? data.revision : 1;

      tx.update(deviceRef, {
        status: "revoked",
        revokedAt: data.revokedAt ?? now,
        revokeReason: input.reason,
        immediateLockout: input.immediateLockout,
        authDisabledAt: input.immediateLockout
          ? now
          : (data.authDisabledAt ?? null),
        ...(input.immediateLockout
          ? { authDisabledReason: "immediate_lockout" }
          : {}),
        revision: prevRevision + 1,
        updatedAt: now,
        updatedBy: caller.memberId,
      });

      tx.create(db.doc(`companies/${caller.companyId}/auditLogs/${auditId}`), {
        id: auditId,
        companyId: caller.companyId,
        action: input.immediateLockout
          ? "device.revoke_immediate"
          : "device.revoke",
        targetType: "device",
        targetId: input.deviceId,
        actorMemberId: caller.memberId,
        reason: input.reason,
        createdAt: now,
      });
    });

    if (input.immediateLockout) {
      const deviceUid = `device_${input.deviceId}`;
      try {
        await auth.updateUser(deviceUid, { disabled: true });
        await auth.revokeRefreshTokens(deviceUid);
      } catch {
        // Device Auth record may already be deleted; Firestore revocation stands.
      }
    }

    return {
      deviceId: input.deviceId,
      status: "revoked" as const,
      immediateLockout: input.immediateLockout,
      auditLogId: auditId,
    };
  }
);
