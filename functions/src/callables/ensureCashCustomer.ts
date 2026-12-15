import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { requireCallerPermission } from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { buildCashCustomerDoc, CASH_CUSTOMER_ID } from "../core/parties";
import { PERMISSIONS } from "../core/permissions";
import { isValidUlid } from "../core/ulid";

const EnsureCashCustomerSchema = z
  .object({
    companyId: z
      .string()
      .trim()
      .refine(isValidUlid, "companyId must be a valid ULID.")
      .optional(),
  })
  .optional();

interface EnsureOneResult {
  companyId: string;
  customerId: string;
  action: "created" | "restored" | "exists";
  revision: number;
}

async function ensureForCompany(
  db: FirebaseFirestore.Firestore,
  companyId: string,
  actorId: string
): Promise<EnsureOneResult> {
  const companyRef = db.doc(`companies/${companyId}`);
  const cashRef = db.doc(`companies/${companyId}/customers/${CASH_CUSTOMER_ID}`);

  return db.runTransaction(async (tx) => {
    const [companySnap, cashSnap] = await Promise.all([
      tx.get(companyRef),
      tx.get(cashRef),
    ]);
    if (!companySnap.exists) {
      throw new HttpsError("not-found", `Company '${companyId}' not found.`);
    }

    const now = FieldValue.serverTimestamp();
    if (!cashSnap.exists) {
      tx.create(
        cashRef,
        buildCashCustomerDoc({ companyId, actorId, now })
      );
      return {
        companyId,
        customerId: CASH_CUSTOMER_ID,
        action: "created" as const,
        revision: 1,
      };
    }

    const existing = cashSnap.data() as Record<string, unknown>;
    const existingRevision =
      typeof existing.revision === "number" ? existing.revision : 1;
    const needsRestore =
      existing.deletedAt !== null ||
      existing.isActive !== true ||
      existing.isSystem !== true ||
      (typeof existing.creditLimit === "number" && existing.creditLimit > 0);

    if (needsRestore) {
      const nextRevision = existingRevision + 1;
      tx.update(cashRef, {
        isActive: true,
        isSystem: true,
        creditLimit: 0,
        deletedAt: null,
        revision: nextRevision,
        updatedAt: now,
        updatedBy: actorId,
      });
      return {
        companyId,
        customerId: CASH_CUSTOMER_ID,
        action: "restored" as const,
        revision: nextRevision,
      };
    }

    return {
      companyId,
      customerId: CASH_CUSTOMER_ID,
      action: "exists" as const,
      revision: existingRevision,
    };
  });
}

/**
 * Idempotent migration callable ensuring every existing company has its system
 * default Cash Customer (`عميل نقدي`, `Step 08 Task 2`, `TAS2-29`).
 *
 * - Super admins may omit `companyId` to backfill all companies, or target a
 *   specific `companyId`.
 * - Company members with `parties.edit` may call it for their own company.
 */
export const ensureCashCustomer = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }

    const parsed = EnsureCashCustomerSchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid ensureCashCustomer payload.",
        parsed.error.flatten()
      );
    }

    const db = getFirestore();
    const isSuperAdmin = request.auth.token.sa === true;
    const requestedCompanyId = parsed.data?.companyId;

    if (isSuperAdmin) {
      if (requestedCompanyId) {
        const result = await ensureForCompany(
          db,
          requestedCompanyId,
          request.auth.uid
        );
        return { migrated: [result] };
      }

      const companiesSnap = await db.collection("companies").get();
      const migrated: EnsureOneResult[] = [];
      for (const docSnap of companiesSnap.docs) {
        migrated.push(await ensureForCompany(db, docSnap.id, request.auth.uid));
      }
      return { migrated };
    }

    const caller = await requireCallerPermission({
      db,
      authContext: {
        uid: request.auth.uid,
        token: request.auth.token as Record<string, unknown>,
      },
      permission: PERMISSIONS.partiesEdit,
    });

    if (requestedCompanyId && requestedCompanyId !== caller.companyId) {
      throw new HttpsError(
        "permission-denied",
        "Cannot migrate cash customer for another company."
      );
    }

    const result = await ensureForCompany(db, caller.companyId, caller.memberId);
    return { migrated: [result] };
  }
);
