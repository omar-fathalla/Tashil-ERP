import type { Auth } from "firebase-admin/auth";
import {
  FieldValue,
  Timestamp,
  type Firestore,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { nextUlid } from "../core/ulid";

/**
 * Grace window (`72 hours`, `sync-strategy §3.2`, `TAS2-82`) during which a
 * soft-revoked POS device keeps its Firebase Auth account enabled so offline
 * pre-revocation receipts can finish uploading before Auth lockout.
 */
export const REVOKED_DEVICE_AUTH_GRACE_MS = 72 * 60 * 60 * 1000;

export type RevokedAuthDisableReason =
  | "outbox_drained"
  | "grace_period_expired";

export type RevokedAuthSkipReason =
  | "not_revoked"
  | "immediate_lockout"
  | "already_disabled"
  | "within_grace_window";

export interface RevokedDeviceAuthEvalInput {
  readonly status: string;
  readonly immediateLockout: boolean;
  readonly revokedAtMs: number | null;
  readonly authDisabledAtMs: number | null;
  readonly outboxDrainedAtMs: number | null;
  readonly nowMs: number;
  readonly gracePeriodMs?: number;
}

export type RevokedDeviceAuthDecision =
  | { readonly shouldDisable: true; readonly reason: RevokedAuthDisableReason }
  | { readonly shouldDisable: false; readonly skipReason: RevokedAuthSkipReason };

export interface RevokedDeviceAuthSweepOptions {
  /** Restrict sweeping to a single company (useful in emulator tests). */
  readonly companyId?: string;
  readonly nowMs?: number;
  readonly gracePeriodMs?: number;
}

export interface RevokedDeviceAuthSweepSummary {
  readonly companiesScanned: number;
  readonly devicesInspected: number;
  readonly disabledOutboxDrained: number;
  readonly disabledGraceExpired: number;
  readonly skippedWithinGrace: number;
  readonly skippedAlreadyDisabled: number;
  readonly skippedImmediateLockout: number;
  readonly errors: number;
}

/**
 * Pure eligibility rule for disabling a soft-revoked device's Firebase Auth
 * account (`sync-strategy §3.2`, `TAS2-82`).
 */
export function evaluateRevokedDeviceAuthDisable(
  input: RevokedDeviceAuthEvalInput
): RevokedDeviceAuthDecision {
  if (input.status !== "revoked") {
    return { shouldDisable: false, skipReason: "not_revoked" };
  }
  if (input.immediateLockout) {
    return { shouldDisable: false, skipReason: "immediate_lockout" };
  }
  if (input.authDisabledAtMs !== null) {
    return { shouldDisable: false, skipReason: "already_disabled" };
  }

  // Only count an outbox drain recorded at or after revocation so a stale
  // pre-revocation timestamp never cuts short the offline flush window.
  if (
    input.outboxDrainedAtMs !== null &&
    (input.revokedAtMs === null || input.outboxDrainedAtMs >= input.revokedAtMs)
  ) {
    return { shouldDisable: true, reason: "outbox_drained" };
  }

  const graceMs = input.gracePeriodMs ?? REVOKED_DEVICE_AUTH_GRACE_MS;
  if (input.revokedAtMs !== null && input.nowMs - input.revokedAtMs >= graceMs) {
    return { shouldDisable: true, reason: "grace_period_expired" };
  }

  return { shouldDisable: false, skipReason: "within_grace_window" };
}

function readTimestampMs(value: unknown): number | null {
  if (value instanceof Timestamp) {
    return value.toMillis();
  }
  if (typeof value === "number" && Number.isSafeInteger(value) && value > 0) {
    return value;
  }
  return null;
}

function isUserNotFoundError(err: unknown): boolean {
  if (typeof err !== "object" || err === null || !("code" in err)) {
    return false;
  }
  return (err as { code?: unknown }).code === "auth/user-not-found";
}

/**
 * Sweeps soft-revoked devices (`status == "revoked"`, `immediateLockout != true`)
 * across active companies (or [options.companyId]) and disables their Firebase
 * Auth account (`device_<did>`) + revokes refresh tokens once either:
 * 1. The device's outbox queue has drained (`outboxDrainedAt >= revokedAt`), or
 * 2. 72 hours have elapsed since `revokedAt`.
 *
 * Writes an `auditLogs` entry (`action: "device.auth_disabled"`) atomically
 * with `devices/{did}.authDisabledAt`, isolated per device so a single failure
 * never blocks remaining devices or companies.
 */
export async function sweepRevokedDeviceAuth(
  db: Firestore,
  auth: Auth,
  options?: RevokedDeviceAuthSweepOptions
): Promise<RevokedDeviceAuthSweepSummary> {
  const nowMs = options?.nowMs ?? Date.now();
  const gracePeriodMs = options?.gracePeriodMs ?? REVOKED_DEVICE_AUTH_GRACE_MS;

  let companyIds: string[];
  if (options?.companyId) {
    companyIds = [options.companyId];
  } else {
    // Sweep every company (including suspended/inactive ones) so soft-revoked
    // devices always reach Auth lockout (`TAS2-82`).
    const companiesSnap = await db.collection("companies").get();
    companyIds = companiesSnap.docs.map((d) => d.id);
  }

  let devicesInspected = 0;
  let disabledOutboxDrained = 0;
  let disabledGraceExpired = 0;
  let skippedWithinGrace = 0;
  let skippedAlreadyDisabled = 0;
  let skippedImmediateLockout = 0;
  let errors = 0;

  for (const companyId of companyIds) {
    // Filter out already-disabled devices at the query level (`authDisabledAt == null`)
    // so historical revoked devices are not re-read every 15 minutes forever.
    const revokedSnap = await db
      .collection(`companies/${companyId}/devices`)
      .where("status", "==", "revoked")
      .where("authDisabledAt", "==", null)
      .get();

    for (const devDoc of revokedSnap.docs) {
      devicesInspected++;
      const deviceId = devDoc.id;
      const data = devDoc.data() as Record<string, unknown>;

      const revokedAtMs = readTimestampMs(data.revokedAt);
      const authDisabledAtMs = readTimestampMs(data.authDisabledAt);
      const outboxDrainedAtMs = readTimestampMs(data.outboxDrainedAt);

      const decision = evaluateRevokedDeviceAuthDisable({
        status: typeof data.status === "string" ? data.status : "",
        immediateLockout: data.immediateLockout === true,
        revokedAtMs,
        authDisabledAtMs,
        outboxDrainedAtMs,
        nowMs,
        gracePeriodMs,
      });

      if (!decision.shouldDisable) {
        if (decision.skipReason === "within_grace_window") {
          skippedWithinGrace++;
        } else if (decision.skipReason === "already_disabled") {
          skippedAlreadyDisabled++;
        } else if (decision.skipReason === "immediate_lockout") {
          skippedImmediateLockout++;
        }
        continue;
      }

      const deviceUid = `device_${deviceId}`;
      try {
        let authUserExisted = true;
        try {
          const userRecord = await auth.getUser(deviceUid);
          if (!userRecord.disabled) {
            await auth.updateUser(deviceUid, { disabled: true });
          }
          await auth.revokeRefreshTokens(deviceUid);
        } catch (authErr) {
          if (isUserNotFoundError(authErr)) {
            authUserExisted = false;
          } else {
            throw authErr;
          }
        }

        const recorded = await db.runTransaction<boolean>(async (tx) => {
          const freshSnap = await tx.get(devDoc.ref);
          if (!freshSnap.exists) return false;
          const freshData = freshSnap.data() as Record<string, unknown>;
          if (readTimestampMs(freshData.authDisabledAt) !== null) {
            return false;
          }

          const nowTs = FieldValue.serverTimestamp();
          const prevRevision =
            typeof freshData.revision === "number" &&
            Number.isSafeInteger(freshData.revision)
              ? freshData.revision
              : 1;
          const branchId =
            typeof freshData.branchId === "string" ? freshData.branchId : null;

          tx.update(devDoc.ref, {
            authDisabledAt: nowTs,
            authDisabledReason: decision.reason,
            revision: prevRevision + 1,
            updatedAt: nowTs,
          });

          const auditId = nextUlid();
          tx.create(
            db.doc(`companies/${companyId}/auditLogs/${auditId}`),
            {
              id: auditId,
              companyId,
              branchId,
              action: "device.auth_disabled",
              targetType: "device",
              targetId: deviceId,
              actorMemberId: "system",
              reason: decision.reason,
              details: {
                deviceUid,
                revokedAtMs,
                outboxDrainedAtMs,
                gracePeriodHours: Math.round(gracePeriodMs / (60 * 60 * 1000)),
                authUserExisted,
              },
              createdAt: nowTs,
            }
          );

          return true;
        });

        if (recorded) {
          if (decision.reason === "outbox_drained") {
            disabledOutboxDrained++;
          } else {
            disabledGraceExpired++;
          }
        } else {
          skippedAlreadyDisabled++;
        }
      } catch (err) {
        errors++;
        const code =
          typeof err === "object" && err !== null && "code" in err
            ? String((err as { code?: unknown }).code)
            : "unknown";
        logger.error("Failed to disable Auth for soft-revoked device", {
          companyId,
          deviceId,
          deviceUid,
          errorCode: code,
          errorMessage: err instanceof Error ? err.message : String(err),
        });
      }
    }
  }

  return {
    companiesScanned: companyIds.length,
    devicesInspected,
    disabledOutboxDrained,
    disabledGraceExpired,
    skippedWithinGrace,
    skippedAlreadyDisabled,
    skippedImmediateLockout,
    errors,
  };
}
