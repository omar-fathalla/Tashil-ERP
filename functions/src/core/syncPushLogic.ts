import { HttpsError } from "firebase-functions/v2/https";
import { computePayloadHash, HASH_VERSION } from "./hash";
import type { ModuleId } from "./modules";
import type { BarcodeConflictDetails } from "./productsOffline";
import { extractUlidTimestampMs, isValidUlid } from "./ulid";

/** Maximum number of documents accepted in a single `syncPush` batch (sync-strategy §3). */
export const MAX_SYNC_PUSH_BATCH_SIZE = 20 as const;

/** Wall-clock / ULID drift threshold that raises `clock_skew` (5 minutes, sync-strategy §8.3). */
export const CLOCK_SKEW_THRESHOLD_MS = 5 * 60 * 1000;

const SHA256_HEX_REGEX = /^[0-9a-f]{64}$/;

export type SyncPushBranchMode = "single" | "transfer" | "optional";

export interface SyncPushCollectionSpec {
  readonly module: ModuleId;
  readonly printedNumberField?: string;
  readonly branchMode: SyncPushBranchMode;
}

/**
 * Explicit allow-list of immutable document collections accepted by `syncPush`
 * (`core-schema §1.6`, `§1.7`, `§5.1`, `§7`, `TAS2-112`, `05-sync-engine.md`).
 *
 * Reference collections (except the documented offline `customers` creation
 * exception in `core-schema §4.1` & `§6.2`) and projections (`stockLevels`,
 * `dailySummaries`, `partyBalances`) are deliberately excluded.
 */
export const SYNC_PUSH_COLLECTION_SPECS: Readonly<
  Record<string, SyncPushCollectionSpec>
> = {
  // Core / Sync Admin
  auditLogs: { module: "core", branchMode: "single" },
  // POS
  sales: { module: "pos", printedNumberField: "invoiceNo", branchMode: "single" },
  saleReturns: {
    module: "pos",
    printedNumberField: "returnNo",
    branchMode: "single",
  },
  // Cash drawer & Shifts
  shifts: { module: "cash_shifts", branchMode: "single" },
  shiftCloses: { module: "cash_shifts", branchMode: "single" },
  cashMovements: { module: "cash_shifts", branchMode: "single" },
  // Inventory
  openingBalances: { module: "inventory", branchMode: "single" },
  stockTransfers: {
    module: "inventory",
    printedNumberField: "transferNo",
    branchMode: "transfer",
  },
  transferReceipts: { module: "inventory", branchMode: "transfer" },
  stockCounts: { module: "inventory", branchMode: "single" },
  stockWaste: { module: "inventory", branchMode: "single" },
  // Receiving
  purchases: {
    module: "receiving",
    printedNumberField: "purchaseNo",
    branchMode: "single",
  },
  purchaseVoids: { module: "receiving", branchMode: "single" },
  purchaseReturns: {
    module: "receiving",
    printedNumberField: "returnNo",
    branchMode: "single",
  },
  // Credit
  vouchers: {
    module: "credit",
    printedNumberField: "voucherNo",
    branchMode: "optional",
  },
  // Expenses
  expenses: { module: "expenses", branchMode: "single" },
  // Parties — offline customer_create exception (core-schema §4.1, §6.2)
  customers: { module: "parties", branchMode: "optional" },
  // Products — offline product_create exception (Decision #23, TAS2-116)
  products: { module: "products", branchMode: "optional" },
};

export type SyncPushFlag =
  | "clock_skew"
  | "device_revoked"
  | "duplicate_number"
  | "price_below_cost"
  | "stale_offer_revision"
  | "offer_revision_missing"
  | "offer_outside_window"
  | "offer_inactive_revision";

export type SyncPushItemStatus = "created" | "duplicate" | "conflict" | "failed";

export interface SyncPushItemResult {
  seq: number;
  status: SyncPushItemStatus;
  reason?: string;
  flags?: SyncPushFlag[];
  conflict?: BarcodeConflictDetails;
}

