import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import {
  ActivateDeviceSchema,
  hashActivationCode,
  mintActivationCode,
  validateActivationForConsume,
} from "../core/activationLogic";
import {
  applyCustomClaims,
  buildDeviceClaims,
  requireCallerPermission,
} from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { PERMISSIONS } from "../core/permissions";
import { nextUlid } from "../core/ulid";

export const activateDevice = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const parsed = ActivateDeviceSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid activateDevice payload.",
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
    if (
      caller.branchIds.length > 0 &&
      !caller.branchIds.includes(input.branchId)
    ) {
      throw new HttpsError(
        "permission-denied",
        "Caller cannot activate devices for this branch."
      );
    }

    const deviceId = nextUlid();
    const deviceUid = `device_${deviceId}`;
    const activationCode = input.activationCode ?? mintActivationCode();
    const activationDocId = hashActivationCode(activationCode);
    const activationRef = db.doc(
      `companies/${caller.companyId}/deviceActivations/${activationDocId}`
    );

    const { invoicePrefix } = await db.runTransaction(async (tx) => {
      const branchRef = db.doc(
        `companies/${caller.companyId}/branches/${input.branchId}`
      );
      const counterRef = db.doc(
        `companies/${caller.companyId}/counters/devicePrefix`
      );
      const [branchSnap, counterSnap, activationSnap] = await Promise.all([
        tx.get(branchRef),
        tx.get(counterRef),
        tx.get(activationRef),
      ]);

      if (!branchSnap.exists || branchSnap.data()?.deletedAt != null) {
        throw new HttpsError("not-found", "Branch not found.");
      }
      const branchData = branchSnap.data()!;
      if (branchData.isActive !== true) {
        throw new HttpsError("failed-precondition", "Branch is inactive.");
      }
      if (branchData.kind !== "store") {
        throw new HttpsError(
          "failed-precondition",
          "POS devices can only be activated on 'store' branches."
        );
      }

      const mode = validateActivationForConsume({
        existing: activationSnap.exists ? activationSnap.data() : undefined,
        branchId: input.branchId,
        nowMs: Date.now(),
      });

      const nextValue =
        counterSnap.exists && typeof counterSnap.data()?.nextValue === "number"
          ? (counterSnap.data()!.nextValue as number)
          : 1;
      const prefix = `D${nextValue}`;
      const now = FieldValue.serverTimestamp();

      if (mode === "consume_existing") {
        tx.update(activationRef, {
          status: "used",
          usedAt: now,
          deviceId,
          usedByMemberId: caller.memberId,
          updatedAt: now,
        });
      } else {
        tx.create(activationRef, {
          id: activationDocId,
          companyId: caller.companyId,
          branchId: input.branchId,
          deviceId,
          status: "used",
          usedAt: now,
          usedByMemberId: caller.memberId,
          createdAt: now,
          updatedAt: now,
        });
      }

      tx.set(
        counterRef,
        {
          nextValue: nextValue + 1,
          updatedAt: now,
        },
        { merge: true }
      );

      tx.create(db.doc(`companies/${caller.companyId}/devices/${deviceId}`), {
        id: deviceId,
        companyId: caller.companyId,
        branchId: input.branchId,
        label: input.label,
        serialNo: input.serialNo ?? null,
        invoicePrefix: prefix,
        activationDocId,
        status: "active",
        revokedAt: null,
        lastAckedSeq: 0,
        lastChainHash: "",
        clockOffsetMs: 0,
        syncCursors: {},
        revision: 1,
        createdAt: now,
        updatedAt: now,
        updatedBy: caller.memberId,
      });

      return { invoicePrefix: prefix };
    });

    const claims = buildDeviceClaims({
      companyId: caller.companyId,
      deviceId,
      branchId: input.branchId,
      enabledModules: caller.enabledModules,
      permissionsVersion: caller.permissionsVersion,
    });

    let authUserCreated = false;
    let customToken: string;
    try {
      await auth.createUser({
        uid: deviceUid,
        displayName: input.label,
      });
      authUserCreated = true;
      await applyCustomClaims(auth, deviceUid, claims);
      customToken = await auth.createCustomToken(deviceUid, claims);
    } catch (error) {
      // Compensate for partial failure so an orphan "active" device doc never
      // lingers without a working Auth user. The activation doc remains locked
      // (`status: "failed"`) so the same code can never be replayed.
      if (authUserCreated) {
        await auth.deleteUser(deviceUid).catch(() => undefined);
      }
      await db
        .doc(`companies/${caller.companyId}/devices/${deviceId}`)
        .update({
          status: "failed",
          failureReason:
            error instanceof Error ? error.message : "Auth provisioning failed",
          updatedAt: FieldValue.serverTimestamp(),
        })
        .catch(() => undefined);
      await activationRef
        .update({
          status: "failed",
          updatedAt: FieldValue.serverTimestamp(),
        })
        .catch(() => undefined);
      throw error;
    }

    return {
      deviceId,
      deviceUid,
      companyId: caller.companyId,
      branchId: input.branchId,
      invoicePrefix,
      activationCode,
      activationDocId,
      customToken,
      claims,
    };
  }
);
