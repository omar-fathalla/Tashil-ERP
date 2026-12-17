import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { REGION, shouldEnforceAppCheck } from "../core/config";

export interface CompanyBranchDirectoryEntry {
  readonly id: string;
  readonly name: string;
  readonly code: string;
  readonly kind: string;
  readonly isActive: boolean;
  readonly revision: number;
  readonly createdAtMs: number;
  readonly updatedAtMs: number;
}

function toMillis(raw: unknown): number {
  if (raw instanceof Timestamp) return raw.toMillis();
  if (typeof raw === "number" && Number.isFinite(raw)) return Math.trunc(raw);
  return 0;
}

/**
 * Read-only callable returning a company's active/non-deleted branch directory
 * metadata (`id`, `name`, `code`, `kind`, `isActive`, `revision`, timestamps)
 * for authenticated tenant devices and staff (`TAS2-41`).
 *
 * Keeps `firestore.rules` strictly branch-scoped on `/branches/{branchId}`
 * while allowing devices in Branch A to pick Branch B as an inter-branch
 * transfer destination and display sibling branch names cleanly.
 */
export const listCompanyBranches = onCall(
  { region: REGION, enforceAppCheck: shouldEnforceAppCheck() },
  async (request): Promise<{ branches: CompanyBranchDirectoryEntry[] }> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }

    const token = request.auth.token as Record<string, unknown>;
    const companyId = typeof token.cid === "string" ? token.cid.trim() : "";
    if (!companyId) {
      throw new HttpsError("permission-denied", "Missing company claim.");
    }

    const db = getFirestore();
    const companySnap = await db.doc(`companies/${companyId}`).get();
    if (!companySnap.exists) {
      throw new HttpsError("not-found", "Company does not exist.");
    }
    const companyData = companySnap.data() as Record<string, unknown>;
    if (companyData.status !== "active") {
      throw new HttpsError("permission-denied", "Company is not active.");
    }

    const role = typeof token.role === "string" ? token.role : "";
    if (role === "device") {
      const deviceId = typeof token.did === "string" ? token.did.trim() : "";
      if (!deviceId) {
        throw new HttpsError("permission-denied", "Missing device claim.");
      }
      const deviceSnap = await db
        .doc(`companies/${companyId}/devices/${deviceId}`)
        .get();
      if (!deviceSnap.exists) {
        throw new HttpsError("permission-denied", "Device not registered.");
      }
      const deviceData = deviceSnap.data() as Record<string, unknown>;
      if (
        deviceData.status !== "active" ||
        deviceData.immediateLockout === true
      ) {
        throw new HttpsError("permission-denied", "Device is not active.");
      }
    } else {
      const memberId = typeof token.mid === "string" ? token.mid.trim() : "";
      if (!memberId) {
        throw new HttpsError("permission-denied", "Missing member claim.");
      }
      const memberSnap = await db
        .doc(`companies/${companyId}/members/${memberId}`)
        .get();
      if (!memberSnap.exists) {
        throw new HttpsError("permission-denied", "Member not found.");
      }
      const memberData = memberSnap.data() as Record<string, unknown>;
      if (
        memberData.status !== "active" ||
        (memberData.deletedAt !== null && memberData.deletedAt !== undefined)
      ) {
        throw new HttpsError("permission-denied", "Member is not active.");
      }
    }

    const snap = await db.collection(`companies/${companyId}/branches`).get();
    const branches: CompanyBranchDirectoryEntry[] = [];
    for (const doc of snap.docs) {
      const d = doc.data() as Record<string, unknown>;
      if (d.deletedAt !== null && d.deletedAt !== undefined) continue;
      branches.push({
        id: doc.id,
        name: typeof d.name === "string" ? d.name : doc.id,
        code: typeof d.code === "string" ? d.code : "",
        kind: typeof d.kind === "string" ? d.kind : "store",
        isActive: d.isActive !== false,
        revision:
          typeof d.revision === "number" && Number.isSafeInteger(d.revision)
            ? d.revision
            : 1,
        createdAtMs: toMillis(d.createdAt),
        updatedAtMs: toMillis(d.updatedAt),
      });
    }

    branches.sort((a, b) => a.name.localeCompare(b.name));
    return { branches };
  }
);