export interface VerifiedDeviceClaims {
  uid: string;
  companyId: string;
  deviceId: string;
  branchId: string;
  permissionsVersion: number;
}

export interface ParsedSyncPushBatch {
  docs: unknown[];
  deviceNowMs?: number;
  remainingPendingCount?: number;
}

export interface ValidatedSyncPushItem {
  seq: number;
  collection: string;
  docType?: string;
  docId: string;
  payload: Record<string, unknown>;
  hash: string;
  prevHash: string;
  deviceTime: number;
  hashVersion: typeof HASH_VERSION;
  spec: SyncPushCollectionSpec;
  printedNumber?: string;
  resolvedBranchId: string | null;
}

export type SyncPushItemValidation =
  | { ok: true; item: ValidatedSyncPushItem }
  | { ok: false; seq: number; reason: string };

/**
 * Extracts and validates Firebase Auth custom claims for a POS device caller
 * (`core-schema §2.7`).
 */
export function extractDeviceClaims(
  authContext: { uid: string; token: Record<string, unknown> } | undefined
): VerifiedDeviceClaims {
  if (!authContext) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const token = authContext.token;
  if (token.role !== "device") {
    throw new HttpsError(
      "permission-denied",
      "Only activated POS devices may call syncPush."
    );
  }

  const companyId = typeof token.cid === "string" ? token.cid : "";
  const deviceId = typeof token.did === "string" ? token.did : "";
  const branchId = typeof token.bid === "string" ? token.bid : "";
  const permissionsVersion =
    typeof token.pv === "number" && Number.isInteger(token.pv) ? token.pv : -1;

  if (
    !isValidUlid(companyId) ||
    !isValidUlid(deviceId) ||
    !isValidUlid(branchId) ||
    permissionsVersion < 1
  ) {
    throw new HttpsError(
      "permission-denied",
      "Device custom claims are missing or malformed."
    );
  }

  if (authContext.uid !== `device_${deviceId}`) {
    throw new HttpsError(
      "permission-denied",
      "Device Auth UID does not match device claim."
    );
  }

  return {
    uid: authContext.uid,
    companyId,
    deviceId,
    branchId,
    permissionsVersion,
  };
}

/**
 * Parses the outer `syncPush` batch envelope.
 *
 * Invalid outer payloads (empty batch, >20 docs, non-array `docs`, or
 * non-increasing `seq` values) fail the whole request with `invalid-argument`.
 * Individual bad documents inside a well-formed batch are validated separately
 * by [validateSyncPushItem] so one bad document never blocks the other 19.
 */
export function parseSyncPushBatch(rawData: unknown): ParsedSyncPushBatch {
  if (!isPlainObject(rawData)) {
    throw new HttpsError("invalid-argument", "syncPush payload must be an object.");
  }

  const docs = rawData.docs;
  if (!Array.isArray(docs)) {
    throw new HttpsError("invalid-argument", "syncPush requires a 'docs' array.");
  }
  if (docs.length === 0) {
    throw new HttpsError(
      "invalid-argument",
      "syncPush 'docs' batch must contain at least 1 document."
    );
  }
  if (docs.length > MAX_SYNC_PUSH_BATCH_SIZE) {
    throw new HttpsError(
      "invalid-argument",
      `syncPush batch exceeds maximum of ${MAX_SYNC_PUSH_BATCH_SIZE} documents.`
    );
  }

  let deviceNowMs: number | undefined;
  if (rawData.deviceNowMs !== undefined && rawData.deviceNowMs !== null) {
    if (
      typeof rawData.deviceNowMs !== "number" ||
      !Number.isSafeInteger(rawData.deviceNowMs) ||
      rawData.deviceNowMs <= 0
    ) {
      throw new HttpsError(
        "invalid-argument",
        "syncPush 'deviceNowMs' must be a positive integer epoch ms."
      );
    }
    deviceNowMs = rawData.deviceNowMs;
  }

  let remainingPendingCount: number | undefined;
  if (
    rawData.remainingPendingCount !== undefined &&
    rawData.remainingPendingCount !== null
  ) {
    if (
      typeof rawData.remainingPendingCount !== "number" ||
      !Number.isSafeInteger(rawData.remainingPendingCount) ||
      rawData.remainingPendingCount < 0
    ) {
      throw new HttpsError(
        "invalid-argument",
        "syncPush 'remainingPendingCount' must be a non-negative integer."
      );
    }
    remainingPendingCount = rawData.remainingPendingCount;
  }

  let lastSeq = 0;
  for (let i = 0; i < docs.length; i++) {
    const rawItem = docs[i];
    if (!isPlainObject(rawItem)) {
      throw new HttpsError(
        "invalid-argument",
        `syncPush docs[${i}] must be an object.`
      );
    }
    const seq = rawItem.seq;
    if (typeof seq !== "number" || !Number.isSafeInteger(seq) || seq <= 0) {
      throw new HttpsError(
        "invalid-argument",
        `syncPush docs[${i}].seq must be a positive integer.`
      );
    }
    if (seq <= lastSeq) {
      throw new HttpsError(
        "invalid-argument",
        `syncPush docs must be strictly ordered by ascending seq (got ${seq} after ${lastSeq}).`
      );
    }
    lastSeq = seq;
  }

  return { docs, deviceNowMs, remainingPendingCount };
}

