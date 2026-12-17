import {
  FieldValue,
  Timestamp,
  type DocumentReference,
  type Firestore,
} from "firebase-admin/firestore";
import { isValidUlid } from "../core/ulid";
import {
  applyDailyProductSaleLineDelta,
  buildDailyProductSaleDocPayload,
  deriveDailyProductSalesDeltaForDocument,
  parseDailyProductSaleDoc,
  type DailyProductSaleAccumulator,
  type DerivedDailyProductSalesDelta,
} from "./dailyProductSales";
import {
  applyDailySummaryDelta,
  buildDailySummaryDocPayload,
  deriveDailySummaryDeltaForDocument,
  formatCairoBusinessDay,
  parseDailySummaryDoc,
  type DailySummaryAccumulator,
  type DerivedDailySummaryDelta,
} from "./dailySummary";
import {
  DEFAULT_MAX_EVENT_AGE_MS,
  DEFAULT_MAX_PROJECTION_RETRIES,
  formatProjectionError,
  isPermanentProjectionError,
  PermanentProjectionError,
} from "./errorClassification";
import {
  buildNegativeStockAlertId,
  buildStockLevelId,
  computeWeightedAverageCost,
  deriveMovementsForDocument,
  derivePartyLedgerEntriesForDocument,
  isProjectedCollection,
  listProjectedCollections,
  type DerivedPartyLedgerEntry,
  type DerivedStockMovement,
} from "./registry";

/** Maximum contiguous documents applied inside a single Firestore transaction. */
export const MAX_CHAIN_DOCS_PER_TX = 10 as const;

/** Maximum sequential missing-seq recoveries per device in one sweeper tick. */
export const MAX_SWEEP_STEPS_PER_DEVICE = 20 as const;

/**
 * Safety bound on the `pending` map stored on `devices/{did}/projection/state`
 * so a pathological gap can never approach Firestore's 1 MiB document limit
 * (`docs/decisions.md` #21).
 */
export const MAX_PENDING_PER_DEVICE = 200 as const;

/** Default age threshold (10 min, sync-strategy §12.4(2)) before sweeper acts. */
export const DEFAULT_STUCK_PENDING_MS = 10 * 60 * 1000;

export interface PendingSeqEntry {
  readonly collection: string;
  readonly docId: string;
  readonly queuedAtMs: number;
}

export interface ProjectionStateDoc {
  readonly appliedSeq: number;
  readonly pending: Record<string, PendingSeqEntry>;
  readonly pendingSeqs: number[];
  readonly skippedSeqs: number[];
  readonly oldestPendingAtMs: number | null;
}

export interface ProjectDocumentInput {
  readonly companyId: string;
  readonly collection: string;
  readonly docId: string;
  readonly data: Record<string, unknown>;
  readonly nowMs?: number;
  /**
   * When `true` (used by the sweeper when retrying a previously skipped
   * `projectionFailures` doc after a code fix), applies the document even if
   * `deviceSeq <= appliedSeq`, relying on deterministic
   * `stockMovements/{SOURCE}_{docId}_{lineNo}` idempotency and removing the
   * seq from `skippedSeqs`.
   */
  readonly bypassAppliedSeqCheck?: boolean;
}

export interface ProjectDocumentResult {
  readonly outcome:
    | "ignored_collection"
    | "already_applied"
    | "queued_pending"
    | "applied";
  readonly appliedSeq: number;
  readonly appliedDocCount: number;
  readonly writtenMovementCount: number;
  readonly skippedExistingMovementCount: number;
  readonly alertsTriggered: number;
  readonly pendingFailuresRecorded: number;
}

export interface HandleEventOptions {
  readonly eventTimeMs?: number;
  readonly nowMs?: number;
  readonly maxRetries?: number;
  readonly maxEventAgeMs?: number;
}

export interface HandleEventOutcome {
  readonly status: "ok" | "recorded_failure";
  readonly result?: ProjectDocumentResult;
  readonly failureId?: string;
}

export interface SweeperOptions {
  /** Restrict sweeping to one company (useful in emulator tests). */
  readonly companyId?: string;
  readonly nowMs?: number;
  readonly stuckThresholdMs?: number;
  readonly maxFailuresPerCompany?: number;
}

export interface SweeperSummary {
  readonly companiesScanned: number;
  readonly pendingRecovered: number;
  readonly deadLetterGapsSkipped: number;
  readonly failuresRetried: number;
  readonly failuresResolved: number;
  readonly gapAlertsRecorded: number;
  readonly deviceErrorsRecorded: number;
}

export interface RebuildResult {
  readonly replayedDocs: number;
  readonly appliedDocs: number;
  readonly movementCount: number;
  readonly stockLevelCount: number;
  readonly deadLetterGapsSkipped: number;
}

interface ParsedEnvelope {
  readonly deviceId: string;
  readonly deviceSeq: number;
  readonly occurredAtMs: number;
  readonly businessDay: string;
  readonly branchId: string | null;
}

interface ValidatedDocToApply {
  readonly collection: string;
  readonly docId: string;
  readonly data: Record<string, unknown>;
  readonly envelope: ParsedEnvelope;
  readonly movements: DerivedStockMovement[];
  readonly partyLedgerEntries: DerivedPartyLedgerEntry[];
  readonly dailySummaryDelta: DerivedDailySummaryDelta | null;
  readonly dailyProductSalesDelta: DerivedDailyProductSalesDelta | null;
}

interface BadPendingDocInfo {
  readonly collection: string;
  readonly docId: string;
  readonly deviceId: string;
  readonly deviceSeq: number;
  readonly branchId: string | null;
  readonly errorMessage: string;
}

interface StockLevelAccumulator {
  readonly branchId: string;
  readonly productId: string;
  quantityMilli: number;
  lastSeqByDevice: Record<string, number>;
  lastSaleAtMs: number | null;
  revision: number;
  wasOversold: boolean;
  triggeredByDocId: string;
  triggeredByDeviceId: string;
  triggeredByDeviceSeq: number;
}

function parseDeviceEnvelope(
  data: Record<string, unknown>,
  collection: string,
  docId: string
): ParsedEnvelope {
  const deviceId = typeof data.deviceId === "string" ? data.deviceId : "";
  if (!isValidUlid(deviceId)) {
    throw new PermanentProjectionError(
      `Document ${collection}/${docId} has invalid deviceId "${deviceId}".`
    );
  }

  const deviceSeq = data.deviceSeq;
  if (
    typeof deviceSeq !== "number" ||
    !Number.isSafeInteger(deviceSeq) ||
    deviceSeq < 1
  ) {
    throw new PermanentProjectionError(
      `Document ${collection}/${docId} has invalid deviceSeq "${String(deviceSeq)}".`
    );
  }

  let occurredAtMs: number;
  if (
    typeof data.deviceTimeMs === "number" &&
    Number.isSafeInteger(data.deviceTimeMs)
  ) {
    occurredAtMs = data.deviceTimeMs;
  } else if (data.deviceTime instanceof Timestamp) {
    occurredAtMs = data.deviceTime.toMillis();
  } else if (
    typeof data.deviceTime === "number" &&
    Number.isSafeInteger(data.deviceTime)
  ) {
    occurredAtMs = data.deviceTime;
  } else if (typeof data.deviceTime === "string") {
    const parsed = Date.parse(data.deviceTime);
    if (!Number.isFinite(parsed)) {
      throw new PermanentProjectionError(
        `Document ${collection}/${docId} has unparseable deviceTime "${data.deviceTime}".`
      );
    }
    occurredAtMs = Math.trunc(parsed);
  } else {
    throw new PermanentProjectionError(
      `Document ${collection}/${docId} is missing a valid deviceTime.`
    );
  }

  const businessDay =
    typeof data.businessDay === "string" && /^\d{8}$/.test(data.businessDay)
      ? data.businessDay
      : formatCairoBusinessDay(occurredAtMs);

  const branchId =
    typeof data.branchId === "string" && data.branchId.length > 0
      ? data.branchId
      : typeof data.fromBranchId === "string" && data.fromBranchId.length > 0
        ? data.fromBranchId
        : null;

  return {
    deviceId,
    deviceSeq,
    occurredAtMs,
    businessDay,
    branchId,
  };
}

function parseProjectionState(
  raw: Record<string, unknown> | undefined
): ProjectionStateDoc {
  if (!raw) {
    return {
      appliedSeq: 0,
      pending: {},
      pendingSeqs: [],
      skippedSeqs: [],
      oldestPendingAtMs: null,
    };
  }
  const appliedSeq =
    typeof raw.appliedSeq === "number" && Number.isSafeInteger(raw.appliedSeq)
      ? raw.appliedSeq
      : 0;

  const pending: Record<string, PendingSeqEntry> = {};
  const rawPending = raw.pending;
  if (
    typeof rawPending === "object" &&
    rawPending !== null &&
    !Array.isArray(rawPending)
  ) {
    for (const [k, v] of Object.entries(rawPending as Record<string, unknown>)) {
      if (typeof v === "object" && v !== null && !Array.isArray(v)) {
        const entry = v as Record<string, unknown>;
        if (
          typeof entry.collection === "string" &&
          typeof entry.docId === "string"
        ) {
          pending[k] = {
            collection: entry.collection,
            docId: entry.docId,
            queuedAtMs:
              typeof entry.queuedAtMs === "number" &&
              Number.isSafeInteger(entry.queuedAtMs)
                ? entry.queuedAtMs
                : 0,
          };
        }
      }
    }
  }

  const skippedSeqs: number[] = [];
  if (Array.isArray(raw.skippedSeqs)) {
    for (const s of raw.skippedSeqs) {
      if (typeof s === "number" && Number.isSafeInteger(s) && s >= 1) {
        skippedSeqs.push(s);
      }
    }
  }

  return normalizeProjectionState(appliedSeq, pending, skippedSeqs);
}

