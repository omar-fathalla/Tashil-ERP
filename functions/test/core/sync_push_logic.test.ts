import { describe, expect, it } from "vitest";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { ALL_MODULE_IDS, type ModuleId } from "../../src/core/modules";
import {
  classifyFirestoreTransactionError,
  CLOCK_SKEW_THRESHOLD_MS,
  computeDocumentFlags,
  evaluateDeviceSyncProgress,
  extractDeviceClaims,
  MAX_SYNC_PUSH_BATCH_SIZE,
  parseSyncPushBatch,
  validateSyncPushItem,
} from "../../src/core/syncPushLogic";
import { UlidFactory } from "../../src/core/ulid";

const COMPANY_ID = "01J0000000C0MPANYA00000001";
const DEVICE_ID = "01J0000000DEV1CE0000000001";
const BRANCH_ID = "01J0000000BRANCH0000000001";
const OTHER_BRANCH_ID = "01J0000000BRANCH0000000002";

const ALL_MODULES = new Set<ModuleId>(ALL_MODULE_IDS);

function makeValidDoc(options?: {
  seq?: number;
  collection?: string;
  docId?: string;
  deviceTime?: number;
  prevHash?: string;
  payloadOverrides?: Record<string, unknown>;
}) {
  const deviceTime = options?.deviceTime ?? 1735000000000;
  const seq = options?.seq ?? 1;
  const factory = new UlidFactory();
  const docId = options?.docId ?? factory.next(deviceTime);
  const payload: Record<string, unknown> = {
    id: docId,
    branchId: BRANCH_ID,
    deviceId: DEVICE_ID,
    deviceSeq: seq,
    deviceTime: new Date(deviceTime).toISOString(),
    businessDay: "20241224",
    invoiceNo: `D1-20241224-${String(seq).padStart(6, "0")}`,
    totalPiastres: 12500,
    ...(options?.payloadOverrides ?? {}),
  };
  const hash = computePayloadHash(payload);
  return {
    seq,
    collection: options?.collection ?? "sales",
    docType: "sale",
    docId,
    payload,
    hash,
    prevHash: options?.prevHash ?? "",
    deviceTime,
    hashVersion: HASH_VERSION,
  };
}

