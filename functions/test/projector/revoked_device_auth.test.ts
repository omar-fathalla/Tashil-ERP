import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { parseSyncPushBatch } from "../../src/core/syncPushLogic";
import { UlidFactory } from "../../src/core/ulid";
import {
  disableRevokedDevicesAuth,
  evaluateRevokedDeviceAuthDisable,
  REVOKED_DEVICE_AUTH_GRACE_MS,
  sweepRevokedDeviceAuth,
} from "../../src/projector";
import {
  callFunction,
  freshIdTokenForUid,
  PROJECT_ID,
  signInWithCustomToken,
} from "../helpers/callable_client";

interface ScheduleEndpointMeta {
  region?: string[];
  scheduleTrigger?: {
    schedule?: string;
  };
}

describe("Revoked device Auth disablement — pure eligibility & syncPush batch parsing (TAS2-82)", () => {
  const t0 = Date.UTC(2026, 11, 15, 10, 0, 0);

  it("evaluates soft-revoked eligibility across pre-72h, post-72h, outbox-drained, immediateLockout, and already-disabled states", () => {
    // Active device -> skip
    expect(
      evaluateRevokedDeviceAuthDisable({
        status: "active",
        immediateLockout: false,
        revokedAtMs: null,
        authDisabledAtMs: null,
        outboxDrainedAtMs: null,
        nowMs: t0,
      })
    ).toEqual({ shouldDisable: false, skipReason: "not_revoked" });

    // immediateLockout -> skip (already handled by revokeDevice)
    expect(
      evaluateRevokedDeviceAuthDisable({
        status: "revoked",
        immediateLockout: true,
        revokedAtMs: t0 - REVOKED_DEVICE_AUTH_GRACE_MS - 1000,
        authDisabledAtMs: null,
        outboxDrainedAtMs: null,
        nowMs: t0,
      })
    ).toEqual({ shouldDisable: false, skipReason: "immediate_lockout" });

    // Already disabled -> skip
    expect(
      evaluateRevokedDeviceAuthDisable({
        status: "revoked",
        immediateLockout: false,
        revokedAtMs: t0 - REVOKED_DEVICE_AUTH_GRACE_MS,
        authDisabledAtMs: t0 - 1000,
        outboxDrainedAtMs: null,
        nowMs: t0,
      })
    ).toEqual({ shouldDisable: false, skipReason: "already_disabled" });

    // Soft-revoked within 72h grace window (71h59m59s) and outbox not drained -> skip
    expect(
      evaluateRevokedDeviceAuthDisable({
        status: "revoked",
        immediateLockout: false,
        revokedAtMs: t0 - REVOKED_DEVICE_AUTH_GRACE_MS + 1000,
        authDisabledAtMs: null,
        outboxDrainedAtMs: null,
        nowMs: t0,
      })
    ).toEqual({ shouldDisable: false, skipReason: "within_grace_window" });

    // Stale outboxDrainedAt BEFORE revokedAt does NOT cut short the 72h window
    expect(
      evaluateRevokedDeviceAuthDisable({
        status: "revoked",
        immediateLockout: false,
        revokedAtMs: t0 - 60_000,
        authDisabledAtMs: null,
        outboxDrainedAtMs: t0 - 120_000,
        nowMs: t0,
      })
    ).toEqual({ shouldDisable: false, skipReason: "within_grace_window" });

    // Outbox drained at or after revocation -> disable immediately
    expect(
      evaluateRevokedDeviceAuthDisable({
        status: "revoked",
        immediateLockout: false,
        revokedAtMs: t0 - 60_000,
        authDisabledAtMs: null,
        outboxDrainedAtMs: t0 - 30_000,
        nowMs: t0,
      })
    ).toEqual({ shouldDisable: true, reason: "outbox_drained" });

    // Exactly 72 hours elapsed -> disable with grace_period_expired
    expect(
      evaluateRevokedDeviceAuthDisable({
        status: "revoked",
        immediateLockout: false,
        revokedAtMs: t0 - REVOKED_DEVICE_AUTH_GRACE_MS,
        authDisabledAtMs: null,
        outboxDrainedAtMs: null,
        nowMs: t0,
      })
    ).toEqual({ shouldDisable: true, reason: "grace_period_expired" });
  });

  it("validates optional remainingPendingCount on parseSyncPushBatch", () => {
    const valid = parseSyncPushBatch({
      docs: [{ seq: 1 }],
      deviceNowMs: t0,
      remainingPendingCount: 0,
    });
    expect(valid.remainingPendingCount).toBe(0);

    expect(() =>
      parseSyncPushBatch({
        docs: [{ seq: 1 }],
        remainingPendingCount: -1,
      })
    ).toThrow("remainingPendingCount");

    expect(() =>
      parseSyncPushBatch({
        docs: [{ seq: 1 }],
        remainingPendingCount: 1.5,
      })
    ).toThrow("remainingPendingCount");
  });

  it("declares europe-west1 region and 15-minute schedule on disableRevokedDevicesAuth", () => {
    const meta = (
      disableRevokedDevicesAuth as unknown as { __endpoint?: ScheduleEndpointMeta }
    ).__endpoint;
    expect(meta?.region).toEqual([REGION]);
    expect(meta?.scheduleTrigger?.schedule).toBe("every 15 minutes");
  });
});

