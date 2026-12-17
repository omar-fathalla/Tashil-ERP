import { getFirestore } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { resolveDeadLetterCore } from "../core/adminOperationsCore";
import { REGION, shouldEnforceAppCheck } from "../core/config";

/**
 * Resolves a sync dead letter (`companies/{cid}/syncDeadLetters/{id}`) and
 * records an immutable audit trail entry (`TAS2-73` AC #2).
 */
export const resolveDeadLetter = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) =>
    resolveDeadLetterCore(
      getFirestore(),
      request.auth
        ? {
            uid: request.auth.uid,
            token: request.auth.token as Record<string, unknown>,
          }
        : undefined,
      request.data
    )
);
