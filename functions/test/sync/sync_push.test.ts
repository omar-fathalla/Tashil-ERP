import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { UlidFactory } from "../../src/core/ulid";
import {
  callFunction,
  freshIdTokenForUid,
  PROJECT_ID,
  signInWithCustomToken,
} from "../helpers/callable_client";

interface SyncPushResponse {
  serverTimeMs: number;
  clockOffsetMs: number;
  clockSkew: boolean;
  deviceStatus: "active" | "revoked";
  lastAckedSeq: number;
  results: Array<{
    seq: number;
    status: "created" | "duplicate" | "conflict" | "failed";
    reason?: string;
    flags?: string[];
  }>;
}

describe("syncPush callable (Auth + Firestore + Functions Emulators, TAS2-32)", () => {
  const suffix = Date.now();
  const ownerUid = `sync_owner_${suffix}`;
  const ulids = new UlidFactory();

  let companyId = "";
  let branchId = "";
  let ownerMemberId = "";
  let deviceId = "";
  let devicePrefix = "";
  let deviceToken = "";
  let ownerToken = "";

  const sampleProductId = "01J0000000PR0DVCT000000001";

  let seqCounter = 0;
  let chainHash = "";

  function buildChainedSaleDoc(options?: {
    seq?: number;
    docId?: string;
    deviceTime?: number;
    invoiceNo?: string;
    totalPiastres?: number;
    branchIdOverride?: string;
    prevHashOverride?: string;
    extraPayload?: Record<string, unknown>;
    advanceChain?: boolean;
  }) {
    const seq = options?.seq ?? ++seqCounter;
    const deviceTime = options?.deviceTime ?? Date.now();
    const docId = options?.docId ?? ulids.next(deviceTime);
    const invoiceNo =
      options?.invoiceNo ??
      `${devicePrefix}-20261215-${String(seq).padStart(4, "0")}`;
    const total = options?.totalPiastres ?? 15000;
    const payload: Record<string, unknown> = {
      id: docId,
      branchId: options?.branchIdOverride ?? branchId,
      deviceId,
      deviceSeq: seq,
      deviceTime: new Date(deviceTime).toISOString(),
      businessDay: "20261215",
      createdBy: ownerMemberId,
      cashierMemberId: ownerMemberId,
      customerId: "00000000000000000000000000",
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      invoiceNo,
      subTotal: total,
      discount: 0,
      invoiceDiscount: 0,
      tax: 0,
      total,
      paidTotal: total,
      changeDue: 0,
      totalPiastres: total,
      items: [
        {
          lineNo: 1,
          productId: sampleProductId,
          productName: "صنف اختبار",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: total,
          unitCost: 1000,
          costPrice: 1000,
          priceOverridden: false,
          lineDiscount: 0,
          vatRateBp: 0,
          lineGross: total,
          lineNet: total,
          lineTax: 0,
          lineTotal: total,
          trackStock: true,
        },
      ],
      payments: [{ lineNo: 1, method: "cash", amount: total }],
      ...(options?.extraPayload ?? {}),
    };
    const hash = computePayloadHash(payload);
    const prevHash = options?.prevHashOverride ?? chainHash;
    if (options?.advanceChain !== false) {
      chainHash = hash;
    }
    return {
      seq,
      collection: "sales",
      docType: "sale",
      docId,
      payload,
      hash,
      prevHash,
      deviceTime,
      hashVersion: HASH_VERSION,
    };
  }

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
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
        code: `SP${String(suffix).slice(-6)}`,
        legalName: "شركة تسهيل لاختبار المزامنة",
        tradeName: "تسهيل مزامنة",
        branchName: "الفرع الرئيسي",
        branchCode: "MAIN",
        ownerDisplayName: "مالك المزامنة",
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerMemberId = created.result!.memberId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    const activated = await callFunction<{
      deviceId: string;
      invoicePrefix: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId,
        label: "كاشير المزامنة 1",
        serialNo: `SUNMI-SYNC-${suffix}`,
      },
      ownerToken
    );
    expect(activated.status).toBe(200);
    deviceId = activated.result!.deviceId;
    devicePrefix = activated.result!.invoicePrefix;
    deviceToken = await signInWithCustomToken(activated.result!.customToken);
  });

  it("rejects unauthenticated callers, staff callers, and invalid batch sizes", async () => {
    const unauth = await callFunction("syncPush", { docs: [] });
    expect(unauth.error?.status).toBe("UNAUTHENTICATED");

    const staff = await callFunction(
      "syncPush",
      { docs: [buildChainedSaleDoc({ seq: 999, advanceChain: false })] },
      ownerToken
    );
    expect(staff.error?.status).toBe("PERMISSION_DENIED");

    const empty = await callFunction("syncPush", { docs: [] }, deviceToken);
    expect(empty.error?.status).toBe("INVALID_ARGUMENT");

    const tooMany = await callFunction(
      "syncPush",
      {
        docs: Array.from({ length: 21 }, (_, idx) =>
          buildChainedSaleDoc({ seq: idx + 1, advanceChain: false })
        ),
      },
      deviceToken
    );
    expect(tooMany.error?.status).toBe("INVALID_ARGUMENT");
  });

  it("creates a document, claims documentNumbers, returns duplicate on retry, and writes syncDeadLetters on hash conflict", async () => {
    const db = getFirestore();
    const sale1 = buildChainedSaleDoc();

    // 1. First push -> created
    const first = await callFunction<SyncPushResponse>(
      "syncPush",
      { docs: [sale1], deviceNowMs: sale1.deviceTime },
      deviceToken
    );
    expect(first.status).toBe(200);
    expect(first.result?.results).toEqual([
      { seq: sale1.seq, status: "created", flags: [] },
    ]);
    expect(first.result?.lastAckedSeq).toBe(sale1.seq);
    expect(first.result?.clockSkew).toBe(false);

    const storedDoc = await db
      .doc(`companies/${companyId}/sales/${sale1.docId}`)
      .get();
    expect(storedDoc.exists).toBe(true);
    expect(storedDoc.data()?.payloadHash).toBe(sale1.hash);
    expect(storedDoc.data()?.totalPiastres).toBe(15000);
    expect(storedDoc.data()?.serverReceivedAt).toBeDefined();

    const claimedNum = await db
      .doc(
        `companies/${companyId}/documentNumbers/${String(sale1.payload.invoiceNo)}`
      )
      .get();
    expect(claimedNum.exists).toBe(true);
    expect(claimedNum.data()?.docId).toBe(sale1.docId);

    const deviceSnap = await db
      .doc(`companies/${companyId}/devices/${deviceId}`)
      .get();
    expect(deviceSnap.data()?.lastAckedSeq).toBe(sale1.seq);
    expect(deviceSnap.data()?.lastChainHash).toBe(sale1.hash);

    // 2. Identical retry -> duplicate (no-op)
    const retry = await callFunction<SyncPushResponse>(
      "syncPush",
      { docs: [sale1], deviceNowMs: sale1.deviceTime },
      deviceToken
    );
    expect(retry.status).toBe(200);
    expect(retry.result?.results).toEqual([
      { seq: sale1.seq, status: "duplicate", flags: [] },
    ]);

    // 3. Same docId with modified body (valid hash for modified body) -> conflict + dead letter, original untouched
    const tamperedSeq = ++seqCounter;
    const tampered = buildChainedSaleDoc({
      seq: tamperedSeq,
      docId: sale1.docId,
      totalPiastres: 99999,
      advanceChain: false,
    });
    const conflict = await callFunction<SyncPushResponse>(
      "syncPush",
      { docs: [tampered], deviceNowMs: tampered.deviceTime },
      deviceToken
    );
    expect(conflict.status).toBe(200);
    expect(conflict.result?.results).toEqual([
      { seq: tamperedSeq, status: "conflict", reason: "hash_conflict" },
    ]);

    const afterConflict = await db
      .doc(`companies/${companyId}/sales/${sale1.docId}`)
      .get();
    expect(afterConflict.data()?.totalPiastres).toBe(15000);
    expect(afterConflict.data()?.payloadHash).toBe(sale1.hash);

    const deadLetter = await db
      .doc(`companies/${companyId}/syncDeadLetters/${deviceId}_${tamperedSeq}`)
      .get();
    expect(deadLetter.exists).toBe(true);
    expect(deadLetter.data()?.docId).toBe(sale1.docId);
    expect(deadLetter.data()?.existingHash).toBe(sale1.hash);
    expect(deadLetter.data()?.incomingHash).toBe(tampered.hash);
  });

  it("processes a batch of 20 where 1 bad doc fails without blocking the other 19", async () => {
    const db = getFirestore();
    const batchDocs: Record<string, unknown>[] = [];
    const expectedGoodIds: string[] = [];
    let badSeq = 0;

    for (let i = 0; i < 20; i++) {
      if (i === 9) {
        badSeq = ++seqCounter;
        const bad = buildChainedSaleDoc({ seq: badSeq, advanceChain: false });
        batchDocs.push({
          ...bad,
          hash: "f".repeat(64), // deliberate hash mismatch
        });
      } else {
        const good = buildChainedSaleDoc();
        expectedGoodIds.push(good.docId);
        batchDocs.push(good);
      }
    }

    const res = await callFunction<SyncPushResponse>(
      "syncPush",
      { docs: batchDocs, deviceNowMs: Date.now() },
      deviceToken
    );
    expect(res.status).toBe(200);
    expect(res.result?.results).toHaveLength(20);

    const failedResults = res.result!.results.filter((r) => r.status === "failed");
    const createdResults = res.result!.results.filter(
      (r) => r.status === "created"
    );
    expect(failedResults).toEqual([
      { seq: badSeq, status: "failed", reason: "hash_mismatch" },
    ]);
    expect(createdResults).toHaveLength(19);

    // Spot-check first and last valid docs in Firestore.
    const firstSnap = await db
      .doc(`companies/${companyId}/sales/${expectedGoodIds[0]}`)
      .get();
    const lastSnap = await db
      .doc(`companies/${companyId}/sales/${expectedGoodIds[18]}`)
      .get();
    expect(firstSnap.exists).toBe(true);
    expect(lastSnap.exists).toBe(true);
  });

  it("flags duplicate_number and clock_skew without rejecting printed receipts, and accepts auditLogs documents", async () => {
    const db = getFirestore();

    // Pre-claim the next invoice number under a different docId + skew
    // deviceTime by 15 minutes to verify non-blocking duplicate_number &
    // clock_skew flags.
    const skewedTimeMs = Date.now() - 15 * 60 * 1000;
    const dupInvoiceDoc = buildChainedSaleDoc({
      deviceTime: skewedTimeMs,
    });
    await db
      .doc(
        `companies/${companyId}/documentNumbers/${String(dupInvoiceDoc.payload.invoiceNo)}`
      )
      .set({
        id: String(dupInvoiceDoc.payload.invoiceNo),
        companyId,
        collection: "sales",
        docId: "01J00000000THER0SA1E000001",
      });

    // Also include a Manager PIN Override auditLog document (TAS2-36 / TAS2-112).
    const auditSeq = ++seqCounter;
    const auditTime = Date.now();
    const auditId = ulids.next(auditTime);
    const auditPayload = {
      id: auditId,
      branchId,
      deviceId,
      deviceSeq: auditSeq,
      deviceTime: new Date(auditTime).toISOString(),
      businessDay: "20261215",
      createdBy: "01J0000000MEMBER0000000002",
      action: "pos.discount_override",
      permission: "pos.discount",
      actorMemberId: "01J0000000MEMBER0000000002",
      actorName: "كاشير 1",
      approvedByMemberId: "01J0000000MEMBER0000000001",
      approvedByName: "المدير",
      entityType: "sale",
      entityId: dupInvoiceDoc.docId,
      details: { discountBp: 1500 },
      hashVersion: HASH_VERSION,
    };
    const auditHash = computePayloadHash(auditPayload);
    const auditDoc = {
      seq: auditSeq,
      collection: "auditLogs",
      docType: "audit_log",
      docId: auditId,
      payload: auditPayload,
      hash: auditHash,
      prevHash: chainHash,
      deviceTime: auditTime,
      hashVersion: HASH_VERSION,
    };
    chainHash = auditHash;

    // Also include a disallowed collection & disabled module (`expenses` is not in starter modules).
    const disallowedSeq = ++seqCounter;
    const disallowedDoc = {
      ...buildChainedSaleDoc({ seq: disallowedSeq, advanceChain: false }),
      collection: "stockLevels",
    };
    const disabledModSeq = ++seqCounter;
    const disabledModDoc = {
      ...buildChainedSaleDoc({ seq: disabledModSeq, advanceChain: false }),
      collection: "expenses",
    };

    const res = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [dupInvoiceDoc, auditDoc, disallowedDoc, disabledModDoc],
        deviceNowMs: skewedTimeMs,
      },
      deviceToken
    );
    expect(res.status).toBe(200);
    expect(res.result?.clockSkew).toBe(true);
    expect(Math.abs(res.result!.clockOffsetMs)).toBeGreaterThan(5 * 60 * 1000);

    expect(res.result?.results).toEqual([
      {
        seq: dupInvoiceDoc.seq,
        status: "created",
        flags: ["clock_skew", "duplicate_number"],
      },
      {
        seq: auditSeq,
        status: "created",
        flags: [],
      },
      {
        seq: disallowedSeq,
        status: "failed",
        reason: "disallowed_collection:stockLevels",
      },
      {
        seq: disabledModSeq,
        status: "failed",
        reason: "module_disabled:expenses",
      },
    ]);

    const storedAudit = await db
      .doc(`companies/${companyId}/auditLogs/${auditId}`)
      .get();
    expect(storedAudit.exists).toBe(true);
    expect(storedAudit.data()?.action).toBe("pos.discount_override");
    expect(storedAudit.data()?.approvedByName).toBe("المدير");
  });

  it("handles soft-revoked devices per sync-strategy §3.2 and blocks immediateLockout devices", async () => {
    // Activate a second device to test revocation lifecycle cleanly.
    const activated2 = await callFunction<{
      deviceId: string;
      invoicePrefix: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId,
        label: "كاشير ملغي تجريبي",
        serialNo: `SUNMI-REV-${suffix}`,
      },
      ownerToken
    );
    expect(activated2.status).toBe(200);
    const revDeviceId = activated2.result!.deviceId;
    const revPrefix = activated2.result!.invoicePrefix;
    const revToken = await signInWithCustomToken(activated2.result!.customToken);

    const preRevokeTime = Date.now() - 60_000;
    const revokeRes = await callFunction(
      "revokeDevice",
      {
        deviceId: revDeviceId,
        reason: "استبدال جهاز",
        immediateLockout: false,
      },
      ownerToken
    );
    expect(revokeRes.status).toBe(200);

    const postRevokeTime = Date.now() + 5_000;

    const makeRevSale = (seq: number, deviceTime: number, prevHash: string) => {
      const docId = ulids.next(deviceTime);
      const payload = {
        id: docId,
        branchId,
        deviceId: revDeviceId,
        deviceSeq: seq,
        deviceTime: new Date(deviceTime).toISOString(),
        businessDay: "20261215",
        createdBy: ownerMemberId,
        cashierMemberId: ownerMemberId,
        customerId: "00000000000000000000000000",
        customerName: "عميل نقدي",
        pricesIncludeVat: true,
        invoiceNo: `${revPrefix}-20261215-${String(seq).padStart(4, "0")}`,
        subTotal: 5000,
        discount: 0,
        invoiceDiscount: 0,
        tax: 0,
        total: 5000,
        paidTotal: 5000,
        changeDue: 0,
        totalPiastres: 5000,
        items: [
          {
            lineNo: 1,
            productId: sampleProductId,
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
      return {
        seq,
        collection: "sales",
        docType: "sale",
        docId,
        payload,
        hash: computePayloadHash(payload),
        prevHash,
        deviceTime,
        hashVersion: HASH_VERSION,
      };
    };

    const preDoc = makeRevSale(1, preRevokeTime, "");
    const postDoc = makeRevSale(2, postRevokeTime, preDoc.hash);

    const pushRes = await callFunction<SyncPushResponse>(
      "syncPush",
      { docs: [preDoc, postDoc], deviceNowMs: Date.now() },
      revToken
    );
    expect(pushRes.status).toBe(200);
    expect(pushRes.result?.deviceStatus).toBe("revoked");
    expect(pushRes.result?.results).toEqual([
      { seq: 1, status: "created", flags: [] },
      { seq: 2, status: "created", flags: ["device_revoked"] },
    ]);

    // Now trigger immediate lockout -> must reject syncPush immediately.
    const lockRes = await callFunction(
      "revokeDevice",
      {
        deviceId: revDeviceId,
        reason: "جهاز مسروق",
        immediateLockout: true,
      },
      ownerToken
    );
    expect(lockRes.status).toBe(200);

    const lockedDoc = makeRevSale(3, Date.now(), postDoc.hash);
    const blockedPush = await callFunction<SyncPushResponse>(
      "syncPush",
      { docs: [lockedDoc], deviceNowMs: Date.now() },
      revToken
    );
    expect(blockedPush.error?.status).toBe("PERMISSION_DENIED");
  });

  it("fails only the offending doc when Firestore rejects a nested array without blocking sibling docs or raising a false seq_gap", async () => {
    const db = getFirestore();
    const goodBefore = buildChainedSaleDoc({ totalPiastres: 4100 });
    const nestedArrayDoc = buildChainedSaleDoc({
      totalPiastres: 4200,
      extraPayload: { invalidNested: [[1, 2]] },
    });
    const goodAfter = buildChainedSaleDoc({ totalPiastres: 4300 });

    const res = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [goodBefore, nestedArrayDoc, goodAfter],
        deviceNowMs: Date.now(),
      },
      deviceToken
    );
    expect(res.status).toBe(200);
    expect(res.result?.results).toHaveLength(3);
    expect(res.result?.results[0]).toEqual({
      seq: goodBefore.seq,
      status: "created",
      flags: [],
    });
    expect(res.result?.results[1]?.seq).toBe(nestedArrayDoc.seq);
    expect(res.result?.results[1]?.status).toBe("failed");
    expect(res.result?.results[1]?.reason).toMatch(/^write_error:/);
    expect(res.result?.results[2]).toEqual({
      seq: goodAfter.seq,
      status: "created",
      flags: [],
    });
    expect(res.result?.lastAckedSeq).toBe(goodAfter.seq);

    // Sibling docs persisted cleanly; nested-array doc was not stored.
    const beforeSnap = await db
      .doc(`companies/${companyId}/sales/${goodBefore.docId}`)
      .get();
    const badSnap = await db
      .doc(`companies/${companyId}/sales/${nestedArrayDoc.docId}`)
      .get();
    const afterSnap = await db
      .doc(`companies/${companyId}/sales/${goodAfter.docId}`)
      .get();
    expect(beforeSnap.exists).toBe(true);
    expect(badSnap.exists).toBe(false);
    expect(afterSnap.exists).toBe(true);

    // No false `sync.seq_gap` audit alert recorded for this batch.
    const gapAlerts = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("action", "==", "sync.seq_gap")
      .where("details.lastAckedSeq", "==", goodAfter.seq)
      .get();
    expect(gapAlerts.empty).toBe(true);
  });
});