describe("Revoked device Auth disablement (Auth + Firestore + Functions Emulators, TAS2-82)", () => {
  const suffix = Date.now();
  const ownerUid = `rev_auth_owner_${suffix}`;
  const ulids = new UlidFactory();

  let db: Firestore;
  let auth: Auth;
  let companyId = "";
  let branchId = "";
  let ownerMemberId = "";
  let ownerToken = "";

  async function activateFreshDevice(label: string): Promise<{
    deviceId: string;
    deviceUid: string;
    invoicePrefix: string;
    deviceToken: string;
  }> {
    const res = await callFunction<{
      deviceId: string;
      invoicePrefix: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        companyId,
        branchId,
        label,
        activationCode: `CODE-${ulids.next()}`,
      },
      ownerToken
    );
    expect(res.status).toBe(200);
    const deviceId = res.result!.deviceId;
    const deviceToken = await signInWithCustomToken(res.result!.customToken);
    return {
      deviceId,
      deviceUid: `device_${deviceId}`,
      invoicePrefix: res.result!.invoicePrefix,
      deviceToken,
    };
  }

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    db = getFirestore();
    auth = getAuth();

    await auth.createUser({
      uid: ownerUid,
      email: `${ownerUid}@tashil.test`,
    });
    ownerToken = await freshIdTokenForUid(ownerUid);

    const created = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
    }>(
      "createCompany",
      {
        code: `RA${String(suffix).slice(-6)}`,
        legalName: "شركة اختبار تعطيل الأجهزة الملغية",
        tradeName: "تسهيل إلغاء",
        branchName: "الفرع الرئيسي",
        branchCode: "MAIN",
        ownerDisplayName: "مالك الاختبار",
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerMemberId = created.result!.memberId;
    ownerToken = await freshIdTokenForUid(ownerUid);
  });

  it("keeps soft-revoked device Auth enabled before 72h, disables and logs auditLogs at >= 72h, and is idempotent", async () => {
    const dev = await activateFreshDevice("كاشير مهلة 72 ساعة");

    // Soft-revoke (immediateLockout: false).
    const revokeRes = await callFunction(
      "revokeDevice",
      {
        deviceId: dev.deviceId,
        reason: "تبديل جهاز فرع",
        immediateLockout: false,
      },
      ownerToken
    );
    expect(revokeRes.status).toBe(200);

    const devSnapAfterRevoke = await db
      .doc(`companies/${companyId}/devices/${dev.deviceId}`)
      .get();
    const revokedAtMs = (devSnapAfterRevoke.data()!.revokedAt as Timestamp).toMillis();

    // Auth user MUST still be enabled immediately after soft-revoke.
    expect((await auth.getUser(dev.deviceUid)).disabled).toBe(false);

    // Pre-window sweep at T + 24h -> stays enabled, no auditLogs entry!
    const preSummary = await sweepRevokedDeviceAuth(db, auth, {
      companyId,
      nowMs: revokedAtMs + 24 * 60 * 60 * 1000,
    });
    expect(preSummary.disabledGraceExpired).toBe(0);
    expect(preSummary.disabledOutboxDrained).toBe(0);
    expect(preSummary.skippedWithinGrace).toBeGreaterThanOrEqual(1);
    expect((await auth.getUser(dev.deviceUid)).disabled).toBe(false);

    // Post-window sweep at T + 72h + 1s -> disables Auth user, revokes refresh
    // tokens, marks authDisabledAt, and writes `device.auth_disabled` auditLog!
    const beforeDisableTokensValid = (await auth.getUser(dev.deviceUid))
      .tokensValidAfterTime;
    const postSummary = await sweepRevokedDeviceAuth(db, auth, {
      companyId,
      nowMs: revokedAtMs + REVOKED_DEVICE_AUTH_GRACE_MS + 1000,
    });
    expect(postSummary.disabledGraceExpired).toBe(1);
    expect(postSummary.errors).toBe(0);

    const userAfter = await auth.getUser(dev.deviceUid);
    expect(userAfter.disabled).toBe(true);
    expect(userAfter.tokensValidAfterTime).toBeDefined();
    if (beforeDisableTokensValid) {
      expect(Date.parse(userAfter.tokensValidAfterTime!)).toBeGreaterThanOrEqual(
        Date.parse(beforeDisableTokensValid)
      );
    }

    const devAfter = (
      await db.doc(`companies/${companyId}/devices/${dev.deviceId}`).get()
    ).data()!;
    expect(devAfter.authDisabledAt).toBeInstanceOf(Timestamp);
    expect(devAfter.authDisabledReason).toBe("grace_period_expired");

    const auditSnap = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("action", "==", "device.auth_disabled")
      .where("targetId", "==", dev.deviceId)
      .get();
    expect(auditSnap.size).toBe(1);
    expect(auditSnap.docs[0]!.data()).toMatchObject({
      action: "device.auth_disabled",
      targetType: "device",
      targetId: dev.deviceId,
      actorMemberId: "system",
      reason: "grace_period_expired",
      branchId,
    });

    // Second sweep -> strictly idempotent AND does not re-read already-disabled
    // device (filtered at query level via `authDisabledAt == null`).
    const repeatSummary = await sweepRevokedDeviceAuth(db, auth, {
      companyId,
      nowMs: revokedAtMs + REVOKED_DEVICE_AUTH_GRACE_MS + 60_000,
    });
    expect(repeatSummary.disabledGraceExpired).toBe(0);
    expect(repeatSummary.devicesInspected).toBe(0);

    const auditSnapRepeat = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("action", "==", "device.auth_disabled")
      .where("targetId", "==", dev.deviceId)
      .get();
    expect(auditSnapRepeat.size).toBe(1);
  });

  it("disables soft-revoked device Auth immediately before 72h once syncPush reports outbox drained (remainingPendingCount == 0)", async () => {
    const dev = await activateFreshDevice("كاشير تفريغ الطابور");

    // Soft-revoke while offline sales are still queued on the device.
    const revokeRes = await callFunction(
      "revokeDevice",
      {
        deviceId: dev.deviceId,
        reason: "صيانة جهاز",
        immediateLockout: false,
      },
      ownerToken
    );
    expect(revokeRes.status).toBe(200);

    const revokedAtMs = (
      (await db.doc(`companies/${companyId}/devices/${dev.deviceId}`).get())
        .data()!.revokedAt as Timestamp
    ).toMillis();

    // Batch 1: device flushes seq 1 with remainingPendingCount: 1 (NOT drained yet).
    const sampleProdId = "01J0000000PR0DVCT000000001";
    const t1 = revokedAtMs - 10_000;
    const sale1Id = ulids.next(t1);
    const payload1 = {
      id: sale1Id,
      branchId,
      deviceId: dev.deviceId,
      deviceSeq: 1,
      deviceTime: new Date(t1).toISOString(),
      businessDay: "20261215",
      createdBy: ownerMemberId,
      cashierMemberId: ownerMemberId,
      customerId: "00000000000000000000000000",
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      invoiceNo: `${dev.invoicePrefix}-20261215-000001`,
      subTotal: 5000,
      discount: 0,
      invoiceDiscount: 0,
      tax: 0,
      total: 5000,
      paidTotal: 5000,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: sampleProdId,
          productName: "صنف اختبار",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 5000,
          unitCost: 1000,
          costPrice: 1000,
          priceOverridden: false,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: 5000,
          lineNet: 5000,
          lineTax: 0,
          lineTotal: 5000,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 5000 }],
    };
    const hash1 = computePayloadHash(payload1);
    const push1 = await callFunction(
      "syncPush",
      {
        deviceNowMs: Date.now(),
        remainingPendingCount: 1,
        docs: [
          {
            seq: 1,
            collection: "sales",
            docType: "sale",
            docId: sale1Id,
            payload: payload1,
            hash: hash1,
            prevHash: "",
            deviceTime: t1,
            hashVersion: HASH_VERSION,
          },
        ],
      },
      dev.deviceToken
    );
    expect(push1.status).toBe(200);

    // Sweeper at T + 1h leaves Auth enabled because 1 row is still pending.
    await sweepRevokedDeviceAuth(db, auth, {
      companyId,
      nowMs: revokedAtMs + 60 * 60 * 1000,
    });
    expect((await auth.getUser(dev.deviceUid)).disabled).toBe(false);

    // Batch 2: device flushes final seq 2 with remainingPendingCount: 0 -> outboxDrainedAt set!
    const t2 = revokedAtMs - 5_000;
    const sale2Id = ulids.next(t2);
    const payload2 = {
      id: sale2Id,
      branchId,
      deviceId: dev.deviceId,
      deviceSeq: 2,
      deviceTime: new Date(t2).toISOString(),
      businessDay: "20261215",
      createdBy: ownerMemberId,
      cashierMemberId: ownerMemberId,
      customerId: "00000000000000000000000000",
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      invoiceNo: `${dev.invoicePrefix}-20261215-000002`,
      subTotal: 7500,
      discount: 0,
      invoiceDiscount: 0,
      tax: 0,
      total: 7500,
      paidTotal: 7500,
      changeDue: 0,
      items: [
        {
          lineNo: 1,
          productId: sampleProdId,
          productName: "صنف اختبار",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 7500,
          unitCost: 1000,
          costPrice: 1000,
          priceOverridden: false,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: 7500,
          lineNet: 7500,
          lineTax: 0,
          lineTotal: 7500,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: 7500 }],
    };
    const hash2 = computePayloadHash(payload2);
    const push2 = await callFunction(
      "syncPush",
      {
        deviceNowMs: Date.now(),
        remainingPendingCount: 0,
        docs: [
          {
            seq: 2,
            collection: "sales",
            docType: "sale",
            docId: sale2Id,
            payload: payload2,
            hash: hash2,
            prevHash: hash1,
            deviceTime: t2,
            hashVersion: HASH_VERSION,
          },
        ],
      },
      dev.deviceToken
    );
    expect(push2.status).toBe(200);

    // Sweeper at T + 1h (well before 72h!) disables Auth immediately!
    const drainedSummary = await sweepRevokedDeviceAuth(db, auth, {
      companyId,
      nowMs: revokedAtMs + 60 * 60 * 1000,
    });
    expect(drainedSummary.disabledOutboxDrained).toBe(1);
    expect((await auth.getUser(dev.deviceUid)).disabled).toBe(true);

    const devAfter = (
      await db.doc(`companies/${companyId}/devices/${dev.deviceId}`).get()
    ).data()!;
    expect(devAfter.authDisabledReason).toBe("outbox_drained");

    const auditSnap = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("action", "==", "device.auth_disabled")
      .where("targetId", "==", dev.deviceId)
      .get();
    expect(auditSnap.size).toBe(1);
    expect(auditSnap.docs[0]!.data().reason).toBe("outbox_drained");
  });

  it("skips immediateLockout devices, handles deleted Auth users cleanly, and runs scheduled handler", async () => {
    const devImmediate = await activateFreshDevice("كاشير قفل فوري");
    const devDeletedUser = await activateFreshDevice("كاشير محذوف من Auth");

    await callFunction(
      "revokeDevice",
      {
        deviceId: devImmediate.deviceId,
        reason: "جهاز مسروق",
        immediateLockout: true,
      },
      ownerToken
    );

    await callFunction(
      "revokeDevice",
      {
        deviceId: devDeletedUser.deviceId,
        reason: "حذف مستخدم",
        immediateLockout: false,
      },
      ownerToken
    );
    // Delete Auth user manually to verify auth/user-not-found handling.
    await auth.deleteUser(devDeletedUser.deviceUid);

    const revokedAtMs = (
      (
        await db
          .doc(`companies/${companyId}/devices/${devDeletedUser.deviceId}`)
          .get()
      ).data()!.revokedAt as Timestamp
    ).toMillis();

    const summary = await sweepRevokedDeviceAuth(db, auth, {
      companyId,
      nowMs: revokedAtMs + REVOKED_DEVICE_AUTH_GRACE_MS + 1000,
    });
    // `devImmediate` has `authDisabledAt != null` so it is excluded by query;
    // `devDeletedUser` is the sole device inspected and marked disabled cleanly.
    expect(summary.devicesInspected).toBe(1);
    expect(summary.disabledGraceExpired).toBe(1);
    expect(summary.errors).toBe(0);

    // Suspended company sweep: soft-revoked device in a suspended company is
    // still swept and locked out after 72h (Finding #2).
    const suspendedCompanyId = ulids.next();
    const suspendedDeviceId = ulids.next();
    const suspendedUid = `device_${suspendedDeviceId}`;
    await auth.createUser({ uid: suspendedUid });
    await db.doc(`companies/${suspendedCompanyId}`).set({
      status: "suspended",
    });
    await db
      .doc(`companies/${suspendedCompanyId}/devices/${suspendedDeviceId}`)
      .set({
        branchId: ulids.next(),
        status: "revoked",
        immediateLockout: false,
        revokedAt: Timestamp.fromMillis(
          revokedAtMs - REVOKED_DEVICE_AUTH_GRACE_MS - 5000
        ),
        authDisabledAt: null,
        revision: 2,
      });

    const globalSweep = await sweepRevokedDeviceAuth(db, auth, {
      nowMs: revokedAtMs,
    });
    expect(globalSweep.disabledGraceExpired).toBeGreaterThanOrEqual(1);
    expect((await auth.getUser(suspendedUid)).disabled).toBe(true);

    // Smoke-test the scheduled function handler itself.
    await disableRevokedDevicesAuth.run({
      scheduleTime: new Date().toISOString(),
    });
  });
});
