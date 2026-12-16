import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { requireCallerPermission } from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import {
  buildBarcodeConflictDetails,
  buildProductBarcodeDocPayload,
  findConflictingBarcodeOwnerId,
  isActiveConflictOwnerProduct,
  isActiveFirestoreDoc,
  type OfflineProductBarcode,
} from "../core/productsOffline";
import {
  buildPriceChangeLogEntries,
  enforceBarcodeUniquenessGuard,
  enforceCatalogIntegrityGuards,
  enforceSecondaryMasterGuards,
  MASTER_COLLECTION_SPECS,
  type MasterCollection,
  parseUpsertMasterRequest,
  resolveNextRevision,
} from "../core/upsertMasterLogic";
import { nextUlid } from "../core/ulid";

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

      // Enforce company-wide barcode uniqueness inside the transaction (`TAS2-8`, `TAS2-116`).
      if (parsed.collection === "productBarcodes" && !parsed.delete) {
        let existingProductName: string | undefined;
        let existingSellingPrice: number | undefined;
        let skipGuardForDeletedOwner = false;
        const incomingProductId = String(parsed.data?.productId ?? "");
        const existingProductId =
          typeof existingData?.productId === "string"
            ? existingData.productId
            : "";
        if (
          isActiveFirestoreDoc(exists, existingData) &&
          existingProductId.length > 0 &&
          (existingProductId !== incomingProductId ||
            parsed.expectedRevision === undefined)
        ) {
          const existingProdSnap = await tx.get(
            db.doc(
              `companies/${caller.companyId}/products/${existingProductId}`
            )
          );
          const ownerData = existingProdSnap.exists
            ? (existingProdSnap.data() as Record<string, unknown>)
            : undefined;
          if (
            existingProductId !== incomingProductId &&
            !isActiveConflictOwnerProduct(existingProdSnap.exists, ownerData)
          ) {
            // Deleted or missing owner product must not block reclaiming the barcode.
            skipGuardForDeletedOwner = true;
          } else {
            const conflictInfo = buildBarcodeConflictDetails({
              barcode: parsed.id,
              existingProductId,
              existingProductData: ownerData,
            });
            existingProductName = conflictInfo.existingProductName;
            existingSellingPrice = conflictInfo.existingSellingPrice;
          }
        }
        if (!skipGuardForDeletedOwner) {
          enforceBarcodeUniquenessGuard({
            barcode: parsed.id,
            exists,
            existingData,
            incomingProductId,
            expectedRevision: parsed.expectedRevision,
            existingProductName,
            existingSellingPrice,
          });
        }
      }

      // Optional atomic barcode registration when creating/updating a product
      // (`TAS2-116`): read & verify every barcode inside the same transaction
      // before writing `products/{id}` so a conflict leaves zero orphan writes.
      const inlineBarcodes: readonly OfflineProductBarcode[] =
        parsed.collection === "products" &&
        !parsed.delete &&
        Array.isArray(parsed.data?.barcodes)
          ? (parsed.data!.barcodes as OfflineProductBarcode[])
          : [];
      const inlineBarcodeSnaps: Array<{
        entry: OfflineProductBarcode;
        ref: FirebaseFirestore.DocumentReference;
        exists: boolean;
        data?: Record<string, unknown>;
      }> = [];
      for (const entry of inlineBarcodes) {
        const bcRef = db.doc(
          `companies/${caller.companyId}/productBarcodes/${entry.barcode}`
        );
        const bcSnap = await tx.get(bcRef);
        const bcData = bcSnap.exists
          ? (bcSnap.data() as Record<string, unknown>)
          : undefined;
        const ownerProductId = findConflictingBarcodeOwnerId({
          exists: bcSnap.exists,
          data: bcData,
          targetProductId: parsed.id,
        });
        if (ownerProductId !== null) {
          const ownerProdSnap =
            ownerProductId.length > 0
              ? await tx.get(
                  db.doc(
                    `companies/${caller.companyId}/products/${ownerProductId}`
                  )
                )
              : null;
          const ownerData = ownerProdSnap?.exists
            ? (ownerProdSnap.data() as Record<string, unknown>)
            : undefined;
          if (
            isActiveConflictOwnerProduct(
              ownerProdSnap?.exists ?? false,
              ownerData
            )
          ) {
            const conflictInfo = buildBarcodeConflictDetails({
              barcode: entry.barcode,
              existingProductId: ownerProductId,
              existingProductData: ownerData,
            });
            enforceBarcodeUniquenessGuard({
              barcode: entry.barcode,
              exists: true,
              existingData: bcData,
              incomingProductId: parsed.id,
              existingProductName: conflictInfo.existingProductName,
              existingSellingPrice: conflictInfo.existingSellingPrice,
            });
          }
        }
        inlineBarcodeSnaps.push({
          entry,
          ref: bcRef,
          exists: bcSnap.exists,
          data: bcData,
        });
      }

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
      const priceLogs = buildPriceChangeLogEntries({
        collection: parsed.collection,
        docId: parsed.id,
        exists,
        existingData,
        incomingData: parsed.data,
        isDelete: parsed.delete,
        revision,
      });

      const writePriceLogs = () => {
        for (const entry of priceLogs) {
          const logId = nextUlid();
          const logRef = db.doc(
            `companies/${caller.companyId}/priceChangeLogs/${logId}`
          );
          tx.create(logRef, {
            id: logId,
            companyId: caller.companyId,
            productId: entry.productId,
            branchId: entry.branchId,
            productUnitId: entry.productUnitId,
            scope: entry.scope,
            oldPrice: entry.oldPrice,
            newPrice: entry.newPrice,
            sourceCollection: entry.sourceCollection,
            sourceRevision: entry.sourceRevision,
            changedBy: caller.memberId,
            changedAt: now,
          });
        }
      };

      if (parsed.delete) {
        tx.update(docRef, {
          revision,
          deletedAt: now,
          updatedAt: now,
          updatedBy: caller.memberId,
        });
        if (parsed.collection === "offers") {
          const revRef = db.doc(
            `companies/${caller.companyId}/offers/${parsed.id}/revisions/${revision}`
          );
          tx.create(revRef, {
            ...(existingData ?? {}),
            id: parsed.id,
            companyId: caller.companyId,
            revision,
            isActive: false,
            deletedAt: now,
            updatedAt: now,
            updatedBy: caller.memberId,
          });
        }
        writePriceLogs();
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
      // writable by clients (`core-schema §3.3 & §5.3`). Inline `barcodes`
      // are stored in `productBarcodes/{barcode}`, never inside `products/{id}`.
      // Also preserve `payloadHash` from offline `product_create` so late
      // outbox retries after an online edit still ACK as `duplicate`.
      if (parsed.collection === "products") {
        delete payloadToWrite.barcodes;
        payloadToWrite.costPrice =
          exists && typeof existingData?.costPrice === "number"
            ? existingData.costPrice
            : 0;
        if (exists && typeof existingData?.payloadHash === "string") {
          payloadToWrite.payloadHash = existingData.payloadHash;
        }
      }

      // Preserve system marker and original offline creation payloadHash on
      // customers so cash-customer protection and late `customer_create`
      // outbox retries remain idempotent (`Step 08`).
      if (parsed.collection === "customers" && exists && existingData) {
        if (existingData.isSystem === true) {
          payloadToWrite.isSystem = true;
        }
        if (typeof existingData.payloadHash === "string") {
          payloadToWrite.payloadHash = existingData.payloadHash;
        }
      }

      if (exists) {
        payloadToWrite.createdAt = existingData?.createdAt ?? now;
        tx.set(docRef, payloadToWrite);
      } else {
        payloadToWrite.createdAt = now;
        tx.create(docRef, payloadToWrite);
      }

      // Persist an immutable revision snapshot for every offer create/edit so
      // offline POS sales referencing an older `offerRevision` can always be
      // verified authoritatively even if the offer is later edited, disabled,
      // shortened, or deleted (`TAS2-38`).
      if (parsed.collection === "offers") {
        const revRef = db.doc(
          `companies/${caller.companyId}/offers/${parsed.id}/revisions/${revision}`
        );
        tx.create(revRef, payloadToWrite);
      }

      for (const bc of inlineBarcodeSnaps) {
        const bcPayload = buildProductBarcodeDocPayload({
          companyId: caller.companyId,
          productId: parsed.id,
          entry: bc.entry,
          exists: bc.exists,
          existingData: bc.data,
          actorMemberId: caller.memberId,
          now,
        });
        if (bc.exists) {
          tx.set(bc.ref, bcPayload);
        } else {
          tx.create(bc.ref, bcPayload);
        }
      }

      writePriceLogs();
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
