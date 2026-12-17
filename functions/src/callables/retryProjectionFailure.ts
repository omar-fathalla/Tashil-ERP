import { getFirestore } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { retryProjectionFailureCore } from "../core/adminOperationsCore";
import { REGION, shouldEnforceAppCheck } from "../core/config";

/**
 * Retries or dismisses a stuck projector failure
 * (`companies/{cid}/projectionFailures/{id}`) and writes an audit log entry
 * (`docs/plan/steps/16-full-admin.md`).
 */
export const retryProjectionFailure = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) =>
    retryProjectionFailureCore(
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