/**
 * Validates a single item inside a `syncPush` batch without rejecting sibling
 * documents. Returns `{ ok: false, seq, reason }` for permanent client/data
 * errors so the server returns `{ seq, status: "failed", reason }` for that
 * item while processing the remaining batch items normally.
 */
export function validateSyncPushItem(
  rawItem: unknown,
  context: {
    deviceId: string;
    branchId: string;
    enabledModules: ReadonlySet<ModuleId>;
  }
): SyncPushItemValidation {
  if (!isPlainObject(rawItem)) {
    return { ok: false, seq: 0, reason: "invalid_item_object" };
  }

  const seq = rawItem.seq;
  if (typeof seq !== "number" || !Number.isSafeInteger(seq) || seq <= 0) {
    return { ok: false, seq: 0, reason: "invalid_seq" };
  }

  const collection = rawItem.collection;
  if (typeof collection !== "string" || collection.trim().length === 0) {
    return { ok: false, seq, reason: "invalid_collection" };
  }

  const spec = SYNC_PUSH_COLLECTION_SPECS[collection];
  if (!spec) {
    return { ok: false, seq, reason: `disallowed_collection:${collection}` };
  }

  if (!context.enabledModules.has(spec.module)) {
    return { ok: false, seq, reason: `module_disabled:${spec.module}` };
  }

  const docId = rawItem.docId;
  if (typeof docId !== "string" || !isValidUlid(docId)) {
    return { ok: false, seq, reason: "invalid_doc_id" };
  }

  const hashVersion = rawItem.hashVersion ?? HASH_VERSION;
  if (hashVersion !== HASH_VERSION) {
    return { ok: false, seq, reason: "unsupported_hash_version" };
  }

  const hash = rawItem.hash;
  if (typeof hash !== "string" || !SHA256_HEX_REGEX.test(hash)) {
    return { ok: false, seq, reason: "invalid_hash_format" };
  }

  const prevHash = rawItem.prevHash;
  if (
    typeof prevHash !== "string" ||
    (prevHash !== "" && !SHA256_HEX_REGEX.test(prevHash))
  ) {
    return { ok: false, seq, reason: "invalid_prev_hash" };
  }

  const deviceTime = rawItem.deviceTime;
  if (
    typeof deviceTime !== "number" ||
    !Number.isSafeInteger(deviceTime) ||
    deviceTime <= 0
  ) {
    return { ok: false, seq, reason: "invalid_device_time" };
  }

  const payload = rawItem.payload;
  if (!isPlainObject(payload)) {
    return { ok: false, seq, reason: "invalid_payload_body" };
  }

  if (payload.id !== undefined && payload.id !== docId) {
    return { ok: false, seq, reason: "payload_doc_id_mismatch" };
  }
  if (payload.deviceId !== undefined && payload.deviceId !== context.deviceId) {
    return { ok: false, seq, reason: "payload_device_id_mismatch" };
  }
  if (payload.deviceSeq !== undefined && payload.deviceSeq !== seq) {
    return { ok: false, seq, reason: "payload_device_seq_mismatch" };
  }

  // Enforce branch scope against the device's authenticated branch claim.
  let resolvedBranchId: string | null = context.branchId;
  if (spec.branchMode === "single") {
    if (
      payload.branchId !== undefined &&
      payload.branchId !== null &&
      payload.branchId !== context.branchId
    ) {
      return { ok: false, seq, reason: "payload_branch_mismatch" };
    }
    resolvedBranchId = context.branchId;
  } else if (spec.branchMode === "transfer") {
    const fromBranchId =
      typeof payload.fromBranchId === "string" ? payload.fromBranchId : null;
    const toBranchId =
      typeof payload.toBranchId === "string" ? payload.toBranchId : null;
    if (
      (fromBranchId !== null || toBranchId !== null) &&
      fromBranchId !== context.branchId &&
      toBranchId !== context.branchId
    ) {
      return { ok: false, seq, reason: "payload_branch_mismatch" };
    }
    resolvedBranchId = context.branchId;
  } else {
    // Optional branch scope (e.g. vouchers, offline customer_create)
    if (payload.branchId === undefined || payload.branchId === null) {
      resolvedBranchId = null;
    } else if (payload.branchId === context.branchId) {
      resolvedBranchId = context.branchId;
    } else {
      return { ok: false, seq, reason: "payload_branch_mismatch" };
    }
  }

  // Verify canonical JSON (integers only, sorted keys) and SHA-256 hash.
  let computedHash: string;
  try {
    computedHash = computePayloadHash(payload);
  } catch {
    return { ok: false, seq, reason: "invalid_payload_canonical_json" };
  }

  if (computedHash !== hash) {
    return { ok: false, seq, reason: "hash_mismatch" };
  }

  let printedNumber: string | undefined;
  if (spec.printedNumberField) {
    const rawNumber = payload[spec.printedNumberField];
    if (typeof rawNumber === "string") {
      const trimmed = rawNumber.trim();
      if (trimmed.length > 0 && !trimmed.includes("/")) {
        printedNumber = trimmed;
      } else if (trimmed.length > 0) {
        return { ok: false, seq, reason: "invalid_printed_number" };
      }
    }
  }

  const docType =
    typeof rawItem.docType === "string" && rawItem.docType.trim().length > 0
      ? rawItem.docType.trim()
      : undefined;

  return {
    ok: true,
    item: {
      seq,
      collection,
      docType,
      docId,
      payload,
      hash,
      prevHash,
      deviceTime,
      hashVersion: HASH_VERSION,
      spec,
      printedNumber,
      resolvedBranchId,
    },
  };
}

