import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { authorizeOperationsCaller } from "../core/operationsAuth";
import { isValidUlid, nextUlid } from "../core/ulid";

const ResolveDeadLetterSchema = z.object({
  companyId: z
    .string()
    .refine(isValidUlid, "companyId must be a valid ULID.")
    .optional(),
  deadLetterId: z.string().trim().min(1).max(160),
  resolutionNote: z.string().trim().max(500).optional(),
});

/**
 * Resolves a sync dead letter (`companies/{cid}/syncDeadLetters/{id}`) and
 * records an immutable audit trail entry (`TAS2-73` AC #2).
 *
 * Clients never write Firestore directly; resolution flows exclusively through
 * this callable.
 */
export const resolveDeadLetter = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const parsed = ResolveDeadLetterSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid resolveDeadLetter payload.",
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
);
