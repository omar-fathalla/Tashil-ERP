import * as fs from "node:fs";
import * as path from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { deleteDoc, doc, getDoc, setDoc, updateDoc } from "firebase/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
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

const FIRESTORE_HOST_PORT =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const [FS_HOST = "127.0.0.1", FS_PORT_STR = "8080"] =
  FIRESTORE_HOST_PORT.split(":");
const FS_PORT = Number(FS_PORT_STR);

describe("auditLogs via syncPush & Firestore tenant isolation (TAS2-112)", () => {
  const suffix = Date.now();
  const ownerUid = `audit_owner_${suffix}`;
  const otherOwnerUid = `audit_other_owner_${suffix}`;
  const ulids = new UlidFactory();

  let companyId = "";
  let otherCompanyId = "";
  let branchId = "";
  let ownerMemberId = "";
  let cashierMemberId = "";
  let deviceId = "";
  let deviceToken = "";
  let rulesEnv: RulesTestEnvironment;

  let seqCounter = 0;
  let chainHash = "";

  function buildAuditPayload(options: {
    docId: string;
    seq: number;
    deviceTimeMs: number;
    branchIdOverride?: string;
    action?: string;
    permission?: string;
    actorMemberId?: string;
    actorName?: string;
    createdBy?: string;
    approvedByMemberId?: string | null;
    approvedByName?: string | null;
    details?: Record<string, unknown>;
  }): Record<string, unknown> {
    const actorId = options.actorMemberId ?? cashierMemberId;
    return {
      id: options.docId,
      branchId: options.branchIdOverride ?? branchId,
      deviceId,
      deviceSeq: options.seq,
      deviceTime: new Date(options.deviceTimeMs).toISOString(),
      businessDay: "20261217",
      createdBy: options.createdBy ?? actorId,
      action: options.action ?? "pos.discount_override",
      permission: options.permission ?? "pos.discount",
      actorMemberId: actorId,
      actorName: options.actorName ?? "كريم الكاشير",
      approvedByMemberId:
        options.approvedByMemberId !== undefined
          ? options.approvedByMemberId
          : ownerMemberId,
      approvedByName:
        options.approvedByName !== undefined
          ? options.approvedByName
          : "محمد المالك",
      entityType: "sale",
      entityId: "01J0000000SA1E000000000001",
      details: options.details ?? {
        discountBp: 1500,
        maxAllowedBp: 500,
        overrideType: "manager_pin",
      },
      hashVersion: HASH_VERSION,
    };
  }

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    await auth.createUser({ uid: ownerUid, email: `${ownerUid}@tashil.test` });
    await auth.createUser({
      uid: otherOwnerUid,
      email: `${otherOwnerUid}@tashil.test`,
    });

    const ownerToken = await freshIdTokenForUid(ownerUid);
    const otherOwnerToken = await freshIdTokenForUid(otherOwnerUid);

    const createdA = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
    }>(
      "createCompany",
      {
        code: `A1${String(suffix).slice(-6)}`,
        legalName: "شركة تدقيق تسهيل",
        tradeName: "ماركت تدقيق تسهيل",
        branchName: "فرع المعادي",
        branchCode: "MAADI",
        ownerDisplayName: "محمد المالك",
      },
      ownerToken
    );
    expect(createdA.status).toBe(200);
    companyId = createdA.result!.companyId;
    branchId = createdA.result!.branchId;
    ownerMemberId = createdA.result!.memberId;
    cashierMemberId = ulids.next();

    const createdB = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
    }>(
      "createCompany",
      {
        code: `A2${String(suffix).slice(-6)}`,
        legalName: "شركة مستأجر آخر",
        tradeName: "ماركت مستأجر آخر",
        branchName: "الفرع الرئيسي",
        branchCode: "OTHER",
        ownerDisplayName: "مالك آخر",
      },
      otherOwnerToken
    );
    expect(createdB.status).toBe(200);
    otherCompanyId = createdB.result!.companyId;

    const ownerTokenWithClaims = await freshIdTokenForUid(ownerUid);
    const activated = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId,
        label: "SUNMI V3 Audit Test",
        serialNo: `SUNMI-V3-AUDIT-${suffix}`,
      },
      ownerTokenWithClaims
    );
    expect(activated.status).toBe(200);
    deviceId = activated.result!.deviceId;
    deviceToken = await signInWithCustomToken(activated.result!.customToken);

    const rules = fs.readFileSync(
      path.resolve(__dirname, "../../../firestore.rules"),
      "utf8"
    );
    rulesEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: { host: FS_HOST, port: FS_PORT, rules },
    });
  });

  afterAll(async () => {
    await rulesEnv?.cleanup();
  });

  it("pushes offline Manager PIN Override audit_log via syncPush, enforces idempotency/dead-letter conflict, and verifies owner vs cross-tenant rules", async () => {
    const db = getFirestore();
    const auditSeq = ++seqCounter;
    const occurredMs = Date.now();
    const auditId = ulids.next(occurredMs);
    const payload = buildAuditPayload({
      docId: auditId,
      seq: auditSeq,
      deviceTimeMs: occurredMs,
    });
    const hash = computePayloadHash(payload);

    // 1) Push offline Manager PIN Override via syncPush -> created
    const pushRes = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [
          {
            seq: auditSeq,
            collection: "auditLogs",
            docType: "audit_log",
            docId: auditId,
            payload,
            hash,
            prevHash: chainHash,
            deviceTime: occurredMs,
            hashVersion: HASH_VERSION,
          },
        ],
        deviceNowMs: occurredMs,
      },
      deviceToken
    );
    expect(pushRes.status).toBe(200);
    expect(pushRes.result?.results).toEqual([
      { seq: auditSeq, status: "created", flags: [] },
    ]);
    chainHash = hash;

    const auditRef = db.doc(`companies/${companyId}/auditLogs/${auditId}`);
    const snap1 = await auditRef.get();
    expect(snap1.exists).toBe(true);
    const stored = snap1.data()!;
    expect(stored.id).toBe(auditId);
    expect(stored.companyId).toBe(companyId);
    expect(stored.branchId).toBe(branchId);
    expect(stored.deviceId).toBe(deviceId);
    expect(stored.deviceSeq).toBe(auditSeq);
    expect(stored.deviceTimeMs).toBe(occurredMs);
    expect(stored.docType).toBe("audit_log");
    expect(stored.payloadHash).toBe(hash);
    expect(stored.action).toBe("pos.discount_override");
    expect(stored.permission).toBe("pos.discount");
    expect(stored.actorMemberId).toBe(cashierMemberId);
    expect(stored.approvedByMemberId).toBe(ownerMemberId);
    expect(stored.approvedByName).toBe("محمد المالك");
    const originalReceivedAt = stored.serverReceivedAt;

    // 2) Exact duplicate replay -> `duplicate`, NEVER overwrites existing doc
    const dupRes = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [
          {
            seq: auditSeq,
            collection: "auditLogs",
            docType: "audit_log",
            docId: auditId,
            payload,
            hash,
            prevHash: "",
            deviceTime: occurredMs,
            hashVersion: HASH_VERSION,
          },
        ],
        deviceNowMs: occurredMs + 5_000,
      },
      deviceToken
    );
    expect(dupRes.status).toBe(200);
    expect(dupRes.result?.results).toEqual([
      { seq: auditSeq, status: "duplicate", flags: [] },
    ]);
    const snapAfterDup = await auditRef.get();
    expect(snapAfterDup.data()!.serverReceivedAt).toEqual(originalReceivedAt);

    // 3) Same docId with tampered details (different payloadHash) -> `conflict`
    //    routed to `syncDeadLetters`, existing auditLogs doc NEVER overwritten
    const conflictSeq = ++seqCounter;
    const tamperedPayload = buildAuditPayload({
      docId: auditId,
      seq: conflictSeq,
      deviceTimeMs: occurredMs + 10_000,
      details: { discountBp: 9900, overrideType: "tampered" },
    });
    const tamperedHash = computePayloadHash(tamperedPayload);
    expect(tamperedHash).not.toBe(hash);

    const conflictRes = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [
          {
            seq: conflictSeq,
            collection: "auditLogs",
            docType: "audit_log",
            docId: auditId,
            payload: tamperedPayload,
            hash: tamperedHash,
            prevHash: chainHash,
            deviceTime: occurredMs + 10_000,
            hashVersion: HASH_VERSION,
          },
        ],
        deviceNowMs: occurredMs + 10_000,
      },
      deviceToken
    );
    expect(conflictRes.status).toBe(200);
    expect(conflictRes.result?.results).toEqual([
      {
        seq: conflictSeq,
        status: "conflict",
        reason: "hash_conflict",
      },
    ]);

    const snapAfterConflict = await auditRef.get();
    expect(snapAfterConflict.data()!.payloadHash).toBe(hash);
    expect(snapAfterConflict.data()!.details).toEqual({
      discountBp: 1500,
      maxAllowedBp: 500,
      overrideType: "manager_pin",
    });

    const deadLetterSnap = await db
      .doc(`companies/${companyId}/syncDeadLetters/${deviceId}_${conflictSeq}`)
      .get();
    expect(deadLetterSnap.exists).toBe(true);
    expect(deadLetterSnap.data()!.collection).toBe("auditLogs");
    expect(deadLetterSnap.data()!.docId).toBe(auditId);
    expect(deadLetterSnap.data()!.existingHash).toBe(hash);
    expect(deadLetterSnap.data()!.incomingHash).toBe(tamperedHash);

    // 4) Firestore Security Rules on the REAL pushed document:
    //    - Same-tenant owner CAN read `companies/{cid}/auditLogs/{id}`
    //    - Other-tenant owner is BLOCKED
    //    - Same-tenant cashier is BLOCKED
    //    - Direct client writes/updates/deletes are BLOCKED for everyone
    const auth = getAuth();
    const ownerClaims = (await auth.getUser(ownerUid)).customClaims ?? {};
    const otherOwnerClaims =
      (await auth.getUser(otherOwnerUid)).customClaims ?? {};
    expect(ownerClaims.cid).toBe(companyId);
    expect(otherOwnerClaims.cid).toBe(otherCompanyId);
    const ownerDb = rulesEnv
      .authenticatedContext(ownerUid, ownerClaims)
      .firestore();
    const otherTenantOwnerDb = rulesEnv
      .authenticatedContext(otherOwnerUid, otherOwnerClaims)
      .firestore();
    const cashierDb = rulesEnv
      .authenticatedContext(`cashier_${suffix}`, {
        ...ownerClaims,
        mid: cashierMemberId,
        role: "cashier",
        perms: ["pos.sell"],
      })
      .firestore();

    const ownerRead = await assertSucceeds(
      getDoc(doc(ownerDb, `companies/${companyId}/auditLogs/${auditId}`))
    );
    expect(ownerRead.exists()).toBe(true);
    expect(ownerRead.data()?.action).toBe("pos.discount_override");
    expect(ownerRead.data()?.approvedByName).toBe("محمد المالك");

    await assertFails(
      getDoc(
        doc(otherTenantOwnerDb, `companies/${companyId}/auditLogs/${auditId}`)
      )
    );
    await assertFails(
      getDoc(doc(cashierDb, `companies/${companyId}/auditLogs/${auditId}`))
    );
    await assertFails(
      updateDoc(doc(ownerDb, `companies/${companyId}/auditLogs/${auditId}`), {
        action: "tampered",
      })
    );
    await assertFails(
      deleteDoc(doc(ownerDb, `companies/${companyId}/auditLogs/${auditId}`))
    );
    await assertFails(
      setDoc(
        doc(ownerDb, `companies/${companyId}/auditLogs/${ulids.next()}`),
        { action: "direct.client.write" }
      )
    );
  });

  it("rejects invalid docType, branch mismatch, bad hash, and malformed audit payloads without blocking valid siblings", async () => {
    const db = getFirestore();
    const nowMs = Date.now();

    const badDocTypeSeq = ++seqCounter;
    const badDocTypeId = ulids.next(nowMs);
    const badDocTypePayload = buildAuditPayload({
      docId: badDocTypeId,
      seq: badDocTypeSeq,
      deviceTimeMs: nowMs,
    });

    const badBranchSeq = ++seqCounter;
    const badBranchId = ulids.next(nowMs + 1);
    const badBranchPayload = buildAuditPayload({
      docId: badBranchId,
      seq: badBranchSeq,
      deviceTimeMs: nowMs + 1,
      branchIdOverride: "01J00000000THERBRANCH00001",
    });

    const badHashSeq = ++seqCounter;
    const badHashId = ulids.next(nowMs + 2);
    const badHashPayload = buildAuditPayload({
      docId: badHashId,
      seq: badHashSeq,
      deviceTimeMs: nowMs + 2,
    });

    const badCreatorSeq = ++seqCounter;
    const badCreatorId = ulids.next(nowMs + 3);
    const badCreatorPayload = buildAuditPayload({
      docId: badCreatorId,
      seq: badCreatorSeq,
      deviceTimeMs: nowMs + 3,
      createdBy: "01J0000000SP00FEDACT0R0001",
    });

    const validSeq = ++seqCounter;
    const validId = ulids.next(nowMs + 4);
    const validPayload = buildAuditPayload({
      docId: validId,
      seq: validSeq,
      deviceTimeMs: nowMs + 4,
      action: "pos.price_override",
      permission: "pos.edit_price",
    });
    const validHash = computePayloadHash(validPayload);

    const res = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [
          {
            seq: badDocTypeSeq,
            collection: "auditLogs",
            docType: "sale",
            docId: badDocTypeId,
            payload: badDocTypePayload,
            hash: computePayloadHash(badDocTypePayload),
            prevHash: chainHash,
            deviceTime: nowMs,
            hashVersion: HASH_VERSION,
          },
          {
            seq: badBranchSeq,
            collection: "auditLogs",
            docType: "audit_log",
            docId: badBranchId,
            payload: badBranchPayload,
            hash: computePayloadHash(badBranchPayload),
            prevHash: chainHash,
            deviceTime: nowMs + 1,
            hashVersion: HASH_VERSION,
          },
          {
            seq: badHashSeq,
            collection: "auditLogs",
            docType: "audit_log",
            docId: badHashId,
            payload: badHashPayload,
            hash: "0".repeat(64),
            prevHash: chainHash,
            deviceTime: nowMs + 2,
            hashVersion: HASH_VERSION,
          },
          {
            seq: badCreatorSeq,
            collection: "auditLogs",
            docType: "audit_log",
            docId: badCreatorId,
            payload: badCreatorPayload,
            hash: computePayloadHash(badCreatorPayload),
            prevHash: chainHash,
            deviceTime: nowMs + 3,
            hashVersion: HASH_VERSION,
          },
          {
            seq: validSeq,
            collection: "auditLogs",
            docType: "audit_log",
            docId: validId,
            payload: validPayload,
            hash: validHash,
            prevHash: chainHash,
            deviceTime: nowMs + 4,
            hashVersion: HASH_VERSION,
          },
        ],
        deviceNowMs: nowMs + 4,
      },
      deviceToken
    );

    expect(res.status).toBe(200);
    expect(res.result?.results).toEqual([
      {
        seq: badDocTypeSeq,
        status: "failed",
        reason: "invalid_audit_log_doc_type",
      },
      {
        seq: badBranchSeq,
        status: "failed",
        reason: "payload_branch_mismatch",
      },
      { seq: badHashSeq, status: "failed", reason: "hash_mismatch" },
      {
        seq: badCreatorSeq,
        status: "failed",
        reason: "audit_created_by_mismatch",
      },
      { seq: validSeq, status: "created", flags: [] },
    ]);

    const storedValid = await db
      .doc(`companies/${companyId}/auditLogs/${validId}`)
      .get();
    expect(storedValid.exists).toBe(true);
    expect(storedValid.data()!.action).toBe("pos.price_override");
  });
});
