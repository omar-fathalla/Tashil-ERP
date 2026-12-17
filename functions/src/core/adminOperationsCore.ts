import { FieldValue, type Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import { requireCallerPermission } from "./claims";
import { isValidUlid, nextUlid } from "./ulid";
import { formatProjectionError } from "../projector/errorClassification";
import { projectDeviceDocumentCore } from "../projector/projectorEngine";
import { isProjectedCollection } from "../projector/registry";

const SAFE_DOC_ID_REGEX = /^[A-Za-z0-9_-]+$/;

export const ResolveDeadLetterSchema = z.object({
  companyId: z
    .string()
    .refine(isValidUlid, "companyId must be a valid ULID.")
    .optional(),
  deadLetterId: z
    .string()
    .trim()
    .min(1)
    .max(160)
    .regex(SAFE_DOC_ID_REGEX, "deadLetterId must be a single valid document ID."),
  resolutionNote: z.string().trim().max(500).optional(),
});

export const RetryProjectionFailureSchema = z.object({
  companyId: z
    .string()
    .refine(isValidUlid, "companyId must be a valid ULID.")
    .optional(),
  failureId: z
    .string()
    .trim()
    .min(1)
    .max(200)
    .regex(SAFE_DOC_ID_REGEX, "failureId must be a single valid document ID."),
  action: z.enum(["retry", "dismiss"]).default("retry"),
  note: z.string().trim().max(500).optional(),
});

export interface OperationsAuthContext {
  readonly uid: string;
  readonly token: Record<string, unknown>;
}

export interface OperationsActor {
  readonly companyId: string;
  readonly actorMemberId: string;
  readonly uid: string;
}

export async function authorizeOperationsCaller(
  db: Firestore,
  auth: OperationsAuthContext | undefined,
  requestedCompanyId?: string
): Promise<OperationsActor> {
  if (!auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const isSuperAdmin = auth.token.sa === true;
  const targetCompanyId =
    requestedCompanyId ??
    (typeof auth.token.cid === "string" ? auth.token.cid : "");

  if (!targetCompanyId || !isValidUlid(targetCompanyId)) {
    throw new HttpsError(
      "permission-denied",
      "Caller has no valid target company."
    );
  }

  if (isSuperAdmin && auth.token.cid !== targetCompanyId) {
    const companySnap = await db.doc(`companies/${targetCompanyId}`).get();
    if (!companySnap.exists) {
      throw new HttpsError("not-found", "Company not found.");
    }
    const status = String(companySnap.data()?.status ?? "");
    if (status !== "active") {
      throw new HttpsError(
        "failed-precondition",
        `Company is ${status}; operations are blocked.`
      );
    }
    return {
      companyId: targetCompanyId,
      actorMemberId: `sa_${auth.uid}`,
      uid: auth.uid,
    };
  }

  const caller = await requireCallerPermission({
    db,
    authContext: auth,
    permission: "admin.settings",
    targetCompanyId,
  });

  return {
    companyId: caller.companyId,
    actorMemberId: caller.memberId,
    uid: caller.uid,
  };
}

export async function resolveDeadLetterCore(
  db: Firestore,
  auth: OperationsAuthContext | undefined,
  rawData: unknown
): Promise<{
  companyId: string;
  deadLetterId: string;
  status: "resolved";
  alreadyResolved: boolean;
}> {
  const parsed = ResolveDeadLetterSchema.safeParse(rawData);
  if (!parsed.success) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid resolveDeadLetter payload.",
      parsed.error.flatten()
    );
  }

  const actor = await authorizeOperationsCaller(db, auth, parsed.data.companyId);
  const { deadLetterId, resolutionNote } = parsed.data;
  const note =
    resolutionNote && resolutionNote.length > 0 ? resolutionNote : null;
  const deadLetterRef = db.doc(
    `companies/${actor.companyId}/syncDeadLetters/${deadLetterId}`
  );

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(deadLetterRef);
    if (!snap.exists) {
      throw new HttpsError("not-found", "Dead letter record not found.");
    }

    const data = snap.data() as Record<string, unknown>;
    const alreadyResolved = data.status === "resolved";
    const nowTs = FieldValue.serverTimestamp();

    if (!alreadyResolved) {
      tx.set(
        deadLetterRef,
        {
          status: "resolved",
          resolvedAt: nowTs,
          resolvedBy: actor.actorMemberId,
          resolvedByUid: actor.uid,
          resolutionNote: note,
          updatedAt: nowTs,
        },
        { merge: true }
      );

      const auditId = nextUlid();
      tx.create(db.doc(`companies/${actor.companyId}/auditLogs/${auditId}`), {
        id: auditId,
        companyId: actor.companyId,
        branchId: typeof data.branchId === "string" ? data.branchId : null,
        action: "sync.dead_letter_resolved",
        targetType: "syncDeadLetters",
        targetId: deadLetterId,
        actorMemberId: actor.actorMemberId,
        details: {
          collection:
            typeof data.collection === "string" ? data.collection : null,
          docId: typeof data.docId === "string" ? data.docId : null,
          deviceId: typeof data.deviceId === "string" ? data.deviceId : null,
          seq: typeof data.seq === "number" ? data.seq : null,
          reason: typeof data.reason === "string" ? data.reason : null,
          resolutionNote: note,
        },
        createdAt: nowTs,
      });
    }

    return {
      companyId: actor.companyId,
      deadLetterId,
      status: "resolved" as const,
      alreadyResolved,
    };
  });
}