/**
 * Computes non-blocking server audit flags attached to newly stored documents
 * (`sync-strategy §3.1`, `§3.2`, `§8.3`, `§10.6(6-7)`).
 */
export function computeDocumentFlags(options: {
  docId: string;
  deviceTimeMs: number;
  serverNowMs: number;
  deviceRevokedAtMs: number | null;
  duplicateNumber: boolean;
  payload: Record<string, unknown>;
}): SyncPushFlag[] {
  const flags = new Set<SyncPushFlag>();
  const ulidMs = isValidUlid(options.docId)
    ? extractUlidTimestampMs(options.docId)
    : null;

  if (Math.abs(options.serverNowMs - options.deviceTimeMs) > CLOCK_SKEW_THRESHOLD_MS) {
    flags.add("clock_skew");
  } else if (
    ulidMs !== null &&
    Math.abs(ulidMs - options.deviceTimeMs) > CLOCK_SKEW_THRESHOLD_MS
  ) {
    flags.add("clock_skew");
  }

  // Compare max(deviceTimeMs, ulidMs) against revokedAt so a backdated wall
  // clock cannot disguise a post-revocation sale (`sync-strategy §3.2`).
  const effectiveDocTimeMs =
    ulidMs !== null
      ? Math.max(options.deviceTimeMs, ulidMs)
      : options.deviceTimeMs;
  if (
    options.deviceRevokedAtMs !== null &&
    effectiveDocTimeMs >= options.deviceRevokedAtMs
  ) {
    flags.add("device_revoked");
  }

  if (options.duplicateNumber) {
    flags.add("duplicate_number");
  }

  if (hasLinePriceBelowCost(options.payload)) {
    flags.add("price_below_cost");
  }

  return Array.from(flags).sort();
}

