import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import {
  buildCompanyBranchDirectory,
  type CompanyBranchDirectoryEntry,
  validateBranchDirectoryCaller,
} from "../core/stockTransfers";

export type { CompanyBranchDirectoryEntry };

function toMillis(raw: unknown): number {
  if (raw instanceof Timestamp) return raw.toMillis();
  if (typeof raw === "number" && Number.isFinite(raw)) return Math.trunc(raw);
  return 0;
}

/**
 * Read-only callable returning a company's active/non-deleted branch directory
 * metadata for authenticated tenant devices and staff (`TAS2-41`).
 */
export const listCompanyBranches = onCall(
  { region: REGION, enforceAppCheck: shouldEnforceAppCheck() },
  async (request): Promise<{ branches: CompanyBranchDirectoryEntry[] }> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }

    const token = request.auth.token as Record<string, unknown>;
    const companyId = typeof token.cid === "string" ? token.cid.trim() : "";
    const role = typeof token.role === "string" ? token.role : "";
    const subjectId =
      role === "device"
        ? typeof token.did === "string"
          ? token.did.trim()
          : ""
        : typeof token.mid === "string"
          ? token.mid.trim()
          : "";
    if (!companyId || !subjectId) {
      throw new HttpsError("permission-denied", "Missing tenant claims.");
    }

    const db = getFirestore();
    const subjectCol = role === "device" ? "devices" : "members";
    const [companySnap, subjectSnap] = await Promise.all([
      db.doc(`companies/${companyId}`).get(),
      db.doc(`companies/${companyId}/${subjectCol}/${subjectId}`).get(),
    ]);
    const check = validateBranchDirectoryCaller({
      companyExists: companySnap.exists,
      companyData: companySnap.exists
        ? (companySnap.data() as Record<string, unknown>)
        : undefined,
      role,
      deviceExists: role === "device" ? subjectSnap.exists : undefined,
      deviceData:
        role === "device" && subjectSnap.exists
          ? (subjectSnap.data() as Record<string, unknown>)
          : undefined,
      memberExists: role !== "device" ? subjectSnap.exists : undefined,
      memberData:
        role !== "device" && subjectSnap.exists
          ? (subjectSnap.data() as Record<string, unknown>)
          : undefined,
    });
    if (!check.ok) {
      throw new HttpsError(check.code, check.message);
    }

    const snap = await db.collection(`companies/${companyId}/branches`).get();
    return {
      branches: buildCompanyBranchDirectory(
        snap.docs.map((doc) => ({
          id: doc.id,
          data: doc.data() as Record<string, unknown>,
        })),
        toMillis
      ),
    };
  }
);
