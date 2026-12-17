import { getFirestore } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { retryEtaDocumentCore } from "../core/etaWorkerCore";

/**
 * Authorized callable for re-queuing or retrying a failed ETA e-Receipt
 * document (with optional forced POS OAuth token refresh after an ETA Late
 * Submission Request, `docs/eta.md` §3.5 & §4.2, `TAS2-42`).
 */
export const retryEtaDocument = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) =>
    retryEtaDocumentCore(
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
