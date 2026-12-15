import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { requireCallerPermission } from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import {
  enforceCatalogIntegrityGuards,
  enforceSecondaryMasterGuards,
  MASTER_COLLECTION_SPECS,
  type MasterCollection,
  parseUpsertMasterRequest,
  resolveNextRevision,
} from "../core/upsertMasterLogic";

function extractRequestedCollection(rawData: unknown): MasterCollection {
  if (typeof rawData !== "object" || rawData === null || Array.isArray(rawData)) {
    throw new HttpsError("invalid-argument", "upsertMaster payload must be an object.");
  }
  const collection = (rawData as Record<string, unknown>).collection;
  if (
    typeof collection !== "string" ||
    !(collection in MASTER_COLLECTION_SPECS)
  ) {
    throw new HttpsError(
      "invalid-argument",
      `Unsupported or disallowed master collection: '${String(collection)}'.`
    );
  }
  return collection as MasterCollection;
}

/**
 * Authorized reference-data write callable (`sync-strategy §4`, `core-schema §1.8`,
 * `docs/plan/steps/05-sync-engine.md` PR B, `TAS2-78`).
 *
 * Clients never write Firestore directly; all master/reference mutations flow
 * through `upsertMaster`, which enforces module + role permissions, optimistic
 * concurrency (`expectedRevision`), monotonic `revision + 1`, server
 * `updatedAt`, and tombstone deletes (`deletedAt`).
 */
export const upsertMaster = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const requestedCollection = extractRequestedCollection(request.data);
    const spec = MASTER_COLLECTION_SPECS[requestedCollection];

    const db = getFirestore();
    const caller = await requireCallerPermission({
      db,
      authContext: request.auth
        ? {
            uid: request.auth.uid,
            token: request.auth.token as Record<string, unknown>,
          }
        : undefined,
      permission: spec.permission,
    });

    const parsed = parseUpsertMasterRequest(request.data, caller.companyId);

    const docPath =
      parsed.collection === "company"
        ? `companies/${caller.companyId}`
        : `companies/${caller.companyId}/${parsed.collection}/${parsed.id}`;
    const docRef = db.doc(docPath);

    const nextRevision = await db.runTransaction(async (tx) => {
      const snap = await tx.get(docRef);
      const exists = snap.exists;
      const existingData = exists ? (snap.data() as Record<string, unknown>) : undefined;
      const existingRevision =
        existingData && typeof existingData.revision === "number"
          ? existingData.revision
          : 0;

      enforceSecondaryMasterGuards({
        collection: parsed.collection,
        docId: parsed.id,
        incomingData: parsed.data,
        existingData,
        isDelete: parsed.delete,
        caller,
      });

      const revision = resolveNextRevision({
        exists,
        existingRevision,
        expectedRevision: parsed.expectedRevision,
        isDelete: parsed.delete,
      });

      // Enforce server-side referential & decimals-precision guards for
      // `categories` and `units` inside the same Firestore transaction (`TAS2-9`).
      if (parsed.collection === "categories" && parsed.delete) {
        const [prodRefs, childRefs] = await Promise.all([
          tx.get(
            db
              .collection(`companies/${caller.companyId}/products`)
              .where("categoryId", "==", parsed.id)
              .where("deletedAt", "==", null)
              .limit(1)
          ),
          tx.get(
            db
              .collection(`companies/${caller.companyId}/categories`)
              .where("parentId", "==", parsed.id)
              .where("deletedAt", "==", null)
              .limit(1)
          ),
        ]);
        enforceCatalogIntegrityGuards({
          collection: parsed.collection,
          isDelete: true,
          existingData,
          dependants: {
            referencedProductCount: prodRefs.size,
            childCategoryCount: childRefs.size,
          },
        });
      } else if (parsed.collection === "units") {
        const existingDecimals =
          typeof existingData?.decimals === "number" ? existingData.decimals : 0;
        const incomingDecimals =
          typeof parsed.data?.decimals === "number"
            ? parsed.data.decimals
            : existingDecimals;
        const needsUnitRefCheck =
          parsed.delete || (exists && incomingDecimals < existingDecimals);
        if (needsUnitRefCheck) {
          const prodRefs = await tx.get(
            db
              .collection(`companies/${caller.companyId}/products`)
              .where("baseUnitId", "==", parsed.id)
              .where("deletedAt", "==", null)
              .limit(1)
          );
          enforceCatalogIntegrityGuards({
            collection: parsed.collection,
            isDelete: parsed.delete,
            incomingData: parsed.data,
            existingData,
            dependants: {
              referencedProductCount: prodRefs.size,
              childCategoryCount: 0,
            },
          });
        }
      }

      const now = FieldValue.serverTimestamp();

      if (parsed.delete) {
        tx.update(docRef, {
          revision,
          deletedAt: now,
          updatedAt: now,
          updatedBy: caller.memberId,
        });
        return revision;
      }

      if (parsed.collection === "company") {
        if (!exists) {
          throw new HttpsError("not-found", "Company document not found.");
        }
        tx.update(docRef, {
          ...parsed.data,
          revision,
          updatedAt: now,
          updatedBy: caller.memberId,
        });
        return revision;
      }

      const payloadToWrite: Record<string, unknown> = {
        ...parsed.data,
        id: parsed.id,
        companyId: caller.companyId,
        revision,
        deletedAt: null,
        updatedAt: now,
        updatedBy: caller.memberId,
      };

      // Server-computed weighted-average costPrice on products is never
      // writable by clients (`core-schema §3.3 & §5.3`).
      if (parsed.collection === "products") {
        payloadToWrite.costPrice =
          exists && typeof existingData?.costPrice === "number"
            ? existingData.costPrice
            : 0;
      }

      if (exists) {
        payloadToWrite.createdAt = existingData?.createdAt ?? now;
        tx.set(docRef, payloadToWrite);
      } else {
        payloadToWrite.createdAt = now;
        tx.create(docRef, payloadToWrite);
      }

      return revision;
    });

    return {
      collection: parsed.collection,
      id: parsed.id,
      revision: nextRevision,
      deleted: parsed.delete,
    };
  }
);