function hasLinePriceBelowCost(payload: Record<string, unknown>): boolean {
  const candidateArrays = [payload.items, payload.lines];
  for (const list of candidateArrays) {
    if (!Array.isArray(list)) continue;
    for (const rawLine of list) {
      if (!isPlainObject(rawLine)) continue;
      const unitPrice = rawLine.unitPrice;
      const unitCost = rawLine.unitCost;
      if (
        typeof unitPrice === "number" &&
        typeof unitCost === "number" &&
        Number.isSafeInteger(unitPrice) &&
        Number.isSafeInteger(unitCost)
      ) {
        // `unitPrice` is per sale unit, while `unitCost` is per base unit
        // (`core-schema §5.1`). Scale via `unitFactorMilli` (default 1000) so
        // carton/pack sales compare accurately without precision loss.
        const rawFactor = rawLine.unitFactorMilli;
        const factorMilli =
          typeof rawFactor === "number" &&
          Number.isSafeInteger(rawFactor) &&
          rawFactor > 0
            ? rawFactor
            : 1000;
        if (BigInt(unitPrice) * 1000n < BigInt(unitCost) * BigInt(factorMilli)) {
          return true;
        }
      }
    }
  }
  return false;
}

export type RetryableHttpsCode =
  | "aborted"
  | "unavailable"
  | "deadline-exceeded"
  | "resource-exhausted"
  | "cancelled";

export type FirestoreTxErrorClassification =
  | { retryable: true; httpsCode: RetryableHttpsCode; reason: string }
  | { retryable: false; reason: string };

/**
 * Classifies errors thrown by a per-document Firestore transaction inside
 * `syncPush` (`sync-strategy §11.3`):
 * - Retryable transient Firestore/gRPC errors (`ABORTED`, `UNAVAILABLE`,
 *   `DEADLINE_EXCEEDED`, `RESOURCE_EXHAUSTED`, `CANCELLED`) rethrow so the
 *   device retries the batch with exponential backoff.
 * - Permanent write/serialization errors (e.g. `INVALID_ARGUMENT`, nested
 *   arrays, reserved `__field__` names, oversized docs > 1 MiB,
 *   `FAILED_PRECONDITION`) fail ONLY that document so sibling docs in the
 *   batch still succeed and the queue is never blocked forever.
 */
export function classifyFirestoreTransactionError(
  error: unknown
): FirestoreTxErrorClassification {
  const rawCode =
    typeof error === "object" && error !== null && "code" in error
      ? (error as { code?: unknown }).code
      : undefined;

  if (rawCode === 10 || normalizeErrorCode(rawCode) === "aborted") {
    return { retryable: true, httpsCode: "aborted", reason: "aborted" };
  }
  if (rawCode === 14 || normalizeErrorCode(rawCode) === "unavailable") {
    return { retryable: true, httpsCode: "unavailable", reason: "unavailable" };
  }
  if (
    rawCode === 4 ||
    normalizeErrorCode(rawCode) === "deadline-exceeded" ||
    normalizeErrorCode(rawCode) === "deadline_exceeded"
  ) {
    return {
      retryable: true,
      httpsCode: "deadline-exceeded",
      reason: "deadline_exceeded",
    };
  }
  if (
    rawCode === 8 ||
    normalizeErrorCode(rawCode) === "resource-exhausted" ||
    normalizeErrorCode(rawCode) === "resource_exhausted"
  ) {
    return {
      retryable: true,
      httpsCode: "resource-exhausted",
      reason: "resource_exhausted",
    };
  }
  if (rawCode === 1 || normalizeErrorCode(rawCode) === "cancelled") {
    return { retryable: true, httpsCode: "cancelled", reason: "cancelled" };
  }

  const label =
    rawCode === 3 || normalizeErrorCode(rawCode) === "invalid-argument"
      ? "invalid_argument"
      : rawCode === 9 || normalizeErrorCode(rawCode) === "failed-precondition"
        ? "failed_precondition"
        : typeof rawCode === "string" && rawCode.trim().length > 0
          ? normalizeErrorCode(rawCode)
          : typeof rawCode === "number"
            ? String(rawCode)
            : "invalid_document";

  return {
    retryable: false,
    reason: `write_error:${label}`,
  };
}

