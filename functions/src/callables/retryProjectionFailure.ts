import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { authorizeOperationsCaller } from "../core/operationsAuth";
import { isValidUlid, nextUlid } from "../core/ulid";
import { formatProjectionError } from "../projector/errorClassification";
import { projectDeviceDocumentCore } from "../projector/projectorEngine";
import { isProjectedCollection } from "../projector/registry";

const RetryProjectionFailureSchema = z.object({
  companyId: z
    .string()
    .refine(isValidUlid, "companyId must be a valid ULID.")
    .optional(),
  failureId: z.string().trim().min(1).max(200),
  action: z.enum(["retry", "dismiss"]).default("retry"),
  note: z.string().trim().max(500).optional(),
});

/**
 * Retries or dismisses a stuck projector failure
 * (`companies/{cid}/projectionFailures/{id}`) and writes an audit log entry
 * (`docs/plan/steps/16-full-admin.md`, `TAS2-73`).
 */
export const retryProjectionFailure = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const parsed = RetryProjectionFailureSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid retryProjectionFailure payload.",
        parsed.error.flatten()
      );
    }

    const db = getFirestore();
    const actor = await authorizeOperationsCaller(
      db,
      request.auth
        ? {
            uid: request.auth.uid,
            token: request.auth.token as Record<string, unknown>,
          }
        : undefined,
      parsed.data.companyId
    );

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
        status: "resolved" as const,
        resolved: true,
        outcome: "already_resolved" as const,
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
        status: "resolved" as const,
        resolved: true,
        outcome: "dismissed" as const,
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
        status: "failed" as const,
        resolved: false,
        outcome: "source_missing" as const,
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
        status: resolved ? ("resolved" as const) : ("failed" as const),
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
        status: "failed" as const,
        resolved: false,
        outcome: "error" as const,
        errorMessage: errMsg,
      };
    }
  }
);