function normalizeProjectionState(
  appliedSeq: number,
  pending: Record<string, PendingSeqEntry>,
  skippedSeqs: Iterable<number>
): ProjectionStateDoc {
  const cleaned: Record<string, PendingSeqEntry> = {};
  const seqs: number[] = [];
  let oldestMs: number | null = null;

  for (const [k, entry] of Object.entries(pending)) {
    const seq = Number(k);
    if (!Number.isSafeInteger(seq) || seq <= appliedSeq) {
      continue;
    }
    cleaned[String(seq)] = entry;
    seqs.push(seq);
    if (
      entry.queuedAtMs > 0 &&
      (oldestMs === null || entry.queuedAtMs < oldestMs)
    ) {
      oldestMs = entry.queuedAtMs;
    }
  }

  seqs.sort((a, b) => a - b);
  const uniqueSkipped = [...new Set(skippedSeqs)]
    .filter((s) => Number.isSafeInteger(s) && s >= 1)
    .sort((a, b) => a - b);

  return {
    appliedSeq,
    pending: cleaned,
    pendingSeqs: seqs,
    skippedSeqs: uniqueSkipped,
    oldestPendingAtMs: oldestMs,
  };
}

function writeProjectionState(
  tx: FirebaseFirestore.Transaction,
  stateRef: DocumentReference,
  companyId: string,
  deviceId: string,
  state: ProjectionStateDoc
): void {
  tx.set(stateRef, {
    companyId,
    deviceId,
    appliedSeq: state.appliedSeq,
    pending: state.pending,
    pendingSeqs: state.pendingSeqs,
    skippedSeqs: state.skippedSeqs,
    oldestPendingAt:
      state.oldestPendingAtMs !== null
        ? Timestamp.fromMillis(state.oldestPendingAtMs)
        : null,
    updatedAt: FieldValue.serverTimestamp(),
  });
}

function projectionStateRef(
  db: Firestore,
  companyId: string,
  deviceId: string
): DocumentReference {
  return db.doc(`companies/${companyId}/devices/${deviceId}/projection/state`);
}

function projectionFailureId(collection: string, docId: string): string {
  return `${collection}_${docId}`;
}

async function recordPermanentFailureDoc(
  db: Firestore,
  params: {
    companyId: string;
    collection: string;
    docId: string;
    deviceId: string | null;
    deviceSeq: number | null;
    branchId: string | null;
    errorMessage: string;
  }
): Promise<string> {
  const failureId = projectionFailureId(params.collection, params.docId);
  const failureRef = db.doc(
    `companies/${params.companyId}/projectionFailures/${failureId}`
  );
  const existingSnap = await failureRef.get();
  const payload: Record<string, unknown> = {
    id: failureId,
    companyId: params.companyId,
    collection: params.collection,
    docId: params.docId,
    deviceId: params.deviceId,
    deviceSeq: params.deviceSeq,
    branchId: params.branchId,
    errorKind: "permanent",
    errorMessage: params.errorMessage,
    status: "failed",
    attempts: FieldValue.increment(1),
    lastFailedAt: FieldValue.serverTimestamp(),
    resolvedAt: null,
  };
  if (!existingSnap.exists) {
    payload.firstFailedAt = FieldValue.serverTimestamp();
  }
  await failureRef.set(payload, { merge: true });
  return failureId;
}

/**
 * Advances `devices/{did}/projection/state` past a permanently failed sequence
 * number (`failedSeq`) while recording it in `skippedSeqs` so later sales from
 * the same till never stall (`docs/decisions.md` #21).
 */
async function skipPermanentSeqInState(
  db: Firestore,
  params: {
    companyId: string;
    deviceId: string;
    failedSeq: number;
  }
): Promise<boolean> {
  const { companyId, deviceId, failedSeq } = params;
  const stateRef = projectionStateRef(db, companyId, deviceId);

  return db.runTransaction<boolean>(async (tx) => {
    const snap = await tx.get(stateRef);
    const state = parseProjectionState(
      snap.exists ? (snap.data() as Record<string, unknown>) : undefined
    );

    const skippedSet = new Set<number>(state.skippedSeqs);
    skippedSet.add(failedSeq);
    const remainingPending = { ...state.pending };
    delete remainingPending[String(failedSeq)];

    let nextAppliedSeq = state.appliedSeq;
    // Advance past `failedSeq` (and any immediately following already-skipped seqs).
    while (skippedSet.has(nextAppliedSeq + 1)) {
      nextAppliedSeq += 1;
      delete remainingPending[String(nextAppliedSeq)];
    }

    const nextState = normalizeProjectionState(
      nextAppliedSeq,
      remainingPending,
      skippedSet
    );
    writeProjectionState(tx, stateRef, companyId, deviceId, nextState);
    return Boolean(
      nextState.pending[String(nextState.appliedSeq + 1)] ||
        skippedSet.has(nextState.appliedSeq + 1)
    );
  });
}

/**
 * Core per-device in-order projection engine (`sync-strategy §11.4`, `§12.5`,
 * `docs/decisions.md` #21).
 *
 * Guarantees:
 * - Strictly ordered by `deviceSeq` per device via `devices/{did}/projection/state`.
 * - Idempotent via `appliedSeq` AND deterministic `stockMovements/{SOURCE}_{id}_{line}`.
 * - Maintains `stockLevels/{branchId}_{productId}` (`quantityMilli`,
 *   `lastSeqByDevice`, `oversold`, `flags`, `revision`, `updatedAt`).
 * - Writes `stockAlerts/{branchId}_{productId}_negative` whenever stock goes negative.
 * - Isolates malformed pending successors: commits the valid prefix first,
 *   records `projectionFailures` under the bad doc's OWN ID, advances past it
 *   via `skippedSeqs`, and continues draining valid successors.
 */
export async function projectDeviceDocumentCore(
  db: Firestore,
  input: ProjectDocumentInput
): Promise<ProjectDocumentResult> {
  const { companyId, collection, docId, data } = input;
  // Online-created hybrid reference docs (`customers`, `products` via
  // `upsertMaster`) have no device outbox sequence (`deviceId`/`deviceSeq`)
  // and must be ignored without creating spurious projection failures;
  // offline-created ones pushed via `syncPush` carry `deviceId` + `deviceSeq`
  // and run the no-op mapper so per-device `appliedSeq` never stalls.
  const isOnlineHybridReference =
    (collection === "customers" || collection === "products") &&
    data.deviceId === undefined &&
    data.deviceSeq === undefined;
  if (!isProjectedCollection(collection) || isOnlineHybridReference) {
    return {
      outcome: "ignored_collection",
      appliedSeq: 0,
      appliedDocCount: 0,
      writtenMovementCount: 0,
      skippedExistingMovementCount: 0,
      alertsTriggered: 0,
      pendingFailuresRecorded: 0,
    };
  }

  if (!isValidUlid(companyId) || !isValidUlid(docId)) {
    throw new PermanentProjectionError(
      `Invalid companyId (${companyId}) or docId (${docId}) ULID.`
    );
  }

  const nowMs = input.nowMs ?? Date.now();
  // Validate the arriving document BEFORE entering the transaction so any
  // permanent error on the arriving doc is always attributed to it alone.
  const envelope = parseDeviceEnvelope(data, collection, docId);
  const initialCtx = {
    companyId,
    collection,
    docId,
    deviceId: envelope.deviceId,
    deviceSeq: envelope.deviceSeq,
    occurredAtMs: envelope.occurredAtMs,
    businessDay: envelope.businessDay,
    data,
  };
  const initialMovements = deriveMovementsForDocument(initialCtx);
  const initialPartyEntries = derivePartyLedgerEntriesForDocument(initialCtx);
  const initialDailySummaryDelta =
    deriveDailySummaryDeltaForDocument(initialCtx);
  const initialDailyProductSalesDelta =
    deriveDailyProductSalesDeltaForDocument(initialCtx);

  const stateRef = projectionStateRef(db, companyId, envelope.deviceId);
  const validatedInitial: ValidatedDocToApply = {
    collection,
    docId,
    data,
    envelope,
    movements: initialMovements,
    partyLedgerEntries: initialPartyEntries,
    dailySummaryDelta: initialDailySummaryDelta,
    dailyProductSalesDelta: initialDailyProductSalesDelta,
  };

  let totalAppliedDocs = 0;
  let totalWrittenMovements = 0;
  let totalSkippedMovements = 0;
  let totalAlertsTriggered = 0;
  let totalPendingFailures = 0;
  let finalAppliedSeq = 0;

  const firstPass = await runSingleOrderedPass(db, {
    companyId,
    deviceId: envelope.deviceId,
    stateRef,
    initialDoc: validatedInitial,
    bypassAppliedSeqCheck: input.bypassAppliedSeqCheck === true,
    nowMs,
  });

  if (firstPass.pendingOverflowAlert) {
    const overflowId = `${envelope.deviceId}_pending_overflow`;
    await db
      .doc(`companies/${companyId}/projectionFailures/${overflowId}`)
      .set(
        {
          id: overflowId,
          companyId,
          collection: "devices",
          docId: envelope.deviceId,
          deviceId: envelope.deviceId,
          deviceSeq: envelope.deviceSeq,
          errorKind: "pending_overflow",
          errorMessage: `Pending queue for device ${envelope.deviceId} reached cap (${MAX_PENDING_PER_DEVICE}).`,
          status: "alert",
          lastFailedAt: FieldValue.serverTimestamp(),
          resolvedAt: null,
        },
        { merge: true }
      );
  }

  if (
    firstPass.outcome === "already_applied" ||
    firstPass.outcome === "queued_pending"
  ) {
    return {
      outcome: firstPass.outcome,
      appliedSeq: firstPass.appliedSeq,
      appliedDocCount: 0,
      writtenMovementCount: 0,
      skippedExistingMovementCount: 0,
      alertsTriggered: 0,
      pendingFailuresRecorded: 0,
    };
  }

  totalAppliedDocs += firstPass.appliedDocCount;
  totalWrittenMovements += firstPass.writtenMovementCount;
  totalSkippedMovements += firstPass.skippedExistingMovementCount;
  totalAlertsTriggered += firstPass.alertsTriggered;
  finalAppliedSeq = firstPass.appliedSeq;

  let badPending = firstPass.badPendingDoc;
  let shouldContinueDrain =
    firstPass.hasMoreContiguousPending || badPending !== null;

  // Handle any bad pending successor under ITS OWN docId, advance past it into
  // `skippedSeqs`, and drain all remaining valid contiguous pending successors.
  while (shouldContinueDrain) {
    if (badPending !== null) {
      await recordPermanentFailureDoc(db, {
        companyId,
        collection: badPending.collection,
        docId: badPending.docId,
        deviceId: badPending.deviceId,
        deviceSeq: badPending.deviceSeq,
        branchId: badPending.branchId,
        errorMessage: badPending.errorMessage,
      });
      totalPendingFailures++;
      await skipPermanentSeqInState(db, {
        companyId,
        deviceId: badPending.deviceId,
        failedSeq: badPending.deviceSeq,
      });
      finalAppliedSeq = Math.max(finalAppliedSeq, badPending.deviceSeq);
      badPending = null;
    }

    const drainPass = await runSingleOrderedPass(db, {
      companyId,
      deviceId: envelope.deviceId,
      stateRef,
      initialDoc: null,
      bypassAppliedSeqCheck: false,
      nowMs,
    });
    totalAppliedDocs += drainPass.appliedDocCount;
    totalWrittenMovements += drainPass.writtenMovementCount;
    totalSkippedMovements += drainPass.skippedExistingMovementCount;
    totalAlertsTriggered += drainPass.alertsTriggered;
    finalAppliedSeq = Math.max(finalAppliedSeq, drainPass.appliedSeq);
    badPending = drainPass.badPendingDoc;
    shouldContinueDrain =
      drainPass.hasMoreContiguousPending || badPending !== null;
    if (drainPass.appliedDocCount === 0 && badPending === null) {
      break;
    }
  }

  return {
    outcome: "applied",
    appliedSeq: finalAppliedSeq,
    appliedDocCount: totalAppliedDocs,
    writtenMovementCount: totalWrittenMovements,
    skippedExistingMovementCount: totalSkippedMovements,
    alertsTriggered: totalAlertsTriggered,
    pendingFailuresRecorded: totalPendingFailures,
  };
}