describe("syncPushLogic pure unit tests (TAS2-32)", () => {
  describe("extractDeviceClaims", () => {
    it("accepts valid device custom claims", () => {
      const claims = extractDeviceClaims({
        uid: `device_${DEVICE_ID}`,
        token: {
          role: "device",
          cid: COMPANY_ID,
          did: DEVICE_ID,
          bid: BRANCH_ID,
          pv: 1,
        },
      });
      expect(claims).toEqual({
        uid: `device_${DEVICE_ID}`,
        companyId: COMPANY_ID,
        deviceId: DEVICE_ID,
        branchId: BRANCH_ID,
        permissionsVersion: 1,
      });
    });

    it("rejects missing auth, non-device roles, malformed claims, and UID mismatch", () => {
      expect(() => extractDeviceClaims(undefined)).toThrow(/Authentication/);
      expect(() =>
        extractDeviceClaims({
          uid: "staff_1",
          token: { role: "owner", cid: COMPANY_ID, pv: 1 },
        })
      ).toThrow(/activated POS devices/);
      expect(() =>
        extractDeviceClaims({
          uid: `device_${DEVICE_ID}`,
          token: {
            role: "device",
            cid: "bad-ulid",
            did: DEVICE_ID,
            bid: BRANCH_ID,
            pv: 1,
          },
        })
      ).toThrow(/malformed/);
      expect(() =>
        extractDeviceClaims({
          uid: "device_wrong",
          token: {
            role: "device",
            cid: COMPANY_ID,
            did: DEVICE_ID,
            bid: BRANCH_ID,
            pv: 1,
          },
        })
      ).toThrow(/UID does not match/);
    });
  });

  describe("parseSyncPushBatch", () => {
    it("accepts ordered batches up to 20 docs and optional deviceNowMs", () => {
      const docs = Array.from({ length: MAX_SYNC_PUSH_BATCH_SIZE }, (_, i) =>
        makeValidDoc({ seq: i + 1 })
      );
      const parsed = parseSyncPushBatch({ docs, deviceNowMs: 1735000000123 });
      expect(parsed.docs).toHaveLength(MAX_SYNC_PUSH_BATCH_SIZE);
      expect(parsed.deviceNowMs).toBe(1735000000123);
    });

    it("rejects non-object, empty, >20, out-of-order, or invalid deviceNowMs batches", () => {
      expect(() => parseSyncPushBatch(null)).toThrow(/object/);
      expect(() => parseSyncPushBatch({ docs: "bad" })).toThrow(/array/);
      expect(() => parseSyncPushBatch({ docs: [] })).toThrow(/at least 1/);
      const tooMany = Array.from(
        { length: MAX_SYNC_PUSH_BATCH_SIZE + 1 },
        (_, i) => makeValidDoc({ seq: i + 1 })
      );
      expect(() => parseSyncPushBatch({ docs: tooMany })).toThrow(/maximum of 20/);
      expect(() =>
        parseSyncPushBatch({ docs: [makeValidDoc({ seq: 1 })], deviceNowMs: -5 })
      ).toThrow(/deviceNowMs/);
      expect(() => parseSyncPushBatch({ docs: ["not-an-obj"] })).toThrow(/object/);
      expect(() => parseSyncPushBatch({ docs: [{ seq: 0 }] })).toThrow(/positive integer/);
      expect(() =>
        parseSyncPushBatch({
          docs: [makeValidDoc({ seq: 2 }), makeValidDoc({ seq: 2 })],
        })
      ).toThrow(/strictly ordered/);
      expect(() =>
        parseSyncPushBatch({
          docs: [makeValidDoc({ seq: 5 }), makeValidDoc({ seq: 3 })],
        })
      ).toThrow(/strictly ordered/);
    });
  });

  describe("validateSyncPushItem", () => {
    const baseCtx = {
      deviceId: DEVICE_ID,
      branchId: BRANCH_ID,
      enabledModules: ALL_MODULES,
    };

    it("accepts valid single-branch, transfer, and optional-branch documents", () => {
      const sale = makeValidDoc({ seq: 1, collection: "sales" });
      const saleRes = validateSyncPushItem(sale, baseCtx);
      expect(saleRes.ok).toBe(true);
      if (saleRes.ok) {
        expect(saleRes.item.printedNumber).toBe("D1-20241224-000001");
        expect(saleRes.item.resolvedBranchId).toBe(BRANCH_ID);
      }

      const transfer = makeValidDoc({
        seq: 2,
        collection: "stockTransfers",
        payloadOverrides: {
          branchId: undefined,
          fromBranchId: OTHER_BRANCH_ID,
          toBranchId: BRANCH_ID,
          transferNo: "TR-0001",
        },
      });
      const transferRes = validateSyncPushItem(transfer, baseCtx);
      expect(transferRes.ok).toBe(true);
      if (transferRes.ok) {
        expect(transferRes.item.printedNumber).toBe("TR-0001");
      }

      const customer = makeValidDoc({
        seq: 3,
        collection: "customers",
        payloadOverrides: {
          branchId: undefined,
          name: "عميل نقدي",
        },
      });
      const custRes = validateSyncPushItem(customer, baseCtx);
      expect(custRes.ok).toBe(true);
      if (custRes.ok) {
        expect(custRes.item.resolvedBranchId).toBeNull();
      }
    });

    it("rejects disallowed collections, disabled modules, bad ULID, floats, hash mismatch, and spoofing", () => {
      const doc = makeValidDoc({ seq: 1 });

      expect(validateSyncPushItem(null, baseCtx)).toEqual({
        ok: false,
        seq: 0,
        reason: "invalid_item_object",
      });
      expect(validateSyncPushItem({ seq: -1 }, baseCtx)).toEqual({
        ok: false,
        seq: 0,
        reason: "invalid_seq",
      });
      expect(validateSyncPushItem({ ...doc, collection: "" }, baseCtx)).toEqual({
        ok: false,
        seq: 1,
        reason: "invalid_collection",
      });
      expect(
        validateSyncPushItem({ ...doc, collection: "stockLevels" }, baseCtx)
      ).toEqual({
        ok: false,
        seq: 1,
        reason: "disallowed_collection:stockLevels",
      });
      expect(
        validateSyncPushItem(doc, {
          ...baseCtx,
          enabledModules: new Set<ModuleId>(["core", "sync_admin"]),
        })
      ).toEqual({
        ok: false,
        seq: 1,
        reason: "module_disabled:pos",
      });
      expect(validateSyncPushItem({ ...doc, docId: "not-a-ulid" }, baseCtx)).toEqual({
        ok: false,
        seq: 1,
        reason: "invalid_doc_id",
      });
      expect(
        validateSyncPushItem({ ...doc, hashVersion: "hash_v2" }, baseCtx)
      ).toEqual({
        ok: false,
        seq: 1,
        reason: "unsupported_hash_version",
      });
      expect(validateSyncPushItem({ ...doc, hash: "abc" }, baseCtx)).toEqual({
        ok: false,
        seq: 1,
        reason: "invalid_hash_format",
      });
      expect(validateSyncPushItem({ ...doc, prevHash: "not-hex" }, baseCtx)).toEqual({
        ok: false,
        seq: 1,
        reason: "invalid_prev_hash",
      });
      expect(validateSyncPushItem({ ...doc, deviceTime: 0 }, baseCtx)).toEqual({
        ok: false,
        seq: 1,
        reason: "invalid_device_time",
      });
      expect(validateSyncPushItem({ ...doc, payload: "bad" }, baseCtx)).toEqual({
        ok: false,
        seq: 1,
        reason: "invalid_payload_body",
      });

      // Hash mismatch
      expect(
        validateSyncPushItem({ ...doc, hash: "0".repeat(64) }, baseCtx)
      ).toEqual({
        ok: false,
        seq: 1,
        reason: "hash_mismatch",
      });

      // Non-integer float inside payload rejected by canonicalJson
      expect(
        validateSyncPushItem(
          {
            ...doc,
            payload: { ...doc.payload, totalPiastres: 12.5 },
          },
          baseCtx
        )
      ).toEqual({
        ok: false,
        seq: 1,
        reason: "invalid_payload_canonical_json",
      });

      // Spoofing checks (branch, device, seq, id, slash in printed number)
      const wrongBranch = makeValidDoc({
        seq: 2,
        payloadOverrides: { branchId: OTHER_BRANCH_ID },
      });
      expect(validateSyncPushItem(wrongBranch, baseCtx)).toEqual({
        ok: false,
        seq: 2,
        reason: "payload_branch_mismatch",
      });

      const wrongTransferBranch = makeValidDoc({
        seq: 3,
        collection: "stockTransfers",
        payloadOverrides: {
          branchId: undefined,
          fromBranchId: OTHER_BRANCH_ID,
          toBranchId: OTHER_BRANCH_ID,
        },
      });
      expect(validateSyncPushItem(wrongTransferBranch, baseCtx)).toEqual({
        ok: false,
        seq: 3,
        reason: "payload_branch_mismatch",
      });

      const wrongOptionalBranch = makeValidDoc({
        seq: 4,
        collection: "vouchers",
        payloadOverrides: { branchId: OTHER_BRANCH_ID },
      });
      expect(validateSyncPushItem(wrongOptionalBranch, baseCtx)).toEqual({
        ok: false,
        seq: 4,
        reason: "payload_branch_mismatch",
      });

      const wrongDevice = makeValidDoc({
        seq: 5,
        payloadOverrides: { deviceId: "01J0000000DEV1CE0000000099" },
      });
      expect(validateSyncPushItem(wrongDevice, baseCtx)).toEqual({
        ok: false,
        seq: 5,
        reason: "payload_device_id_mismatch",
      });

      const wrongSeq = makeValidDoc({
        seq: 6,
        payloadOverrides: { deviceSeq: 99 },
      });
      expect(validateSyncPushItem(wrongSeq, baseCtx)).toEqual({
        ok: false,
        seq: 6,
        reason: "payload_device_seq_mismatch",
      });

      const wrongId = makeValidDoc({
        seq: 7,
        payloadOverrides: { id: "01J00000000000000000000999" },
      });
      expect(validateSyncPushItem(wrongId, baseCtx)).toEqual({
        ok: false,
        seq: 7,
        reason: "payload_doc_id_mismatch",
      });

      const slashInvoice = makeValidDoc({
        seq: 8,
        payloadOverrides: { invoiceNo: "D1/2024/01" },
      });
      expect(validateSyncPushItem(slashInvoice, baseCtx)).toEqual({
        ok: false,
        seq: 8,
        reason: "invalid_printed_number",
      });
    });
  });

  describe("computeDocumentFlags", () => {
    const factory = new UlidFactory();

    it("returns empty flags for a clean active-device sale", () => {
      const nowMs = 1735000000000;
      const flags = computeDocumentFlags({
        docId: factory.next(nowMs),
        deviceTimeMs: nowMs,
        serverNowMs: nowMs + 1000,
        deviceRevokedAtMs: null,
        duplicateNumber: false,
        payload: { items: [{ unitPrice: 1500, unitCost: 1000 }] },
      });
      expect(flags).toEqual([]);
    });

    it("flags clock_skew (>5m wall clock or ULID drift), device_revoked, duplicate_number, and price_below_cost", () => {
      const baseMs = 1735000000000;
      const flags = computeDocumentFlags({
        docId: factory.next(baseMs),
        deviceTimeMs: baseMs,
        serverNowMs: baseMs + CLOCK_SKEW_THRESHOLD_MS + 1,
        deviceRevokedAtMs: baseMs - 1000,
        duplicateNumber: true,
        payload: { lines: [{ unitPrice: 900, unitCost: 1000 }] },
      });
      expect(flags).toEqual([
        "clock_skew",
        "device_revoked",
        "duplicate_number",
        "price_below_cost",
      ]);

      // ULID timestamp vs deviceTime skew > 5 min even when serverNow == deviceTime
      const ulidSkewFlags = computeDocumentFlags({
        docId: new UlidFactory().next(baseMs - CLOCK_SKEW_THRESHOLD_MS - 5000),
        deviceTimeMs: baseMs,
        serverNowMs: baseMs,
        deviceRevokedAtMs: baseMs + 5000, // pre-revocation: NOT flagged
        duplicateNumber: false,
        payload: {},
      });
      expect(ulidSkewFlags).toEqual(["clock_skew"]);

      // Backdated deviceTime (< revokedAt) cannot hide a post-revocation ULID
      const backdatedPostRevoke = computeDocumentFlags({
        docId: new UlidFactory().next(baseMs + 10_000),
        deviceTimeMs: baseMs - 60_000,
        serverNowMs: baseMs + 10_000,
        deviceRevokedAtMs: baseMs,
        duplicateNumber: false,
        payload: {},
      });
      expect(backdatedPostRevoke).toContain("device_revoked");
    });
  });

  describe("classifyFirestoreTransactionError", () => {
    it("marks transient Firestore/gRPC errors retryable and permanent write errors non-retryable", () => {
      expect(classifyFirestoreTransactionError({ code: 10 })).toEqual({
        retryable: true,
        httpsCode: "aborted",
        reason: "aborted",
      });
      expect(classifyFirestoreTransactionError({ code: "UNAVAILABLE" })).toEqual({
        retryable: true,
        httpsCode: "unavailable",
        reason: "unavailable",
      });
      expect(classifyFirestoreTransactionError({ code: 4 })).toEqual({
        retryable: true,
        httpsCode: "deadline-exceeded",
        reason: "deadline_exceeded",
      });
      expect(
        classifyFirestoreTransactionError({ code: "resource-exhausted" })
      ).toEqual({
        retryable: true,
        httpsCode: "resource-exhausted",
        reason: "resource_exhausted",
      });
      expect(classifyFirestoreTransactionError({ code: 1 })).toEqual({
        retryable: true,
        httpsCode: "cancelled",
        reason: "cancelled",
      });

      expect(classifyFirestoreTransactionError({ code: 3 })).toEqual({
        retryable: false,
        reason: "write_error:invalid_argument",
      });
      expect(
        classifyFirestoreTransactionError({ code: "failed-precondition" })
      ).toEqual({
        retryable: false,
        reason: "write_error:failed_precondition",
      });
      expect(
        classifyFirestoreTransactionError(
          new Error("Cannot convert an array value in an array value")
        )
      ).toEqual({
        retryable: false,
        reason: "write_error:invalid_document",
      });
    });
  });

  describe("evaluateDeviceSyncProgress", () => {
    it("advances lastAckedSeq monotonically, avoids false gaps on failed/conflict seqs, and catches real gaps/chain breaks", () => {
      const h1 = "a".repeat(64);
      const h2 = "b".repeat(64);
      const h4 = "d".repeat(64);

      const clean = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 0,
        previousLastChainHash: "",
        serverNowMs: 1000000,
        deviceNowMs: 999000,
        receivedDocs: [
          { seq: 1, hash: h1, prevHash: "", status: "created" },
          { seq: 2, hash: h2, prevHash: h1, status: "created" },
        ],
      });
      expect(clean).toEqual({
        nextLastAckedSeq: 2,
        nextLastChainHash: h2,
        clockOffsetMs: 1000,
        clockSkew: false,
        seqGapDetected: false,
        chainBreakDetected: false,
      });

      // Stale retry of seq 1 must never regress lastAckedSeq
      const retry = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 2,
        previousLastChainHash: h2,
        serverNowMs: 1000000 + CLOCK_SKEW_THRESHOLD_MS + 100,
        deviceNowMs: 1000000,
        receivedDocs: [{ seq: 1, hash: h1, prevHash: "", status: "duplicate" }],
      });
      expect(retry.nextLastAckedSeq).toBe(2);
      expect(retry.nextLastChainHash).toBe(h2);
      expect(retry.clockSkew).toBe(true);
      expect(retry.seqGapDetected).toBe(false);
      expect(retry.chainBreakDetected).toBe(false);

      // Failed seq in the middle (seq 2 failed, seq 3 created) -> NO false gap or chain break!
      const failedInMiddle = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 0,
        previousLastChainHash: "",
        serverNowMs: 1000000,
        deviceNowMs: 1000000,
        receivedDocs: [
          { seq: 1, hash: h1, prevHash: "", status: "created" },
          { seq: 2, status: "failed" },
          { seq: 3, hash: "c".repeat(64), prevHash: "e".repeat(64), status: "created" },
        ],
      });
      expect(failedInMiddle.nextLastAckedSeq).toBe(3);
      expect(failedInMiddle.seqGapDetected).toBe(false);
      expect(failedInMiddle.chainBreakDetected).toBe(false);

      // Conflict seq in the middle -> NO false gap or chain break!
      const conflictInMiddle = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 3,
        previousLastChainHash: "c".repeat(64),
        serverNowMs: 1000000,
        deviceNowMs: 1000000,
        receivedDocs: [
          { seq: 4, status: "conflict" },
          { seq: 5, hash: "e".repeat(64), prevHash: "d".repeat(64), status: "created" },
        ],
      });
      expect(conflictInMiddle.nextLastAckedSeq).toBe(5);
      expect(conflictInMiddle.seqGapDetected).toBe(false);
      expect(conflictInMiddle.chainBreakDetected).toBe(false);

      // Cross-batch boundary: batch 1 ends with a failed seq (seq 2),
      // batch 2 starts with valid seq 3 carrying seq 2's hash -> NO false chain break!
      const batch1EndsFailed = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 0,
        previousLastChainHash: "",
        serverNowMs: 1000000,
        deviceNowMs: 1000000,
        receivedDocs: [
          { seq: 1, hash: h1, prevHash: "", status: "created" },
          { seq: 2, status: "failed" },
        ],
      });
      expect(batch1EndsFailed.nextLastAckedSeq).toBe(2);
      expect(batch1EndsFailed.nextLastChainHash).toBe("");
      expect(batch1EndsFailed.seqGapDetected).toBe(false);
      expect(batch1EndsFailed.chainBreakDetected).toBe(false);

      const batch2StartsValid = evaluateDeviceSyncProgress({
        previousLastAckedSeq: batch1EndsFailed.nextLastAckedSeq,
        previousLastChainHash: batch1EndsFailed.nextLastChainHash,
        serverNowMs: 1000000,
        deviceNowMs: 1000000,
        receivedDocs: [
          { seq: 3, hash: "c".repeat(64), prevHash: "9".repeat(64), status: "created" },
        ],
      });
      expect(batch2StartsValid.nextLastAckedSeq).toBe(3);
      expect(batch2StartsValid.nextLastChainHash).toBe("c".repeat(64));
      expect(batch2StartsValid.seqGapDetected).toBe(false);
      expect(batch2StartsValid.chainBreakDetected).toBe(false);

      // True missing sequence gap (2 -> 4)
      const gap = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 2,
        previousLastChainHash: h2,
        serverNowMs: 1000000,
        deviceNowMs: 1000000,
        receivedDocs: [
          { seq: 4, hash: h4, prevHash: "c".repeat(64), status: "created" },
        ],
      });
      expect(gap.nextLastAckedSeq).toBe(4);
      expect(gap.seqGapDetected).toBe(true);

      // Broken hash chain on consecutive accepted seq (2 -> 3 with wrong prevHash)
      const broken = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 2,
        previousLastChainHash: h2,
        serverNowMs: 1000000,
        deviceNowMs: 1000000,
        receivedDocs: [
          { seq: 3, hash: "c".repeat(64), prevHash: "f".repeat(64), status: "created" },
        ],
      });
      expect(broken.chainBreakDetected).toBe(true);

      // First doc (seq 1) with non-empty prevHash flags chain break
      const badGenesis = evaluateDeviceSyncProgress({
        previousLastAckedSeq: 0,
        previousLastChainHash: "",
        serverNowMs: 1000000,
        deviceNowMs: 1000000,
        receivedDocs: [{ seq: 1, hash: h1, prevHash: h2, status: "created" }],
      });
      expect(badGenesis.chainBreakDetected).toBe(true);
    });
  });
});
