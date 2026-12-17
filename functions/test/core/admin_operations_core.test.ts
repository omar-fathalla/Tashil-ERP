import { getApps, initializeApp } from "firebase-admin/app";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import {
  authorizeOperationsCaller,
  resolveDeadLetterCore,
  retryProjectionFailureCore,
} from "../../src/core/adminOperationsCore";
import { nextUlid } from "../../src/core/ulid";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";

describe("adminOperationsCore in-process logic (Firestore Emulator)", () => {
  const companyId = nextUlid();
  const suspendedCompanyId = nextUlid();
  const branchId = nextUlid();
  const deviceId = nextUlid();
  const productId = nextUlid();
  const ownerMemberId = nextUlid();
  const ownerUid = `core_owner_${Date.now()}`;
  const saUid = `core_sa_${Date.now()}`;

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const db = getFirestore();
    await db.doc(`companies/${companyId}`).set({
      id: companyId,
      status: "active",
      permissionsVersion: 1,
    });
    await db.doc(`companies/${companyId}/modules/core`).set({
      id: "core",
      enabled: true,
    });
    await db.doc(`companies/${companyId}/modules/sync_admin`).set({
      id: "sync_admin",
      enabled: true,
    });
    await db.doc(`companies/${companyId}/members/${ownerMemberId}`).set({
      id: ownerMemberId,
      uid: ownerUid,
      roleId: "owner",
      branchIds: [],
      status: "active",
    });
    await db.doc(`companies/${companyId}/products/${productId}`).set({
      id: productId,
      companyId,
      name: "منتج",
      costPrice: 500,
      trackStock: true,
      revision: 1,
    });
    await db.doc(`companies/${suspendedCompanyId}`).set({
      id: suspendedCompanyId,
      status: "suspended",
      permissionsVersion: 1,
    });
  });

  it("validates auth, missing/invalid company, suspended company, and super-admin cross-tenant access", async () => {
    const db = getFirestore();

    await expect(
      authorizeOperationsCaller(db, undefined, companyId)
    ).rejects.toThrow(/Authentication is required/);

    await expect(
      authorizeOperationsCaller(db, { uid: ownerUid, token: {} }, undefined)
    ).rejects.toThrow(/valid target company/);

    await expect(
      authorizeOperationsCaller(
        db,
        { uid: saUid, token: { sa: true } },
        nextUlid()
      )
    ).rejects.toThrow(/Company not found/);

    await expect(
      authorizeOperationsCaller(
        db,
        { uid: saUid, token: { sa: true } },
        suspendedCompanyId
      )
    ).rejects.toThrow(/suspended/);

    const saActor = await authorizeOperationsCaller(
      db,
      { uid: saUid, token: { sa: true, cid: nextUlid() } },
      companyId
    );
    expect(saActor).toEqual({
      companyId,
      actorMemberId: `sa_${saUid}`,
      uid: saUid,
    });

    const ownerActor = await authorizeOperationsCaller(
      db,
      {
        uid: ownerUid,
        token: { cid: companyId, mid: ownerMemberId, role: "owner", pv: 1 },
      },
      companyId
    );
    expect(ownerActor.actorMemberId).toBe(ownerMemberId);
  });

  it("handles resolveDeadLetterCore validation, not-found, resolution, and idempotency", async () => {
    const db = getFirestore();
    const auth = { uid: saUid, token: { sa: true } };

    await expect(
      resolveDeadLetterCore(db, auth, { deadLetterId: "" })
    ).rejects.toThrow(/Invalid resolveDeadLetter/);

    await expect(
      resolveDeadLetterCore(db, auth, {
        companyId,
        deadLetterId: "nested/path/id",
      })
    ).rejects.toThrow(/Invalid resolveDeadLetter/);

    await expect(
      resolveDeadLetterCore(db, auth, {
        companyId,
        deadLetterId: "does_not_exist",
      })
    ).rejects.toThrow(/not found/);

    const dlId = `${deviceId}_10`;
    await db.doc(`companies/${companyId}/syncDeadLetters/${dlId}`).set({
      id: dlId,
      companyId,
      branchId,
      deviceId,
      seq: 10,
      collection: "sales",
      docId: nextUlid(),
      reason: "hash_conflict",
      createdAt: FieldValue.serverTimestamp(),
    });

    const r1 = await resolveDeadLetterCore(db, auth, {
      companyId,
      deadLetterId: dlId,
      resolutionNote: "تمت المعالجة",
    });
    expect(r1).toEqual({
      companyId,
      deadLetterId: dlId,
      status: "resolved",
      alreadyResolved: false,
    });

    const r2 = await resolveDeadLetterCore(db, auth, {
      companyId,
      deadLetterId: dlId,
    });
    expect(r2.alreadyResolved).toBe(true);
  });

  it("handles retryProjectionFailureCore validation, not-found, dismiss, already-resolved, source-missing, projection error, and successful retry", async () => {
    const db = getFirestore();
    const auth = { uid: saUid, token: { sa: true } };

    await expect(
      retryProjectionFailureCore(db, auth, { failureId: "" })
    ).rejects.toThrow(/Invalid retryProjectionFailure/);

    await expect(
      retryProjectionFailureCore(db, auth, {
        companyId,
        failureId: "nested/escape",
        action: "dismiss",
      })
    ).rejects.toThrow(/Invalid retryProjectionFailure/);

    await expect(
      retryProjectionFailureCore(db, auth, {
        companyId,
        failureId: "missing_failure",
      })
    ).rejects.toThrow(/not found/);

    // Non-retryable gap failure
    const gapId = `gap_${deviceId}_5`;
    await db.doc(`companies/${companyId}/projectionFailures/${gapId}`).set({
      id: gapId,
      companyId,
      collection: "projection_gap",
      docId: "gap",
      status: "failed",
    });
    await expect(
      retryProjectionFailureCore(db, auth, {
        companyId,
        failureId: gapId,
        action: "retry",
      })
    ).rejects.toThrow(/dismiss it instead/);

    // Dismiss it, then call again for already_resolved branch
    const dismissed = await retryProjectionFailureCore(db, auth, {
      companyId,
      failureId: gapId,
      action: "dismiss",
      note: "ok",
    });
    expect(dismissed).toMatchObject({
      status: "resolved",
      resolved: true,
      outcome: "dismissed",
    });

    const already = await retryProjectionFailureCore(db, auth, {
      companyId,
      failureId: gapId,
      action: "retry",
    });
    expect(already.outcome).toBe("already_resolved");

    // Source missing branch
    const missingSrcId = `openingBalances_${nextUlid()}`;
    await db
      .doc(`companies/${companyId}/projectionFailures/${missingSrcId}`)
      .set({
        id: missingSrcId,
        companyId,
        collection: "openingBalances",
        docId: nextUlid(),
        status: "failed",
      });
    const missingRes = await retryProjectionFailureCore(db, auth, {
      companyId,
      failureId: missingSrcId,
      action: "retry",
    });
    expect(missingRes).toMatchObject({
      status: "failed",
      resolved: false,
      outcome: "source_missing",
    });

    // Projection error branch (malformed source doc)
    const badDocId = nextUlid();
    const badFailId = `openingBalances_${badDocId}`;
    await db.doc(`companies/${companyId}/openingBalances/${badDocId}`).set({
      id: badDocId,
      companyId,
      branchId,
      deviceId: "not-a-ulid",
      deviceSeq: 1,
    });
    await db
      .doc(`companies/${companyId}/projectionFailures/${badFailId}`)
      .set({
        id: badFailId,
        companyId,
        branchId,
        collection: "openingBalances",
        docId: badDocId,
        status: "failed",
      });
    const errRes = await retryProjectionFailureCore(db, auth, {
      companyId,
      failureId: badFailId,
      action: "retry",
    });
    expect(errRes).toMatchObject({
      status: "failed",
      resolved: false,
      outcome: "error",
    });
    expect(errRes.errorMessage).toBeTruthy();

    // Successful retry branch
    const goodDocId = nextUlid();
    const goodFailId = `openingBalances_${goodDocId}`;
    const nowMs = Date.now();
    await db.doc(`companies/${companyId}/openingBalances/${goodDocId}`).set({
      id: goodDocId,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTime: Timestamp.fromMillis(nowMs),
      deviceTimeMs: nowMs,
      businessDay: "20261217",
      lines: [
        { lineNo: 1, productId, quantityMilli: 3000, unitCost: 500 },
      ],
      createdBy: "owner",
    });
    await db
      .doc(`companies/${companyId}/projectionFailures/${goodFailId}`)
      .set({
        id: goodFailId,
        companyId,
        branchId,
        collection: "openingBalances",
        docId: goodDocId,
        status: "failed",
      });
    const okRes = await retryProjectionFailureCore(db, auth, {
      companyId,
      failureId: goodFailId,
      action: "retry",
    });
    expect(okRes).toMatchObject({
      status: "resolved",
      resolved: true,
      outcome: "applied",
    });
  });
});
