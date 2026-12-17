import { getFirestore } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { upsertEtaSettingsCore } from "../core/etaWorkerCore";

/**
 * Authorized callable for configuring company ETA e-Receipt settings and
 * POS Secret Manager references (`docs/eta.md` §4.1, `TAS2-42`).
 */
export const upsertEtaSettings = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) =>
    upsertEtaSettingsCore(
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