function normalizeErrorCode(code: unknown): string {
  return typeof code === "string"
    ? code.trim().toLowerCase().replace(/\s+/g, "_")
    : "";
}

export interface ReceivedSyncDocProgress {
  seq: number;
  status: SyncPushItemStatus;
  hash?: string;
  prevHash?: string;
}

export interface DeviceSyncProgressInput {
  previousLastAckedSeq: number;
  previousLastChainHash: string;
  serverNowMs: number;
  deviceNowMs: number;
  receivedDocs: ReadonlyArray<ReceivedSyncDocProgress>;
}

export interface DeviceSyncProgressResult {
  nextLastAckedSeq: number;
  nextLastChainHash: string;
  clockOffsetMs: number;
  clockSkew: boolean;
  seqGapDetected: boolean;
  chainBreakDetected: boolean;
}

/**
 * Computes the monotonic `devices/{did}` sync state update plus tamper-evident
 * sequence-gap / hash-chain checks (`sync-strategy §8.3`, `§10.6(4-5)`).
 *
 * Accepts EVERY seq the server received in this batch (`created`, `duplicate`,
 * `conflict`, `failed`) so a rejected or conflicting seq never triggers a
 * false `sync.seq_gap` or `sync.chain_break` alert on subsequent valid rows.
 */
export function evaluateDeviceSyncProgress(
  input: DeviceSyncProgressInput
): DeviceSyncProgressResult {
  const clockOffsetMs = input.serverNowMs - input.deviceNowMs;
  const clockSkew = Math.abs(clockOffsetMs) > CLOCK_SKEW_THRESHOLD_MS;

  let trackedSeq = input.previousLastAckedSeq;
  let trackedHash = input.previousLastChainHash;
  let previousWasAccepted = true;
  let seqGapDetected = false;
  let chainBreakDetected = false;

  for (const doc of input.receivedDocs) {
    if (doc.seq <= trackedSeq) {
      // Idempotent retry of an already-processed seq; never regress tracked state.
      continue;
    }

    const isAccepted = doc.status === "created" || doc.status === "duplicate";

    if (doc.seq > trackedSeq + 1) {
      seqGapDetected = true;
    } else if (doc.seq === trackedSeq + 1 && isAccepted && previousWasAccepted) {
      if (trackedSeq === 0) {
        if ((doc.prevHash ?? "") !== "") {
          chainBreakDetected = true;
        }
      } else if (trackedHash !== "" && doc.prevHash !== trackedHash) {
        chainBreakDetected = true;
      }
    }

    trackedSeq = doc.seq;
    if (isAccepted) {
      if (typeof doc.hash === "string" && doc.hash.length > 0) {
        trackedHash = doc.hash;
      }
      previousWasAccepted = true;
    } else {
      // A failed or conflicting seq was still received by the server (no gap),
      // but its hash was not accepted onto the ledger chain. Clear trackedHash
      // so the first accepted doc of the *next* batch is not falsely flagged
      // as a chain break against the earlier pre-failure hash.
      trackedHash = "";
      previousWasAccepted = false;
    }
  }

  return {
    nextLastAckedSeq: trackedSeq,
    nextLastChainHash: trackedHash,
    clockOffsetMs,
    clockSkew,
    seqGapDetected,
    chainBreakDetected,
  };
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return false;
  }
  const proto = Object.getPrototypeOf(value) as unknown;
  return proto === Object.prototype || proto === null;
}
