import type { Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { requireCallerPermission } from "./claims";
import { isValidUlid } from "./ulid";

export interface OperationsActor {
  readonly companyId: string;
  readonly actorMemberId: string;
  readonly uid: string;
}

/**
 * Authorizes an admin operations caller (`resolveDeadLetter`,
 * `retryProjectionFailure`).
 *
 * Allowed callers:
 * - Super admin (`sa === true`) on any existing active company (even if they
 *   hold a `mid` claim in a different company).
 * - Active company `owner` or member with `admin.settings` permission.
 */
export async function authorizeOperationsCaller(
  db: Firestore,
  auth: { uid: string; token: Record<string, unknown> } | undefined,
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