interface PassResult {
  readonly outcome: "already_applied" | "queued_pending" | "applied";
  readonly appliedSeq: number;
  readonly appliedDocCount: number;
  readonly writtenMovementCount: number;
  readonly skippedExistingMovementCount: number;
  readonly alertsTriggered: number;
  readonly hasMoreContiguousPending: boolean;
  readonly badPendingDoc: BadPendingDocInfo | null;
  readonly pendingOverflowAlert: boolean;
}

async function runSingleOrderedPass(
  db: Firestore,
  params: {
    companyId: string;
    deviceId: string;
    stateRef: DocumentReference;
    initialDoc: ValidatedDocToApply | null;
    bypassAppliedSeqCheck: boolean;
    nowMs: number;
  }
): Promise<PassResult> {
  const {
    companyId,
    deviceId,
    stateRef,
    initialDoc,
    bypassAppliedSeqCheck,
    nowMs,
  } = params;

  return db.runTransaction<PassResult>(async (tx) => {
    const stateSnap = await tx.get(stateRef);
    const state = parseProjectionState(
      stateSnap.exists ? (stateSnap.data() as Record<string, unknown>) : undefined
    );

    const docsToApply: ValidatedDocToApply[] = [];
    const remainingPending: Record<string, PendingSeqEntry> = { ...state.pending };
    const skippedSet = new Set<number>(state.skippedSeqs);
    let cursorSeq = state.appliedSeq;
    let badPendingDoc: BadPendingDocInfo | null = null;

    if (initialDoc !== null) {
      const seq = initialDoc.envelope.deviceSeq;

      if (bypassAppliedSeqCheck && seq <= state.appliedSeq) {
        // Re-applying a previously skipped/failed seq after a code fix:
        // deterministic stockMovements IDs guarantee idempotency, and we clear
        // `seq` from `skippedSeqs` while preserving `appliedSeq`.
        docsToApply.push(initialDoc);
        skippedSet.delete(seq);
        delete remainingPending[String(seq)];
      } else if (seq <= state.appliedSeq) {
        return {
          outcome: "already_applied",
          appliedSeq: state.appliedSeq,
          appliedDocCount: 0,
          writtenMovementCount: 0,
          skippedExistingMovementCount: 0,
          alertsTriggered: 0,
          hasMoreContiguousPending: false,
          badPendingDoc: null,
          pendingOverflowAlert: false,
        };
      } else if (seq > state.appliedSeq + 1) {
        const alreadyQueued = Boolean(remainingPending[String(seq)]);
        if (
          !alreadyQueued &&
          Object.keys(remainingPending).length >= MAX_PENDING_PER_DEVICE
        ) {
          return {
            outcome: "queued_pending",
            appliedSeq: state.appliedSeq,
            appliedDocCount: 0,
            writtenMovementCount: 0,
            skippedExistingMovementCount: 0,
            alertsTriggered: 0,
            hasMoreContiguousPending: false,
            badPendingDoc: null,
            pendingOverflowAlert: true,
          };
        }
        if (!alreadyQueued) {
          remainingPending[String(seq)] = {
            collection: initialDoc.collection,
            docId: initialDoc.docId,
            queuedAtMs: nowMs,
          };
        }
        const nextState = normalizeProjectionState(
          state.appliedSeq,
          remainingPending,
          skippedSet
        );
        writeProjectionState(tx, stateRef, companyId, deviceId, nextState);
        return {
          outcome: "queued_pending",
          appliedSeq: state.appliedSeq,
          appliedDocCount: 0,
          writtenMovementCount: 0,
          skippedExistingMovementCount: 0,
          alertsTriggered: 0,
          hasMoreContiguousPending: false,
          badPendingDoc: null,
          pendingOverflowAlert: false,
        };
      } else {
        docsToApply.push(initialDoc);
        skippedSet.delete(seq);
        delete remainingPending[String(seq)];
        cursorSeq = seq;
      }
    }

    // Collect contiguous pending successors one by one. If a pending successor
    // fails validation permanently, stop BEFORE it so the valid prefix commits
    // cleanly and the failure is recorded under the bad pending doc's own ID.
    if (!bypassAppliedSeqCheck || cursorSeq === state.appliedSeq) {
      while (docsToApply.length < MAX_CHAIN_DOCS_PER_TX) {
        // Advance past any already-skipped seqs (e.g. out-of-order permanent
        // failures recorded before `cursorSeq` arrived).
        while (skippedSet.has(cursorSeq + 1)) {
          cursorSeq += 1;
          delete remainingPending[String(cursorSeq)];
        }

        const nextSeq = cursorSeq + 1;
        const nextSeqKey = String(nextSeq);
        const pendingEntry = remainingPending[nextSeqKey];
        if (!pendingEntry) break;

        const pendingRef = db.doc(
          `companies/${companyId}/${pendingEntry.collection}/${pendingEntry.docId}`
        );
        const pendingSnap = await tx.get(pendingRef);
        if (!pendingSnap.exists) {
          break;
        }
        const pendingData = pendingSnap.data() as Record<string, unknown>;
        try {
          const pendingEnvelope = parseDeviceEnvelope(
            pendingData,
            pendingEntry.collection,
            pendingEntry.docId
          );
          const pendingCtx = {
            companyId,
            collection: pendingEntry.collection,
            docId: pendingEntry.docId,
            deviceId: pendingEnvelope.deviceId,
            deviceSeq: pendingEnvelope.deviceSeq,
            occurredAtMs: pendingEnvelope.occurredAtMs,
            businessDay: pendingEnvelope.businessDay,
            data: pendingData,
          };
          const pendingMovements = deriveMovementsForDocument(pendingCtx);
          const pendingPartyEntries =
            derivePartyLedgerEntriesForDocument(pendingCtx);
          const pendingDailySummaryDelta =
            deriveDailySummaryDeltaForDocument(pendingCtx);
          const pendingDailyProductSalesDelta =
            deriveDailyProductSalesDeltaForDocument(pendingCtx);
          docsToApply.push({
            collection: pendingEntry.collection,
            docId: pendingEntry.docId,
            data: pendingData,
            envelope: pendingEnvelope,
            movements: pendingMovements,
            partyLedgerEntries: pendingPartyEntries,
            dailySummaryDelta: pendingDailySummaryDelta,
            dailyProductSalesDelta: pendingDailyProductSalesDelta,
          });
          delete remainingPending[nextSeqKey];
          cursorSeq = nextSeq;
        } catch (err) {
          if (isPermanentProjectionError(err)) {
            badPendingDoc = {
              collection: pendingEntry.collection,
              docId: pendingEntry.docId,
              deviceId,
              deviceSeq: nextSeq,
              branchId:
                typeof pendingData.branchId === "string"
                  ? pendingData.branchId
                  : null,
              errorMessage: formatProjectionError(err),
            };
            break;
          }
          throw err;
        }
      }
    }

    if (docsToApply.length === 0) {
      return {
        outcome: "already_applied",
        appliedSeq: state.appliedSeq,
        appliedDocCount: 0,
        writtenMovementCount: 0,
        skippedExistingMovementCount: 0,
        alertsTriggered: 0,
        hasMoreContiguousPending: false,
        badPendingDoc,
        pendingOverflowAlert: false,
      };
    }

    const allMovements: DerivedStockMovement[] = [];
    const allPartyEntries: DerivedPartyLedgerEntry[] = [];
    const allDailySummaryDeltas: DerivedDailySummaryDelta[] = [];
    const allDailyProductSalesDeltas: DerivedDailyProductSalesDelta[] = [];
    for (const item of docsToApply) {
      allMovements.push(...item.movements);
      allPartyEntries.push(...item.partyLedgerEntries);
      if (item.dailySummaryDelta !== null) {
        allDailySummaryDeltas.push(item.dailySummaryDelta);
      }
      if (item.dailyProductSalesDelta !== null) {
        allDailyProductSalesDeltas.push(item.dailyProductSalesDelta);
      }
    }

    // Phase 1 (READS ONLY): read all products, existing movements, stockLevels,
    // negative alerts, party accountEntries / partyBalances, and (only for
    // PURCHASE/OPENING cost updates) company-wide stockLevels BEFORE any write.
    const productIds = [...new Set(allMovements.map((m) => m.productId))];
    const productRefs = new Map<string, DocumentReference>();
    for (const productId of productIds) {
      productRefs.set(
        productId,
        db.doc(`companies/${companyId}/products/${productId}`)
      );
    }

    const movementRefs = new Map<string, DocumentReference>();
    for (const m of allMovements) {
      movementRefs.set(
        m.movementId,
        db.doc(`companies/${companyId}/stockMovements/${m.movementId}`)
      );
    }

    const stockLevelKeys = [
      ...new Set(
        allMovements.map((m) => buildStockLevelId(m.branchId, m.productId))
      ),
    ];
    const stockLevelRefs = new Map<string, DocumentReference>();
    const alertRefs = new Map<string, DocumentReference>();
    for (const m of allMovements) {
      const levelId = buildStockLevelId(m.branchId, m.productId);
      if (!stockLevelRefs.has(levelId)) {
        stockLevelRefs.set(
          levelId,
          db.doc(`companies/${companyId}/stockLevels/${levelId}`)
        );
        alertRefs.set(
          levelId,
          db.doc(
            `companies/${companyId}/stockAlerts/${buildNegativeStockAlertId(
              m.branchId,
              m.productId
            )}`
          )
        );
      }
    }

    const accountEntryRefs = new Map<string, DocumentReference>();
    const partyBalanceMeta = new Map<
      string,
      { partyType: "supplier" | "customer"; partyId: string }
    >();
    const partyBalanceRefs = new Map<string, DocumentReference>();
    for (const entry of allPartyEntries) {
      accountEntryRefs.set(
        entry.entryId,
        db.doc(`companies/${companyId}/accountEntries/${entry.entryId}`)
      );
      if (!partyBalanceRefs.has(entry.partyBalanceId)) {
        partyBalanceRefs.set(
          entry.partyBalanceId,
          db.doc(`companies/${companyId}/partyBalances/${entry.partyBalanceId}`)
        );
        partyBalanceMeta.set(entry.partyBalanceId, {
          partyType: entry.partyType,
          partyId: entry.partyId,
        });
      }
    }
    const partyBalanceKeys = [...partyBalanceRefs.keys()];

    const dailySummaryMeta = new Map<
      string,
      { branchId: string; businessDay: string }
    >();
    const dailySummaryRefs = new Map<string, DocumentReference>();
    const dailySummaryAppliedRefs = new Map<string, DocumentReference>();
    for (const delta of allDailySummaryDeltas) {
      if (!dailySummaryRefs.has(delta.summaryId)) {
        dailySummaryRefs.set(
          delta.summaryId,
          db.doc(`companies/${companyId}/dailySummaries/${delta.summaryId}`)
        );
        dailySummaryMeta.set(delta.summaryId, {
          branchId: delta.branchId,
          businessDay: delta.businessDay,
        });
      }
      const appliedKey = `${delta.summaryId}/${delta.appliedDocId}`;
      if (!dailySummaryAppliedRefs.has(appliedKey)) {
        dailySummaryAppliedRefs.set(
          appliedKey,
          db.doc(
            `companies/${companyId}/dailySummaries/${delta.summaryId}/appliedDocs/${delta.appliedDocId}`
          )
        );
      }
    }
    const dailySummaryKeys = [...dailySummaryRefs.keys()];
    const dailySummaryAppliedKeys = [...dailySummaryAppliedRefs.keys()];

    const dailyProductSaleMeta = new Map<
      string,
      {
        branchId: string;
        businessDay: string;
        productId: string;
        productName: string;
      }
    >();
    const dailyProductSaleRefs = new Map<string, DocumentReference>();
    for (const prodDelta of allDailyProductSalesDeltas) {
      for (const line of prodDelta.lines) {
        if (!dailyProductSaleRefs.has(line.docKey)) {
          dailyProductSaleRefs.set(
            line.docKey,
            db.doc(`companies/${companyId}/dailyProductSales/${line.docKey}`)
          );
          dailyProductSaleMeta.set(line.docKey, {
            branchId: prodDelta.branchId,
            businessDay: prodDelta.businessDay,
            productId: line.productId,
            productName: line.productName,
          });
        }
      }
    }
    const dailyProductSaleKeys = [...dailyProductSaleRefs.keys()];

    const costUpdateProductIds = [
      ...new Set(
        allMovements.filter((m) => m.updatesWeightedCost).map((m) => m.productId)
      ),
    ];

    const [
      productSnaps,
      movementSnaps,
      stockLevelSnaps,
      alertSnaps,
      costBranchStockSnaps,
      accountEntrySnaps,
      partyBalanceSnaps,
      dailySummarySnaps,
      dailySummaryAppliedSnaps,
      dailyProductSaleSnaps,
    ] = await Promise.all([
      Promise.all(productIds.map((id) => tx.get(productRefs.get(id)!))),
      Promise.all(allMovements.map((m) => tx.get(movementRefs.get(m.movementId)!))),
      Promise.all(stockLevelKeys.map((k) => tx.get(stockLevelRefs.get(k)!))),
      Promise.all(stockLevelKeys.map((k) => tx.get(alertRefs.get(k)!))),
      Promise.all(
        costUpdateProductIds.map((pid) =>
          tx.get(
            db
              .collection(`companies/${companyId}/stockLevels`)
              .where("productId", "==", pid)
          )
        )
      ),
      Promise.all(
        allPartyEntries.map((e) => tx.get(accountEntryRefs.get(e.entryId)!))
      ),
      Promise.all(
        partyBalanceKeys.map((k) => tx.get(partyBalanceRefs.get(k)!))
      ),
      Promise.all(
        dailySummaryKeys.map((k) => tx.get(dailySummaryRefs.get(k)!))
      ),
      Promise.all(
        dailySummaryAppliedKeys.map((k) =>
          tx.get(dailySummaryAppliedRefs.get(k)!)
        )
      ),
      Promise.all(
        dailyProductSaleKeys.map((k) => tx.get(dailyProductSaleRefs.get(k)!))
      ),
    ]);

    const dailyProductSaleAccumulators = new Map<
      string,
      DailyProductSaleAccumulator
    >();
    dailyProductSaleKeys.forEach((key, idx) => {
      const snap = dailyProductSaleSnaps[idx]!;
      const meta = dailyProductSaleMeta.get(key)!;
      dailyProductSaleAccumulators.set(
        key,
        parseDailyProductSaleDoc(
          key,
          meta.branchId,
          meta.businessDay,
          meta.productId,
          meta.productName,
          snap.exists ? (snap.data() as Record<string, unknown>) : undefined
        )
      );
    });

    const existingDailySummaryAppliedKeys = new Set<string>();
    dailySummaryAppliedKeys.forEach((key, idx) => {
      if (dailySummaryAppliedSnaps[idx]!.exists) {
        existingDailySummaryAppliedKeys.add(key);
      }
    });

    const dailySummaryAccumulators = new Map<string, DailySummaryAccumulator>();
    dailySummaryKeys.forEach((key, idx) => {
      const snap = dailySummarySnaps[idx]!;
      const meta = dailySummaryMeta.get(key)!;
      dailySummaryAccumulators.set(
        key,
        parseDailySummaryDoc(
          key,
          meta.branchId,
          meta.businessDay,
          snap.exists ? (snap.data() as Record<string, unknown>) : undefined
        )
      );
    });

    const existingAccountEntryIds = new Set<string>();
    allPartyEntries.forEach((e, idx) => {
      if (accountEntrySnaps[idx]!.exists) {
        existingAccountEntryIds.add(e.entryId);
      }
    });

    const partyBalanceAccumulators = new Map<
      string,
      {
        partyType: "supplier" | "customer";
        partyId: string;
        balance: number;
        lastSeqByDevice: Record<string, number>;
        revision: number;
      }
    >();
    partyBalanceKeys.forEach((key, idx) => {
      const snap = partyBalanceSnaps[idx]!;
      const meta = partyBalanceMeta.get(key)!;
      if (!snap.exists) {
        partyBalanceAccumulators.set(key, {
          partyType: meta.partyType,
          partyId: meta.partyId,
          balance: 0,
          lastSeqByDevice: {},
          revision: 0,
        });
        return;
      }
      const pData = snap.data() as Record<string, unknown>;
      const seqMap: Record<string, number> = {};
      if (
        typeof pData.lastSeqByDevice === "object" &&
        pData.lastSeqByDevice !== null &&
        !Array.isArray(pData.lastSeqByDevice)
      ) {
        for (const [did, rawSeq] of Object.entries(
          pData.lastSeqByDevice as Record<string, unknown>
        )) {
          if (typeof rawSeq === "number" && Number.isSafeInteger(rawSeq)) {
            seqMap[did] = rawSeq;
          }
        }
      }
      partyBalanceAccumulators.set(key, {
        partyType: meta.partyType,
        partyId: meta.partyId,
        balance:
          typeof pData.balance === "number" && Number.isSafeInteger(pData.balance)
            ? pData.balance
            : 0,
        lastSeqByDevice: seqMap,
        revision:
          typeof pData.revision === "number" &&
          Number.isSafeInteger(pData.revision)
            ? pData.revision
            : 0,
      });
    });

    const otherBranchesQtyByProduct = new Map<string, number>();
    costUpdateProductIds.forEach((pid, idx) => {
      let otherQty = 0;
      for (const doc of costBranchStockSnaps[idx]!.docs) {
        if (stockLevelRefs.has(doc.id)) continue;
        const rawQty = doc.data().quantityMilli;
        if (typeof rawQty === "number" && Number.isSafeInteger(rawQty)) {
          otherQty += rawQty;
        }
      }
      otherBranchesQtyByProduct.set(pid, otherQty);
    });

    const productState = new Map<
      string,
      { exists: boolean; trackStock: boolean; costPrice: number; revision: number }
    >();
    productIds.forEach((id, idx) => {
      const snap = productSnaps[idx]!;
      if (!snap.exists) {
        productState.set(id, {
          exists: false,
          trackStock: true,
          costPrice: 0,
          revision: 0,
        });
        return;
      }
      const pData = snap.data() as Record<string, unknown>;
      productState.set(id, {
        exists: true,
        trackStock: pData.trackStock !== false,
        costPrice:
          typeof pData.costPrice === "number" && Number.isSafeInteger(pData.costPrice)
            ? pData.costPrice
            : 0,
        revision:
          typeof pData.revision === "number" && Number.isSafeInteger(pData.revision)
            ? pData.revision
            : 1,
      });
    });

    const existingMovementIds = new Set<string>();
    allMovements.forEach((m, idx) => {
      if (movementSnaps[idx]!.exists) {
        existingMovementIds.add(m.movementId);
      }
    });

    const accumulators = new Map<string, StockLevelAccumulator>();
    const existingAlertSet = new Set<string>();
    stockLevelKeys.forEach((key, idx) => {
      const snap = stockLevelSnaps[idx]!;
      const alertSnap = alertSnaps[idx]!;
      if (alertSnap.exists) {
        existingAlertSet.add(key);
      }
      const [branchId, ...rest] = key.split("_");
      const productId = rest.join("_");
      if (!snap.exists) {
        accumulators.set(key, {
          branchId: branchId!,
          productId,
          quantityMilli: 0,
          lastSeqByDevice: {},
          lastSaleAtMs: null,
          revision: 0,
          wasOversold: false,
          triggeredByDocId: "",
          triggeredByDeviceId: "",
          triggeredByDeviceSeq: 0,
        });
        return;
      }
      const sData = snap.data() as Record<string, unknown>;
      const seqMap: Record<string, number> = {};
      if (
        typeof sData.lastSeqByDevice === "object" &&
        sData.lastSeqByDevice !== null &&
        !Array.isArray(sData.lastSeqByDevice)
      ) {
        for (const [did, rawSeq] of Object.entries(
          sData.lastSeqByDevice as Record<string, unknown>
        )) {
          if (typeof rawSeq === "number" && Number.isSafeInteger(rawSeq)) {
            seqMap[did] = rawSeq;
          }
        }
      }
      let existingLastSaleAtMs: number | null = null;
      if (sData.lastSaleAt instanceof Timestamp) {
        existingLastSaleAtMs = sData.lastSaleAt.toMillis();
      } else if (
        typeof sData.lastSaleAt === "number" &&
        Number.isSafeInteger(sData.lastSaleAt) &&
        sData.lastSaleAt > 0
      ) {
        existingLastSaleAtMs = sData.lastSaleAt;
      }
      accumulators.set(key, {
        branchId:
          typeof sData.branchId === "string" ? sData.branchId : branchId!,
        productId:
          typeof sData.productId === "string" ? sData.productId : productId,
        quantityMilli:
          typeof sData.quantityMilli === "number" &&
          Number.isSafeInteger(sData.quantityMilli)
            ? sData.quantityMilli
            : 0,
        lastSeqByDevice: seqMap,
        lastSaleAtMs: existingLastSaleAtMs,
        revision:
          typeof sData.revision === "number" && Number.isSafeInteger(sData.revision)
            ? sData.revision
            : 0,
        wasOversold: sData.oversold === true,
        triggeredByDocId: "",
        triggeredByDeviceId: "",
        triggeredByDeviceSeq: 0,
      });
    });

    // Phase 2 (COMPUTE + WRITES): create movements, update stockLevels & alerts.
    const touchedLevels = new Set<string>();
    const updatedProductCosts = new Map<string, number>();
    let writtenMovementCount = 0;
    let skippedExistingMovementCount = 0;

    for (const m of allMovements) {
      const pInfo = productState.get(m.productId)!;
      if (!pInfo.trackStock) {
        continue;
      }

      if (existingMovementIds.has(m.movementId)) {
        skippedExistingMovementCount++;
        continue;
      }
      existingMovementIds.add(m.movementId);

      const levelKey = buildStockLevelId(m.branchId, m.productId);
      const acc = accumulators.get(levelKey)!;

      // Resolve unitCost: PURCHASE lines with an explicit `unitCost` (including
      // 0 for bonus/free lines validated by `syncPush`) keep that exact value,
      // while omitted-cost legacy/imported PURCHASE lines and SALE/WASTE/OPENING
      // lines with unitCost 0 fall back to `pInfo.costPrice` so omitted costs
      // never drag weighted average cost toward 0.
      const hasExplicitPurchaseCost =
        m.sourceType === "PURCHASE" && m.hasExplicitUnitCost === true;
      const resolvedUnitCost = hasExplicitPurchaseCost
        ? m.unitCost
        : m.unitCost > 0
          ? m.unitCost
          : pInfo.costPrice;

      if (
        m.updatesWeightedCost &&
        pInfo.exists &&
        m.quantityMilli > 0 &&
        (hasExplicitPurchaseCost || resolvedUnitCost > 0)
      ) {
        let companyOldQty = otherBranchesQtyByProduct.get(m.productId) ?? 0;
        for (const candidateAcc of accumulators.values()) {
          if (candidateAcc.productId === m.productId) {
            companyOldQty += candidateAcc.quantityMilli;
          }
        }
        const nextCost = computeWeightedAverageCost(
          companyOldQty,
          pInfo.costPrice,
          m.quantityMilli,
          resolvedUnitCost
        );
        pInfo.costPrice = nextCost;
        updatedProductCosts.set(m.productId, nextCost);
      }

      tx.create(movementRefs.get(m.movementId)!, {
        id: m.movementId,
        companyId,
        branchId: m.branchId,
        productId: m.productId,
        quantityMilli: m.quantityMilli,
        unitCost: resolvedUnitCost,
        sourceType: m.sourceType,
        sourceId: m.sourceId,
        lineNo: m.lineNo,
        deviceId: m.deviceId,
        deviceSeq: m.deviceSeq,
        createdBy: m.createdBy,
        occurredAt: Timestamp.fromMillis(m.occurredAtMs),
        businessDay: m.businessDay,
        createdAt: FieldValue.serverTimestamp(),
      });
      writtenMovementCount++;

      acc.quantityMilli += m.quantityMilli;
      if (
        m.sourceType === "SALE" &&
        m.occurredAtMs > (acc.lastSaleAtMs ?? 0)
      ) {
        acc.lastSaleAtMs = m.occurredAtMs;
      }
      const prevSeq = acc.lastSeqByDevice[m.deviceId] ?? 0;
      if (m.deviceSeq > prevSeq) {
        acc.lastSeqByDevice[m.deviceId] = m.deviceSeq;
      }
      acc.triggeredByDocId = m.sourceId;
      acc.triggeredByDeviceId = m.deviceId;
      acc.triggeredByDeviceSeq = m.deviceSeq;
      touchedLevels.add(levelKey);
    }

    let alertsTriggered = 0;
    for (const levelKey of touchedLevels) {
      const acc = accumulators.get(levelKey)!;
      const isNegative = acc.quantityMilli < 0;
      const flags = isNegative ? ["oversold"] : [];
      const nextRevision = acc.revision + 1;

      tx.set(stockLevelRefs.get(levelKey)!, {
        id: levelKey,
        companyId,
        branchId: acc.branchId,
        productId: acc.productId,
        quantityMilli: acc.quantityMilli,
        lastSeqByDevice: acc.lastSeqByDevice,
        lastSaleAt:
          acc.lastSaleAtMs != null
            ? Timestamp.fromMillis(acc.lastSaleAtMs)
            : null,
        oversold: isNegative,
        flags,
        revision: nextRevision,
        updatedAt: FieldValue.serverTimestamp(),
      });

      const alertRef = alertRefs.get(levelKey)!;
      if (isNegative) {
        alertsTriggered++;
        const alertPayload: Record<string, unknown> = {
          id: buildNegativeStockAlertId(acc.branchId, acc.productId),
          companyId,
          branchId: acc.branchId,
          productId: acc.productId,
          type: "negative_stock",
          flag: "oversold",
          quantityMilli: acc.quantityMilli,
          triggeredByDocId: acc.triggeredByDocId,
          triggeredByDeviceId: acc.triggeredByDeviceId,
          triggeredByDeviceSeq: acc.triggeredByDeviceSeq,
          resolved: false,
          resolvedAt: null,
          updatedAt: FieldValue.serverTimestamp(),
        };
        if (!existingAlertSet.has(levelKey)) {
          alertPayload.createdAt = FieldValue.serverTimestamp();
        }
        tx.set(alertRef, alertPayload, { merge: true });
      } else if (existingAlertSet.has(levelKey)) {
        tx.set(
          alertRef,
          {
            quantityMilli: acc.quantityMilli,
            resolved: true,
            resolvedAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      }
    }

    for (const [productId, newCost] of updatedProductCosts) {
      const pInfo = productState.get(productId)!;
      tx.set(
        productRefs.get(productId)!,
        {
          costPrice: newCost,
          revision: pInfo.revision + 1,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }

    // Write idempotent `accountEntries` and update `partyBalances` for credit
    // supplier documents (`TAS2-43` AC #3).
    const touchedPartyBalances = new Set<string>();
    for (const entry of allPartyEntries) {
      if (existingAccountEntryIds.has(entry.entryId)) {
        continue;
      }
      existingAccountEntryIds.add(entry.entryId);
      tx.create(accountEntryRefs.get(entry.entryId)!, {
        id: entry.entryId,
        companyId,
        branchId: entry.branchId,
        partyType: entry.partyType,
        partyId: entry.partyId,
        customerId: entry.partyType === "customer" ? entry.partyId : null,
        supplierId: entry.partyType === "supplier" ? entry.partyId : null,
        debit: entry.debit,
        credit: entry.credit,
        sourceType: entry.sourceType,
        sourceId: entry.sourceId,
        deviceId: entry.deviceId,
        deviceSeq: entry.deviceSeq,
        createdBy: entry.createdBy,
        occurredAt: Timestamp.fromMillis(entry.occurredAtMs),
        businessDay: entry.businessDay,
        createdAt: FieldValue.serverTimestamp(),
      });
      const balAcc = partyBalanceAccumulators.get(entry.partyBalanceId)!;
      balAcc.balance += entry.deltaBalance;
      const prevSeq = balAcc.lastSeqByDevice[entry.deviceId] ?? 0;
      if (entry.deviceSeq > prevSeq) {
        balAcc.lastSeqByDevice[entry.deviceId] = entry.deviceSeq;
      }
      touchedPartyBalances.add(entry.partyBalanceId);
    }

    for (const key of touchedPartyBalances) {
      const balAcc = partyBalanceAccumulators.get(key)!;
      tx.set(
        partyBalanceRefs.get(key)!,
        {
          id: key,
          companyId,
          partyType: balAcc.partyType,
          partyId: balAcc.partyId,
          customerId: balAcc.partyType === "customer" ? balAcc.partyId : null,
          supplierId: balAcc.partyType === "supplier" ? balAcc.partyId : null,
          balance: balAcc.balance,
          lastSeqByDevice: balAcc.lastSeqByDevice,
          revision: balAcc.revision + 1,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }

    // Write idempotent `dailySummaries/{branchId}_{yyyyMMdd}` and matching
    // `dailyProductSales/{branchId}_{yyyyMMdd}_{productId}` aggregates
    // (`TAS2-33`, `TAS2-28`). Per-document marker `appliedDocs/{collection}_{docId}`
    // guarantees zero double-counting across both projections even under replays.
    const productDeltasByAppliedKey = new Map<
      string,
      DerivedDailyProductSalesDelta
    >();
    for (const prodDelta of allDailyProductSalesDeltas) {
      productDeltasByAppliedKey.set(
        `${prodDelta.summaryId}/${prodDelta.appliedDocId}`,
        prodDelta
      );
    }

    const touchedDailySummaries = new Set<string>();
    const touchedDailyProductSales = new Set<string>();
    for (const delta of allDailySummaryDeltas) {
      const appliedKey = `${delta.summaryId}/${delta.appliedDocId}`;
      if (existingDailySummaryAppliedKeys.has(appliedKey)) {
        continue;
      }
      existingDailySummaryAppliedKeys.add(appliedKey);
      tx.create(dailySummaryAppliedRefs.get(appliedKey)!, {
        id: delta.appliedDocId,
        companyId,
        branchId: delta.branchId,
        businessDay: delta.businessDay,
        collection: delta.collection,
        docId: delta.docId,
        deviceId: delta.deviceId,
        deviceSeq: delta.deviceSeq,
        occurredAt: Timestamp.fromMillis(delta.occurredAtMs),
        appliedAt: FieldValue.serverTimestamp(),
      });
      const summaryAcc = dailySummaryAccumulators.get(delta.summaryId)!;
      applyDailySummaryDelta(summaryAcc, delta);
      touchedDailySummaries.add(delta.summaryId);

      const prodDelta = productDeltasByAppliedKey.get(appliedKey);
      if (prodDelta) {
        for (const line of prodDelta.lines) {
          const prodAcc = dailyProductSaleAccumulators.get(line.docKey)!;
          applyDailyProductSaleLineDelta(prodAcc, line);
          touchedDailyProductSales.add(line.docKey);
        }
      }
    }

    for (const summaryId of touchedDailySummaries) {
      const summaryAcc = dailySummaryAccumulators.get(summaryId)!;
      tx.set(dailySummaryRefs.get(summaryId)!, {
        ...buildDailySummaryDocPayload(summaryAcc, companyId),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    for (const prodKey of touchedDailyProductSales) {
      const prodAcc = dailyProductSaleAccumulators.get(prodKey)!;
      tx.set(dailyProductSaleRefs.get(prodKey)!, {
        ...buildDailyProductSaleDocPayload(prodAcc, companyId),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    const nextState = normalizeProjectionState(
      cursorSeq,
      remainingPending,
      skippedSet
    );
    writeProjectionState(tx, stateRef, companyId, deviceId, nextState);

    const hasMoreContiguousPending =
      badPendingDoc === null &&
      Boolean(
        nextState.pending[String(nextState.appliedSeq + 1)] ||
          skippedSet.has(nextState.appliedSeq + 1)
      );

    return {
      outcome: "applied",
      appliedSeq: nextState.appliedSeq,
      appliedDocCount: docsToApply.length,
      writtenMovementCount,
      skippedExistingMovementCount,
      alertsTriggered,
      hasMoreContiguousPending,
      badPendingDoc,
      pendingOverflowAlert: false,
    };
  });
}

/**
 * Trigger-facing handler implementing error classification, retry counting,
 * permanent-failure skip-and-advance (`docs/decisions.md` #21), and
 * `projectionFailures` recording (`sync-strategy §12.3–§12.5`, `TAS2-109`).
 */
export async function handleDocumentCreatedEvent(
  db: Firestore,
  input: ProjectDocumentInput,
  options?: HandleEventOptions
): Promise<HandleEventOutcome> {
  if (!isProjectedCollection(input.collection)) {
    return { status: "ok" };
  }

  const nowMs = options?.nowMs ?? input.nowMs ?? Date.now();
  const maxRetries = options?.maxRetries ?? DEFAULT_MAX_PROJECTION_RETRIES;
  const maxEventAgeMs = options?.maxEventAgeMs ?? DEFAULT_MAX_EVENT_AGE_MS;
  const eventAgeMs =
    options?.eventTimeMs !== undefined
      ? Math.max(0, nowMs - options.eventTimeMs)
      : 0;

  const failureId = projectionFailureId(input.collection, input.docId);
  const failureRef = db.doc(
    `companies/${input.companyId}/projectionFailures/${failureId}`
  );

  try {
    const result = await projectDeviceDocumentCore(db, { ...input, nowMs });

    if (result.outcome === "applied" || result.outcome === "already_applied") {
      try {
        const existingFailure = await failureRef.get();
        if (existingFailure.exists) {
          await failureRef.set(
            {
              status: "resolved",
              resolvedAt: FieldValue.serverTimestamp(),
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
        }
      } catch {
        // Fail-open on cleanup bookkeeping — projection itself already succeeded.
      }
    }

    return { status: "ok", result };
  } catch (err) {
    const message = formatProjectionError(err);
    const deviceId =
      typeof input.data.deviceId === "string" ? input.data.deviceId : null;
    const deviceSeq =
      typeof input.data.deviceSeq === "number" &&
      Number.isSafeInteger(input.data.deviceSeq)
        ? input.data.deviceSeq
        : null;
    const branchId =
      typeof input.data.branchId === "string" ? input.data.branchId : null;

    if (isPermanentProjectionError(err)) {
      await recordPermanentFailureDoc(db, {
        companyId: input.companyId,
        collection: input.collection,
        docId: input.docId,
        deviceId,
        deviceSeq,
        branchId,
        errorMessage: message,
      });

      // Decision #21: advance `appliedSeq` past the permanently failed seq into
      // `skippedSeqs` and drain any waiting valid `pending` successors so one
      // bad document never stalls the device.
      if (
        isValidUlid(input.companyId) &&
        deviceId !== null &&
        isValidUlid(deviceId) &&
        deviceSeq !== null &&
        deviceSeq >= 1
      ) {
        const hasPendingToDrain = await skipPermanentSeqInState(db, {
          companyId: input.companyId,
          deviceId,
          failedSeq: deviceSeq,
        });
        if (hasPendingToDrain) {
          await drainPendingQueueForDevice(db, {
            companyId: input.companyId,
            deviceId,
            nowMs,
          });
        }
      }

      return { status: "recorded_failure", failureId };
    }

    // Transient error: track attempt count and stop platform retries after
    // `maxRetries` attempts or `maxEventAgeMs` elapsed.
    let attempts = 1;
    try {
      const snap = await failureRef.get();
      const prev =
        snap.exists && typeof snap.data()?.attempts === "number"
          ? (snap.data()!.attempts as number)
          : 0;
      attempts = prev + 1;

      const exhausted = attempts >= maxRetries || eventAgeMs >= maxEventAgeMs;
      const payload: Record<string, unknown> = {
        id: failureId,
        companyId: input.companyId,
        collection: input.collection,
        docId: input.docId,
        deviceId,
        deviceSeq,
        branchId,
        errorKind: exhausted ? "exhausted_retries" : "transient",
        errorMessage: message,
        status: exhausted ? "failed" : "retrying",
        attempts,
        lastFailedAt: FieldValue.serverTimestamp(),
        resolvedAt: null,
      };
      if (!snap.exists) {
        payload.firstFailedAt = FieldValue.serverTimestamp();
      }
      await failureRef.set(payload, { merge: true });

      if (exhausted) {
        return { status: "recorded_failure", failureId };
      }
    } catch {
      // If recording attempt metadata itself failed transiently, rethrow so
      // Cloud Functions `retry: true` retries the event.
    }

    throw err;
  }
}

async function drainPendingQueueForDevice(
  db: Firestore,
  params: { companyId: string; deviceId: string; nowMs: number }
): Promise<number> {
  const { companyId, deviceId, nowMs } = params;
  const stateRef = projectionStateRef(db, companyId, deviceId);
  let drained = 0;

  for (;;) {
    const drainPass = await runSingleOrderedPass(db, {
      companyId,
      deviceId,
      stateRef,
      initialDoc: null,
      bypassAppliedSeqCheck: false,
      nowMs,
    });
    drained += drainPass.appliedDocCount;

    if (drainPass.badPendingDoc !== null) {
      const bad = drainPass.badPendingDoc;
      await recordPermanentFailureDoc(db, {
        companyId,
        collection: bad.collection,
        docId: bad.docId,
        deviceId: bad.deviceId,
        deviceSeq: bad.deviceSeq,
        branchId: bad.branchId,
        errorMessage: bad.errorMessage,
      });
      await skipPermanentSeqInState(db, {
        companyId,
        deviceId: bad.deviceId,
        failedSeq: bad.deviceSeq,
      });
      continue;
    }

    if (!drainPass.hasMoreContiguousPending || drainPass.appliedDocCount === 0) {
      break;
    }
  }

  return drained;
}

/**
 * Scheduled sweeper (`sync-strategy §12.4(2)`, `docs/decisions.md` #21,
 * `TAS2-109`):
 * 1. Retries `projectionFailures` in `status == "failed"` with
 *    `bypassAppliedSeqCheck: true` so previously skipped permanent failures
 *    apply cleanly once the code bug is fixed (without mutating immutable
 *    source docs) and marks them `resolved`.
 * 2. Recovers devices with stuck `pending` queues (> 10 min) or lagged
 *    `lastAckedSeq > appliedSeq` with full per-device try/catch isolation so
 *    one poisoned doc can NEVER abort remaining devices or companies.
 */
export async function sweepStuckProjections(
  db: Firestore,
  options?: SweeperOptions
): Promise<SweeperSummary> {
  const nowMs = options?.nowMs ?? Date.now();
  const stuckThresholdMs = options?.stuckThresholdMs ?? DEFAULT_STUCK_PENDING_MS;
  const maxFailuresPerCompany = options?.maxFailuresPerCompany ?? 50;

  let companyIds: string[];
  if (options?.companyId) {
    companyIds = [options.companyId];
  } else {
    const companiesSnap = await db
      .collection("companies")
      .where("status", "==", "active")
      .get();
    companyIds = companiesSnap.docs.map((d) => d.id);
  }

  let pendingRecovered = 0;
  let deadLetterGapsSkipped = 0;
  let failuresRetried = 0;
  let failuresResolved = 0;
  let gapAlertsRecorded = 0;
  let deviceErrorsRecorded = 0;

  for (const companyId of companyIds) {
    // 1) Retry stuck `projectionFailures` (per-doc fault isolated).
    const failuresSnap = await db
      .collection(`companies/${companyId}/projectionFailures`)
      .where("status", "==", "failed")
      .limit(maxFailuresPerCompany)
      .get();

    for (const failDoc of failuresSnap.docs) {
      const fData = failDoc.data() as Record<string, unknown>;
      const collection =
        typeof fData.collection === "string" ? fData.collection : "";
      const docId = typeof fData.docId === "string" ? fData.docId : "";
      if (!collection || !docId || !isProjectedCollection(collection)) {
        continue;
      }

      failuresRetried++;
      try {
        const srcSnap = await db
          .doc(`companies/${companyId}/${collection}/${docId}`)
          .get();
        if (!srcSnap.exists) {
          await failDoc.ref.set(
            {
              sweeperAttempts: FieldValue.increment(1),
              lastSweeperAttemptAt: FieldValue.serverTimestamp(),
              errorMessage: "Source document not found during sweeper retry.",
            },
            { merge: true }
          );
          continue;
        }

        const res = await projectDeviceDocumentCore(db, {
          companyId,
          collection,
          docId,
          data: srcSnap.data() as Record<string, unknown>,
          nowMs,
          bypassAppliedSeqCheck: true,
        });
        if (res.outcome === "applied" || res.outcome === "already_applied") {
          failuresResolved++;
          await failDoc.ref.set(
            {
              status: "resolved",
              resolvedAt: FieldValue.serverTimestamp(),
              sweeperAttempts: FieldValue.increment(1),
              lastSweeperAttemptAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
        } else {
          await failDoc.ref.set(
            {
              sweeperAttempts: FieldValue.increment(1),
              lastSweeperAttemptAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
        }
      } catch (err) {
        await failDoc.ref.set(
          {
            sweeperAttempts: FieldValue.increment(1),
            lastSweeperAttemptAt: FieldValue.serverTimestamp(),
            errorMessage: formatProjectionError(err),
          },
          { merge: true }
        );
      }
    }

    // 2) Recover stuck `pending` queues or dropped triggers (per-device fault
    //    isolated so a bad doc on one device never aborts other devices).
    const devicesSnap = await db
      .collection(`companies/${companyId}/devices`)
      .get();

    for (const devDoc of devicesSnap.docs) {
      const deviceId = devDoc.id;
      const devData = devDoc.data() as Record<string, unknown>;
      const lastAckedSeq =
        typeof devData.lastAckedSeq === "number" &&
        Number.isSafeInteger(devData.lastAckedSeq)
          ? devData.lastAckedSeq
          : 0;
      const lastSyncMs =
        devData.lastSyncAt instanceof Timestamp
          ? devData.lastSyncAt.toMillis()
          : 0;

      const stateRef = projectionStateRef(db, companyId, deviceId);
      try {
        const stateSnap = await stateRef.get();
        const state = parseProjectionState(
          stateSnap.exists
            ? (stateSnap.data() as Record<string, unknown>)
            : undefined
        );

        const hasStuckPending =
          state.oldestPendingAtMs !== null &&
          nowMs - state.oldestPendingAtMs >= stuckThresholdMs;
        const hasLaggingAck =
          lastAckedSeq > state.appliedSeq &&
          (lastSyncMs === 0 || nowMs - lastSyncMs >= stuckThresholdMs);

        if (!hasStuckPending && !hasLaggingAck) {
          continue;
        }

        for (let step = 0; step < MAX_SWEEP_STEPS_PER_DEVICE; step++) {
          const freshSnap = await stateRef.get();
          const freshState = parseProjectionState(
            freshSnap.exists
              ? (freshSnap.data() as Record<string, unknown>)
              : undefined
          );
          const stillHasPending = freshState.pendingSeqs.length > 0;
          const stillLagging = lastAckedSeq > freshState.appliedSeq;
          if (!stillHasPending && !stillLagging) {
            break;
          }

          const targetSeq = freshState.appliedSeq + 1;
          const found = await findDeviceDocumentBySeq(
            db,
            companyId,
            deviceId,
            targetSeq
          );

          if (found) {
            try {
              const res = await projectDeviceDocumentCore(db, {
                companyId,
                collection: found.collection,
                docId: found.docId,
                data: found.data,
                nowMs,
              });
              if (res.outcome === "applied") {
                pendingRecovered += res.appliedDocCount;
                continue;
              }
              break;
            } catch (err) {
              deviceErrorsRecorded++;
              const errMsg = formatProjectionError(err);
              const foundBranchId =
                typeof found.data.branchId === "string"
                  ? found.data.branchId
                  : null;
              if (isPermanentProjectionError(err)) {
                await recordPermanentFailureDoc(db, {
                  companyId,
                  collection: found.collection,
                  docId: found.docId,
                  deviceId,
                  deviceSeq: targetSeq,
                  branchId: foundBranchId,
                  errorMessage: errMsg,
                });
                const hasMore = await skipPermanentSeqInState(db, {
                  companyId,
                  deviceId,
                  failedSeq: targetSeq,
                });
                if (hasMore) {
                  pendingRecovered += await drainPendingQueueForDevice(db, {
                    companyId,
                    deviceId,
                    nowMs,
                  });
                }
                continue;
              }
              // Transient error: record under the failing doc and move on to
              // the next device without aborting the sweep.
              const failId = projectionFailureId(found.collection, found.docId);
              await db
                .doc(`companies/${companyId}/projectionFailures/${failId}`)
                .set(
                  {
                    id: failId,
                    companyId,
                    collection: found.collection,
                    docId: found.docId,
                    deviceId,
                    deviceSeq: targetSeq,
                    branchId: foundBranchId,
                    errorKind: "transient",
                    errorMessage: errMsg,
                    status: "failed",
                    lastFailedAt: FieldValue.serverTimestamp(),
                    resolvedAt: null,
                  },
                  { merge: true }
                );
              break;
            }
          }

          // If `targetSeq` was permanently dead-lettered as a conflict by
          // `syncPush`, advance past it so subsequent valid sales unblock.
          const deadLetterSnap = await db
            .doc(
              `companies/${companyId}/syncDeadLetters/${deviceId}_${targetSeq}`
            )
            .get();
          if (deadLetterSnap.exists) {
            await db.runTransaction(async (tx) => {
              const txSnap = await tx.get(stateRef);
              const txState = parseProjectionState(
                txSnap.exists
                  ? (txSnap.data() as Record<string, unknown>)
                  : undefined
              );
              if (txState.appliedSeq >= targetSeq) return;
              const nextState = normalizeProjectionState(
                targetSeq,
                txState.pending,
                txState.skippedSeqs
              );
              writeProjectionState(tx, stateRef, companyId, deviceId, nextState);
            });
            deadLetterGapsSkipped++;

            pendingRecovered += await drainPendingQueueForDevice(db, {
              companyId,
              deviceId,
              nowMs,
            });
            continue;
          }

          // Genuine unresolved gap: record an operator alert in `projectionFailures`.
          const gapAlertId = `${deviceId}_gap_${targetSeq}`;
          await db
            .doc(`companies/${companyId}/projectionFailures/${gapAlertId}`)
            .set(
              {
                id: gapAlertId,
                companyId,
                collection: "devices",
                docId: deviceId,
                deviceId,
                deviceSeq: targetSeq,
                errorKind: "seq_gap_stuck",
                errorMessage: `Missing deviceSeq ${targetSeq} for device ${deviceId} (appliedSeq=${freshState.appliedSeq}, lastAckedSeq=${lastAckedSeq}).`,
                status: "alert",
                lastFailedAt: FieldValue.serverTimestamp(),
                resolvedAt: null,
              },
              { merge: true }
            );
          gapAlertsRecorded++;
          break;
        }
      } catch (err) {
        deviceErrorsRecorded++;
        const errId = `${deviceId}_sweeper_error`;
        try {
          await db
            .doc(`companies/${companyId}/projectionFailures/${errId}`)
            .set(
              {
                id: errId,
                companyId,
                collection: "devices",
                docId: deviceId,
                deviceId,
                errorKind: "sweeper_error",
                errorMessage: formatProjectionError(err),
                status: "alert",
                lastFailedAt: FieldValue.serverTimestamp(),
                resolvedAt: null,
              },
              { merge: true }
            );
        } catch {
          // Never allow one device's error logging to abort the rest of the sweep.
        }
      }
    }
  }

  return {
    companiesScanned: companyIds.length,
    pendingRecovered,
    deadLetterGapsSkipped,
    failuresRetried,
    failuresResolved,
    gapAlertsRecorded,
    deviceErrorsRecorded,
  };
}

async function findDeviceDocumentBySeq(
  db: Firestore,
  companyId: string,
  deviceId: string,
  deviceSeq: number
): Promise<{
  collection: string;
  docId: string;
  data: Record<string, unknown>;
} | null> {
  for (const collection of listProjectedCollections()) {
    const snap = await db
      .collection(`companies/${companyId}/${collection}`)
      .where("deviceId", "==", deviceId)
      .where("deviceSeq", "==", deviceSeq)
      .limit(1)
      .get();
    if (!snap.empty) {
      const doc = snap.docs[0]!;
      return {
        collection,
        docId: doc.id,
        data: doc.data() as Record<string, unknown>,
      };
    }
  }
  return null;
}

/**
 * Rebuilds `stockMovements`, `stockLevels`, `stockAlerts`, `products.costPrice`,
 * and per-device `projection/state` from scratch for [companyId]
 * (`sync-strategy §11.4`, `§12.4(3)`, `docs/decisions.md` #21, AC #5).
 *
 * Also honors `syncDeadLetters/{deviceId}_{seq}` gaps so devices with a
 * poisoned conflict seq replay to identical `stockLevels`, `stockMovements`,
 * `unitCost`, and `products.costPrice`.
 */
export async function rebuildCompanyStockLevels(
  db: Firestore,
  companyId: string,
  options?: { nowMs?: number }
): Promise<RebuildResult> {
  if (!isValidUlid(companyId)) {
    throw new PermanentProjectionError(`Invalid companyId ULID "${companyId}".`);
  }

  // 1) Delete existing projection outputs (never touches source documents)
  //    and reset derived `products.costPrice` back to baseline (0) so
  //    OPENING/PURCHASE history reproduces weighted average cost identically.
  // Note: deletes run outside a transaction before replay, so readers may
  // briefly observe missing summaries/levels during an admin-only rebuild.
  await deleteCollectionDocs(db, `companies/${companyId}/stockMovements`);
  await deleteCollectionDocs(db, `companies/${companyId}/stockLevels`);
  await deleteCollectionDocs(db, `companies/${companyId}/stockAlerts`);
  await deleteCollectionDocs(db, `companies/${companyId}/accountEntries`);
  await deleteCollectionDocs(db, `companies/${companyId}/partyBalances`);
  await deleteDailySummariesWithAppliedDocs(db, companyId);

  const productsSnap = await db
    .collection(`companies/${companyId}/products`)
    .get();
  if (!productsSnap.empty) {
    let batch = db.batch();
    let count = 0;
    for (const pDoc of productsSnap.docs) {
      batch.set(pDoc.ref, { costPrice: 0 }, { merge: true });
      count++;
      if (count >= 400) {
        await batch.commit();
        batch = db.batch();
        count = 0;
      }
    }
    if (count > 0) {
      await batch.commit();
    }
  }

  const devicesSnap = await db
    .collection(`companies/${companyId}/devices`)
    .get();
  for (const devDoc of devicesSnap.docs) {
    await projectionStateRef(db, companyId, devDoc.id).delete();
  }

  // Load `syncDeadLetters` so replay skips the exact same dead-lettered seqs
  // that the sweeper skips in live operation.
  const deadLetterSeqsByDevice = new Map<string, Set<number>>();
  const deadLettersSnap = await db
    .collection(`companies/${companyId}/syncDeadLetters`)
    .get();
  for (const dlDoc of deadLettersSnap.docs) {
    const dData = dlDoc.data() as Record<string, unknown>;
    let did = typeof dData.deviceId === "string" ? dData.deviceId : "";
    let seq =
      typeof dData.seq === "number" && Number.isSafeInteger(dData.seq)
        ? dData.seq
        : 0;
    if (!did || seq < 1) {
      const parts = dlDoc.id.split("_");
      if (parts.length === 2) {
        did = parts[0]!;
        const parsedSeq = Number(parts[1]);
        if (Number.isSafeInteger(parsedSeq) && parsedSeq >= 1) {
          seq = parsedSeq;
        }
      }
    }
    if (isValidUlid(did) && seq >= 1) {
      let set = deadLetterSeqsByDevice.get(did);
      if (!set) {
        set = new Set<number>();
        deadLetterSeqsByDevice.set(did, set);
      }
      set.add(seq);
    }
  }

  // 2) Gather all immutable documents across every registered collection.
  const allDocs: Array<{
    collection: string;
    docId: string;
    data: Record<string, unknown>;
    deviceId: string;
    deviceSeq: number;
    occurredAtMs: number;
  }> = [];

  for (const collection of listProjectedCollections()) {
    const snap = await db
      .collection(`companies/${companyId}/${collection}`)
      .get();
    for (const doc of snap.docs) {
      const data = doc.data() as Record<string, unknown>;
      if (
        typeof data.deviceId !== "string" ||
        !isValidUlid(data.deviceId) ||
        typeof data.deviceSeq !== "number" ||
        !Number.isSafeInteger(data.deviceSeq) ||
        data.deviceSeq < 1
      ) {
        continue;
      }
      const env = parseDeviceEnvelope(data, collection, doc.id);
      allDocs.push({
        collection,
        docId: doc.id,
        data,
        deviceId: env.deviceId,
        deviceSeq: env.deviceSeq,
        occurredAtMs: env.occurredAtMs,
      });
    }
  }

  // Also wipe projection states for any deviceId present in documents even if
  // no `devices/{id}` doc existed yet (e.g. direct fixture seeding).
  const extraDeviceIds = new Set(allDocs.map((d) => d.deviceId));
  for (const did of extraDeviceIds) {
    await projectionStateRef(db, companyId, did).delete();
  }

  // 3) Order deterministically without non-transitive sort traps:
  //    group by deviceId (sorted strictly by `deviceSeq ASC` within each device)
  //    then merge the per-device heads by `(occurredAtMs, deviceId, docId)`.
  const byDevice = new Map<string, typeof allDocs>();
  for (const item of allDocs) {
    const list = byDevice.get(item.deviceId);
    if (list) {
      list.push(item);
    } else {
      byDevice.set(item.deviceId, [item]);
    }
  }
  for (const list of byDevice.values()) {
    list.sort((a, b) => a.deviceSeq - b.deviceSeq);
  }
  const heads = new Map<string, number>();
  for (const did of byDevice.keys()) {
    heads.set(did, 0);
  }
  const orderedDocs: typeof allDocs = [];
  while (orderedDocs.length < allDocs.length) {
    let bestDevice: string | null = null;
    let bestItem: (typeof allDocs)[number] | null = null;
    for (const [did, list] of byDevice) {
      const idx = heads.get(did)!;
      if (idx >= list.length) continue;
      const candidate = list[idx]!;
      if (
        bestItem === null ||
        candidate.occurredAtMs < bestItem.occurredAtMs ||
        (candidate.occurredAtMs === bestItem.occurredAtMs &&
          (candidate.deviceId < bestItem.deviceId ||
            (candidate.deviceId === bestItem.deviceId &&
              candidate.docId < bestItem.docId)))
      ) {
        bestDevice = did;
        bestItem = candidate;
      }
    }
    if (bestDevice === null || bestItem === null) break;
    orderedDocs.push(bestItem);
    heads.set(bestDevice, heads.get(bestDevice)! + 1);
  }

  // 4) Replay through the exact same `projectDeviceDocumentCore` function,
  //    skipping verified `syncDeadLetters` gaps in lockstep with live sweeper.
  const nowMs = options?.nowMs ?? Date.now();
  const replayedSeqByDevice = new Map<string, number>();
  let appliedDocs = 0;
  let movementCount = 0;
  let deadLetterGapsSkipped = 0;

  for (const item of orderedDocs) {
    const prevSeq = replayedSeqByDevice.get(item.deviceId) ?? 0;
    const dlSet = deadLetterSeqsByDevice.get(item.deviceId);

    if (item.deviceSeq > prevSeq + 1 && dlSet) {
      let advanceTo = prevSeq;
      while (advanceTo + 1 < item.deviceSeq && dlSet.has(advanceTo + 1)) {
        advanceTo += 1;
        deadLetterGapsSkipped += 1;
      }
      if (advanceTo > prevSeq) {
        const stateRef = projectionStateRef(db, companyId, item.deviceId);
        await db.runTransaction(async (tx) => {
          const snap = await tx.get(stateRef);
          const state = parseProjectionState(
            snap.exists ? (snap.data() as Record<string, unknown>) : undefined
          );
          if (state.appliedSeq >= advanceTo) return;
          const nextState = normalizeProjectionState(
            advanceTo,
            state.pending,
            state.skippedSeqs
          );
          writeProjectionState(tx, stateRef, companyId, item.deviceId, nextState);
        });
        replayedSeqByDevice.set(item.deviceId, advanceTo);
      }
    }

    const res = await projectDeviceDocumentCore(db, {
      companyId,
      collection: item.collection,
      docId: item.docId,
      data: item.data,
      nowMs,
    });
    appliedDocs += res.appliedDocCount;
    movementCount += res.writtenMovementCount;
    if (res.appliedSeq > (replayedSeqByDevice.get(item.deviceId) ?? 0)) {
      replayedSeqByDevice.set(item.deviceId, res.appliedSeq);
    }
  }

  const levelsSnap = await db
    .collection(`companies/${companyId}/stockLevels`)
    .get();

  return {
    replayedDocs: allDocs.length,
    appliedDocs,
    movementCount,
    stockLevelCount: levelsSnap.size,
    deadLetterGapsSkipped,
  };
}

async function deleteDailySummariesWithAppliedDocs(
  db: Firestore,
  companyId: string
): Promise<void> {
  const summariesCol = db.collection(`companies/${companyId}/dailySummaries`);
  const snap = await summariesCol.get();
  for (const doc of snap.docs) {
    await deleteCollectionDocs(
      db,
      `companies/${companyId}/dailySummaries/${doc.id}/appliedDocs`
    );
  }
  await deleteCollectionDocs(db, `companies/${companyId}/dailySummaries`);
  await deleteCollectionDocs(db, `companies/${companyId}/dailyProductSales`);
}

async function deleteCollectionDocs(
  db: Firestore,
  collectionPath: string
): Promise<void> {
  const col = db.collection(collectionPath);
  for (;;) {
    const snap = await col.limit(200).get();
    if (snap.empty) break;
    const batch = db.batch();
    for (const doc of snap.docs) {
      batch.delete(doc.ref);
    }
    await batch.commit();
  }
}