export async function retryProjectionFailureCore(
  db: Firestore,
  auth: OperationsAuthContext | undefined,
  rawData: unknown
): Promise<{
  companyId: string;
  failureId: string;
  status: "resolved" | "failed";
  resolved: boolean;
  outcome: string;
  errorMessage: string | null;
}> {
  const parsed = RetryProjectionFailureSchema.safeParse(rawData);
  if (!parsed.success) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid retryProjectionFailure payload.",
      parsed.error.flatten()
    );
  }

  const actor = await authorizeOperationsCaller(db, auth, parsed.data.companyId);
  const { failureId, action } = parsed.data;
  const note =
    parsed.data.note && parsed.data.note.length > 0 ? parsed.data.note : null;

  const failureRef = db.doc(
    `companies/${actor.companyId}/projectionFailures/${failureId}`
  );
  const failureSnap = await failureRef.get();
  if (!failureSnap.exists) {
    throw new HttpsError("not-found", "Projection failure record not found.");
  }

  const fData = failureSnap.data() as Record<string, unknown>;
  const branchId = typeof fData.branchId === "string" ? fData.branchId : null;
  const collection =
    typeof fData.collection === "string" ? fData.collection : "";
  const docId = typeof fData.docId === "string" ? fData.docId : "";

  if (fData.status === "resolved") {
    return {
      companyId: actor.companyId,
      failureId,
      status: "resolved",
      resolved: true,
      outcome: "already_resolved",
      errorMessage: null,
    };
  }

  if (action === "dismiss") {
    const nowTs = FieldValue.serverTimestamp();
    const auditId = nextUlid();
    const batch = db.batch();
    batch.set(
      failureRef,
      {
        status: "resolved",
        resolvedAt: nowTs,
        resolvedBy: actor.actorMemberId,
        resolvedByUid: actor.uid,
        resolutionNote: note ?? "dismissed_by_admin",
        updatedAt: nowTs,
      },
      { merge: true }
    );
    batch.create(db.doc(`companies/${actor.companyId}/auditLogs/${auditId}`), {
      id: auditId,
      companyId: actor.companyId,
      branchId,
      action: "projector.failure_dismissed",
      targetType: "projectionFailures",
      targetId: failureId,
      actorMemberId: actor.actorMemberId,
      details: {
        collection: collection || null,
        docId: docId || null,
        note,
      },
      createdAt: nowTs,
    });
    await batch.commit();

    return {
      companyId: actor.companyId,
      failureId,
      status: "resolved",
      resolved: true,
      outcome: "dismissed",
      errorMessage: null,
    };
  }

  if (!collection || !docId || !isProjectedCollection(collection)) {
    throw new HttpsError(
      "failed-precondition",
      "This projection failure does not reference a retryable document; dismiss it instead."
    );
  }

  const srcSnap = await db
    .doc(`companies/${actor.companyId}/${collection}/${docId}`)
    .get();

  if (!srcSnap.exists) {
    const errMsg = "Source document not found during manual retry.";
    const nowTs = FieldValue.serverTimestamp();
    await failureRef.set(
      {
        manualRetries: FieldValue.increment(1),
        lastManualRetryAt: nowTs,
        errorMessage: errMsg,
        updatedAt: nowTs,
      },
      { merge: true }
    );
    return {
      companyId: actor.companyId,
      failureId,
      status: "failed",
      resolved: false,
      outcome: "source_missing",
      errorMessage: errMsg,
    };
  }

  try {
    const res = await projectDeviceDocumentCore(db, {
      companyId: actor.companyId,
      collection,
      docId,
      data: srcSnap.data() as Record<string, unknown>,
      bypassAppliedSeqCheck: true,
    });

    const resolved =
      res.outcome === "applied" || res.outcome === "already_applied";
    const nowTs = FieldValue.serverTimestamp();
    const auditId = nextUlid();
    const batch = db.batch();

    if (resolved) {
      batch.set(
        failureRef,
        {
          status: "resolved",
          resolvedAt: nowTs,
          resolvedBy: actor.actorMemberId,
          resolvedByUid: actor.uid,
          resolutionNote: note ?? "retried_by_admin",
          manualRetries: FieldValue.increment(1),
          lastManualRetryAt: nowTs,
          updatedAt: nowTs,
        },
        { merge: true }
      );
    } else {
      batch.set(
        failureRef,
        {
          manualRetries: FieldValue.increment(1),
          lastManualRetryAt: nowTs,
          updatedAt: nowTs,
        },
        { merge: true }
      );
    }

    batch.create(db.doc(`companies/${actor.companyId}/auditLogs/${auditId}`), {
      id: auditId,
      companyId: actor.companyId,
      branchId,
      action: resolved
        ? "projector.failure_retried"
        : "projector.failure_retry_queued",
      targetType: "projectionFailures",
      targetId: failureId,
      actorMemberId: actor.actorMemberId,
      details: {
        collection,
        docId,
        outcome: res.outcome,
        note,
      },
      createdAt: nowTs,
    });
    await batch.commit();

    return {
      companyId: actor.companyId,
      failureId,
      status: resolved ? "resolved" : "failed",
      resolved,
      outcome: res.outcome,
      errorMessage: null,
    };
  } catch (err) {
    const errMsg = formatProjectionError(err);
    const nowTs = FieldValue.serverTimestamp();
    const auditId = nextUlid();
    const batch = db.batch();
    batch.set(
      failureRef,
      {
        manualRetries: FieldValue.increment(1),
        lastManualRetryAt: nowTs,
        errorMessage: errMsg,
        updatedAt: nowTs,
      },
      { merge: true }
    );
    batch.create(db.doc(`companies/${actor.companyId}/auditLogs/${auditId}`), {
      id: auditId,
      companyId: actor.companyId,
      branchId,
      action: "projector.failure_retry_failed",
      targetType: "projectionFailures",
      targetId: failureId,
      actorMemberId: actor.actorMemberId,
      details: {
        collection,
        docId,
        errorMessage: errMsg,
        note,
      },
      createdAt: nowTs,
    });
    await batch.commit();

    return {
      companyId: actor.companyId,
      failureId,
      status: "failed",
      resolved: false,
      outcome: "error",
      errorMessage: errMsg,
    };
  }
}
