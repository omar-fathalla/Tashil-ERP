import {
  FieldValue,
  getFirestore,
  Timestamp,
} from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import {
  AUDIT_LOG_DOC_TYPE,
  validateAuditLogDocumentPayload,
} from "../core/auditLogs";
import { getEnabledCompanyModules } from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import { HASH_VERSION, SERVER_ONLY_FIELDS } from "../core/canonicalJson";
import {
  authorizeStockTransferActor,
  validateStockTransferPayload,
  validateTransferReceiptAgainstSource,
  validateTransferReceiptPayload,
} from "../core/stockTransfers";
import {
  authorizeInventoryDocumentActor,
  isInventoryDocumentCollection,
  validateInventoryDocumentPayload,
} from "../core/inventory";
import {
  authorizeOfflineCustomerActor,
  validateOfflineCustomerCreate,
} from "../core/parties";
import {
  authorizeOfflineProductActor,
  buildBarcodeConflictDeadLetterDoc,
  buildBarcodeConflictDetails,
  buildProductBarcodeDocPayload,
  findConflictingBarcodeOwnerId,
  isActiveConflictOwnerProduct,
  type OfflineProductBarcode,
  validateOfflineProductCreate,
} from "../core/productsOffline";
import {
  authorizeReceivingActor,
  isReceivingDocumentCollection,
  validatePurchaseReturnTarget,
  validatePurchaseVoidTarget,
  validateReceivingDocumentPayload,
} from "../core/receiving";
import {
  offerRevisionKey,
  type OfferReviewFlag,
  type OfferVerificationStatus,
  validateSaleOffers,
} from "../core/offers";
import {
  authorizeSaleActor,
  authorizeSaleReturnActor,
  computeDiscountBp,
  detectCatalogPriceOverride,
  extractScalePriceBarcodeConfig,
  isPosDocumentCollection,
  validatePosDocumentPayload,
  validateSaleReturnTarget,
  validateScalePriceCatalogLines,
} from "../core/sales";
import {
  authorizeCashMovementActor,
  authorizeShiftActor,
  isShiftDocumentCollection,
  validateCashMovementTarget,
  validateShiftCloseTarget,
  validateShiftDocumentPayload,
} from "../core/shifts";
import {
  classifyFirestoreTransactionError,
  computeDocumentFlags,
  evaluateDeviceSyncProgress,
  extractDeviceClaims,
  parseSyncPushBatch,
  type ReceivedSyncDocProgress,
  type SyncPushFlag,
  type SyncPushItemResult,
  validateSyncPushItem,
} from "../core/syncPushLogic";
import {
  authorizeExpenseActor,
  validateExpenseDrawerShiftTarget,
  validateExpensePayload,
  validateExpenseVoidTarget,
} from "../core/expenses";
import {
  authorizeVoucherActor,
  validateVoucherCashShiftTarget,
  validateVoucherPayload,
  validateVoucherVoidTarget,
} from "../core/vouchers";
import { nextUlid } from "../core/ulid";

function timestampToMillis(value: unknown): number | null {
  if (value instanceof Timestamp) {
    return value.toMillis();
  }
  if (typeof value === "number" && Number.isFinite(value)) {
    return Math.trunc(value);
  }
  return null;
}

function sanitizeClientPayload(
  payload: Record<string, unknown>
): Record<string, unknown> {
  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(payload)) {
    if (SERVER_ONLY_FIELDS.has(key)) continue;
    clean[key] = value;
  }
  return clean;
}

function readExistingFlags(data: Record<string, unknown>): SyncPushFlag[] {
  if (!Array.isArray(data.flags)) return [];
  return data.flags.filter((f): f is SyncPushFlag => typeof f === "string");
}

/**
 * Device-to-cloud immutable document push callable (`sync-strategy §3`, `§10`,
 * `§11.3`, `docs/plan/steps/05-sync-engine.md` PR A, `TAS2-32`).
 *
 * Accepts an ordered batch of up to 20 immutable documents from an activated
 * POS device, verifies canonical JSON (`hash_v1`) SHA-256 integrity, and
 * commits each document in its own minimal Firestore transaction (never
 * touching projections such as `stockLevels` or `dailySummaries`).
 */
export const syncPush = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    const claims = extractDeviceClaims(
      request.auth
        ? {
            uid: request.auth.uid,
            token: request.auth.token as Record<string, unknown>,
          }
        : undefined
    );

    const batch = parseSyncPushBatch(request.data);
    const db = getFirestore();
    const companyRef = db.doc(`companies/${claims.companyId}`);
    const deviceRef = db.doc(
      `companies/${claims.companyId}/devices/${claims.deviceId}`
    );

    const [companySnap, deviceSnap, enabledModulesList] = await Promise.all([
      companyRef.get(),
      deviceRef.get(),
      getEnabledCompanyModules(db, claims.companyId),
    ]);

    if (!companySnap.exists) {
      throw new HttpsError("not-found", "Company not found.");
    }
    const companyData = companySnap.data()!;
    if (companyData.status !== "active") {
      throw new HttpsError(
        "failed-precondition",
        `Company is ${String(companyData.status)}; sync push is blocked.`
      );
    }

    if (!deviceSnap.exists) {
      throw new HttpsError("permission-denied", "Device record not found.");
    }
    const deviceData = deviceSnap.data()!;
    const deviceStatus = String(deviceData.status ?? "");
    if (deviceData.branchId !== claims.branchId) {
      throw new HttpsError(
        "permission-denied",
        "Device branch claim does not match registered device branch."
      );
    }
    if (deviceData.immediateLockout === true) {
      throw new HttpsError(
        "permission-denied",
        "Device is immediately locked out."
      );
    }
    if (deviceStatus !== "active" && deviceStatus !== "revoked") {
      throw new HttpsError(
        "permission-denied",
        `Device status '${deviceStatus}' cannot push documents.`
      );
    }

    const deviceRevokedAtMs =
      deviceStatus === "revoked"
        ? timestampToMillis(deviceData.revokedAt) ?? 0
        : null;
    const deviceInvoicePrefix =
      typeof deviceData.invoicePrefix === "string"
        ? deviceData.invoicePrefix.trim().toUpperCase()
        : "";
    const enabledModules = new Set(enabledModulesList);
    const serverNowMs = Date.now();

    const results: SyncPushItemResult[] = [];
    const receivedDocs: ReceivedSyncDocProgress[] = [];
    const alertEvents: Array<{
      action: string;
      targetType: string;
      targetId: string;
      details: Record<string, unknown>;
    }> = [];

    let lastValidDeviceTimeMs: number | undefined;

    for (const rawItem of batch.docs) {
      const validation = validateSyncPushItem(rawItem, {
        deviceId: claims.deviceId,
        branchId: claims.branchId,
        enabledModules,
      });

      if (!validation.ok) {
        results.push({
          seq: validation.seq,
          status: "failed",
          reason: validation.reason,
        });
        if (validation.seq > 0) {
          receivedDocs.push({ seq: validation.seq, status: "failed" });
        }
        continue;
      }

      const item = validation.item;
      lastValidDeviceTimeMs = item.deviceTime;

      const docRef = db.doc(
        `companies/${claims.companyId}/${item.collection}/${item.docId}`
      );
      const docNumberRef = item.printedNumber
        ? db.doc(
            `companies/${claims.companyId}/documentNumbers/${item.printedNumber}`
          )
        : null;
      const deadLetterRef = db.doc(
        `companies/${claims.companyId}/syncDeadLetters/${claims.deviceId}_${item.seq}`
      );

      let txOutcome: SyncPushItemResult;
      try {
        txOutcome = await db.runTransaction(async (tx) => {
          const docSnap = await tx.get(docRef);
          const docNumberSnap = docNumberRef ? await tx.get(docNumberRef) : null;

          if (!docSnap.exists) {
            const duplicateNumber =
              docNumberSnap !== null &&
              docNumberSnap.exists &&
              docNumberSnap.data()?.docId !== item.docId;

            const flags = computeDocumentFlags({
              docId: item.docId,
              deviceTimeMs: item.deviceTime,
              serverNowMs,
              deviceRevokedAtMs,
              duplicateNumber,
              payload: item.payload,
            });

            const nowTs = FieldValue.serverTimestamp();
            const cleanPayload = sanitizeClientPayload(item.payload);
            let docToWrite: Record<string, unknown>;
            const productBarcodesToWrite: Array<{
              entry: OfflineProductBarcode;
              ref: FirebaseFirestore.DocumentReference;
              exists: boolean;
              data?: Record<string, unknown>;
              actorMemberId: string;
            }> = [];
            let purchaseVoidLockToWrite: {
              ref: FirebaseFirestore.DocumentReference;
              data: Record<string, unknown>;
            } | null = null;
            let purchaseReturnProgressToWrite: {
              ref: FirebaseFirestore.DocumentReference;
              exists: boolean;
              data: Record<string, unknown>;
            } | null = null;
            let saleVoidLockToWrite: {
              ref: FirebaseFirestore.DocumentReference;
              data: Record<string, unknown>;
            } | null = null;
            let saleReturnProgressToWrite: {
              ref: FirebaseFirestore.DocumentReference;
              exists: boolean;
              data: Record<string, unknown>;
            } | null = null;
            let voucherVoidLockToWrite: {
              ref: FirebaseFirestore.DocumentReference;
              data: Record<string, unknown>;
            } | null = null;
            let expenseVoidLockToWrite: {
              ref: FirebaseFirestore.DocumentReference;
              data: Record<string, unknown>;
            } | null = null;
            let transferReceiptLockToWrite: {
              ref: FirebaseFirestore.DocumentReference;
              data: Record<string, unknown>;
            } | null = null;
            let saleOfferVerification: OfferVerificationStatus = "none";
            let saleOfferReviewFlags: readonly OfferReviewFlag[] = [];
            let saleOfferActorMemberId: string | null = null;
            let saleOfferBranchId: string | null = null;

            // Perform ALL actor-authorization reads BEFORE any `tx.create` write
            // (Firestore transactions require all reads before all writes).
            if (item.collection === "customers") {
              // Offline `customer_create` exception (`core-schema §4.1`,
              // `Step 08 Task 3`): authorize the `createdBy` member against
              // `parties.edit` (matching `upsertMaster`) inside the transaction
              // BEFORE creating the canonical reference doc (`revision = 1`).
              const checked = validateOfflineCustomerCreate(
                cleanPayload,
                item.docId
              );
              if (!checked.ok) {
                return {
                  seq: item.seq,
                  status: "failed" as const,
                  reason: checked.reason,
                };
              }

              const actorMemberId = checked.referenceFields.createdBy;
              const memberSnap = await tx.get(
                db.doc(`companies/${claims.companyId}/members/${actorMemberId}`)
              );
              const memberData = memberSnap.exists
                ? (memberSnap.data() as Record<string, unknown>)
                : undefined;
              const memberRoleId =
                typeof memberData?.roleId === "string"
                  ? memberData.roleId.trim()
                  : "";
              const roleSnap =
                memberSnap.exists && memberRoleId && memberRoleId !== "owner"
                  ? await tx.get(
                      db.doc(
                        `companies/${claims.companyId}/roles/${memberRoleId}`
                      )
                    )
                  : null;
              const authz = authorizeOfflineCustomerActor({
                memberExists: memberSnap.exists,
                memberData,
                roleExists: roleSnap?.exists ?? false,
                roleData: roleSnap?.exists
                  ? (roleSnap.data() as Record<string, unknown>)
                  : undefined,
                enabledModules: enabledModulesList,
              });
              if (!authz.ok) {
                return {
                  seq: item.seq,
                  status: "failed" as const,
                  reason: authz.reason,
                };
              }

              docToWrite = {
                ...checked.referenceFields,
                id: item.docId,
                companyId: claims.companyId,
                revision: 1,
                createdAt: nowTs,
                updatedAt: nowTs,
                deletedAt: null,
                updatedBy: actorMemberId,
                deviceId: claims.deviceId,
                deviceSeq: item.seq,
                deviceTime: Timestamp.fromMillis(item.deviceTime),
                deviceTimeMs: item.deviceTime,
                payloadHash: item.hash,
                prevHash: item.prevHash,
                hashVersion: HASH_VERSION,
                serverReceivedAt: nowTs,
                flags,
              };
            } else if (item.collection === "products") {
              // Offline `product_create` exception (Decision #23, `TAS2-116`):
              // authorize `createdBy` against `products.edit` (blocking
              // `cashier`) and verify every barcode atomically before writing.
              const checked = validateOfflineProductCreate(
                cleanPayload,
                item.docId
              );
              if (!checked.ok) {
                return {
                  seq: item.seq,
                  status: "failed" as const,
                  reason: checked.reason,
                };
              }

              const actorMemberId = checked.referenceFields.createdBy;
              const memberSnap = await tx.get(
                db.doc(`companies/${claims.companyId}/members/${actorMemberId}`)
              );
              const memberData = memberSnap.exists
                ? (memberSnap.data() as Record<string, unknown>)
                : undefined;
              const memberRoleId =
                typeof memberData?.roleId === "string"
                  ? memberData.roleId.trim()
                  : "";
              const roleSnap =
                memberSnap.exists && memberRoleId && memberRoleId !== "owner"
                  ? await tx.get(
                      db.doc(
                        `companies/${claims.companyId}/roles/${memberRoleId}`
                      )
                    )
                  : null;
              const authz = authorizeOfflineProductActor({
                memberExists: memberSnap.exists,
                memberData,
                roleExists: roleSnap?.exists ?? false,
                roleData: roleSnap?.exists
                  ? (roleSnap.data() as Record<string, unknown>)
                  : undefined,
                enabledModules: enabledModulesList,
              });
              if (!authz.ok) {
                return {
                  seq: item.seq,
                  status: "failed" as const,
                  reason: authz.reason,
                };
              }

              // Read every barcode doc BEFORE any write; if any active barcode
              // belongs to another product, reject with typed conflict details
              // and do NOT silently overwrite or create an orphan product.
              for (const entry of checked.barcodes) {
                const bcRef = db.doc(
                  `companies/${claims.companyId}/productBarcodes/${entry.barcode}`
                );
                const bcSnap = await tx.get(bcRef);
                const bcData = bcSnap.exists
                  ? (bcSnap.data() as Record<string, unknown>)
                  : undefined;
                const ownerProductId = findConflictingBarcodeOwnerId({
                  exists: bcSnap.exists,
                  data: bcData,
                  targetProductId: item.docId,
                });
                if (ownerProductId !== null) {
                  const ownerProdSnap =
                    ownerProductId.length > 0
                      ? await tx.get(
                          db.doc(
                            `companies/${claims.companyId}/products/${ownerProductId}`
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
                    const conflict = buildBarcodeConflictDetails({
                      barcode: entry.barcode,
                      existingProductId: ownerProductId,
                      existingProductData: ownerData,
                    });
                    tx.set(
                      deadLetterRef,
                      buildBarcodeConflictDeadLetterDoc({
                        companyId: claims.companyId,
                        deviceId: claims.deviceId,
                        branchId: claims.branchId,
                        seq: item.seq,
                        collection: item.collection,
                        docId: item.docId,
                        conflict,
                        incomingHash: item.hash,
                        incomingPayload: cleanPayload,
                        deviceTime: Timestamp.fromMillis(item.deviceTime),
                        deviceTimeMs: item.deviceTime,
                        createdAt: nowTs,
                      })
                    );
                    return {
                      seq: item.seq,
                      status: "conflict" as const,
                      reason: "barcode_already_exists",
                      conflict,
                    };
                  }
                }
                productBarcodesToWrite.push({
                  entry,
                  ref: bcRef,
                  exists: bcSnap.exists,
                  data: bcData,
                  actorMemberId,
                });
              }

              docToWrite = {
                ...checked.referenceFields,
                id: item.docId,
                companyId: claims.companyId,
                revision: 1,
                createdAt: nowTs,
                updatedAt: nowTs,
                deletedAt: null,
                updatedBy: actorMemberId,
                deviceId: claims.deviceId,
                deviceSeq: item.seq,
                deviceTime: Timestamp.fromMillis(item.deviceTime),
                deviceTimeMs: item.deviceTime,
                payloadHash: item.hash,
                prevHash: item.prevHash,
                hashVersion: HASH_VERSION,
                serverReceivedAt: nowTs,
                flags,
              };
            } else {
              if (isInventoryDocumentCollection(item.collection)) {
                // Step 09 inventory documents (`openingBalances`, `stockCounts`,
                // `stockWaste`): validate schema + authorize `createdBy` actor
                // (`inventory.adjust` / `inventory.count`) before any write.
                const checked = validateInventoryDocumentPayload(
                  item.collection,
                  cleanPayload
                );
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }
                const actorMemberId = checked.createdBy;
                const memberSnap = await tx.get(
                  db.doc(
                    `companies/${claims.companyId}/members/${actorMemberId}`
                  )
                );
                const memberData = memberSnap.exists
                  ? (memberSnap.data() as Record<string, unknown>)
                  : undefined;
                const memberRoleId =
                  typeof memberData?.roleId === "string"
                    ? memberData.roleId.trim()
                    : "";
                const roleSnap =
                  memberSnap.exists && memberRoleId && memberRoleId !== "owner"
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${memberRoleId}`
                        )
                      )
                    : null;
                const authz = authorizeInventoryDocumentActor({
                  collection: item.collection,
                  memberExists: memberSnap.exists,
                  memberData,
                  roleExists: roleSnap?.exists ?? false,
                  roleData: roleSnap?.exists
                    ? (roleSnap.data() as Record<string, unknown>)
                    : undefined,
                  enabledModules: enabledModulesList,
                });
                if (!authz.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: authz.reason,
                  };
                }
              } else if (isReceivingDocumentCollection(item.collection)) {
                // Step 10 receiving documents (`purchases` -> `receiving.create`,
                // `purchaseVoids` -> `receiving.void`): validate integer
                // invariants, authorize `createdBy`, and for `purchaseVoids`
                // atomically guard against a second void of the same purchase
                // (`TAS2-18`, `TAS2-20`).
                const checked = validateReceivingDocumentPayload(
                  item.collection,
                  cleanPayload
                );
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }
                const actorMemberId = checked.createdBy;
                const memberSnap = await tx.get(
                  db.doc(
                    `companies/${claims.companyId}/members/${actorMemberId}`
                  )
                );
                const memberData = memberSnap.exists
                  ? (memberSnap.data() as Record<string, unknown>)
                  : undefined;
                const memberRoleId =
                  typeof memberData?.roleId === "string"
                    ? memberData.roleId.trim()
                    : "";
                const roleSnap =
                  memberSnap.exists && memberRoleId && memberRoleId !== "owner"
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${memberRoleId}`
                        )
                      )
                    : null;
                const authz = authorizeReceivingActor({
                  collection: item.collection,
                  memberExists: memberSnap.exists,
                  memberData,
                  roleExists: roleSnap?.exists ?? false,
                  roleData: roleSnap?.exists
                    ? (roleSnap.data() as Record<string, unknown>)
                    : undefined,
                  enabledModules: enabledModulesList,
                });
                if (!authz.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: authz.reason,
                  };
                }

                if (
                  item.collection === "purchaseVoids" &&
                  checked.purchaseId &&
                  item.resolvedBranchId !== null
                ) {
                  const purchaseRef = db.doc(
                    `companies/${claims.companyId}/purchases/${checked.purchaseId}`
                  );
                  const voidLockRef = db.doc(
                    `companies/${claims.companyId}/purchaseVoidLocks/${checked.purchaseId}`
                  );
                  const returnProgressRef = db.doc(
                    `companies/${claims.companyId}/purchaseReturnProgress/${checked.purchaseId}`
                  );
                  const [purchaseSnap, voidLockSnap, returnProgressSnap] =
                    await Promise.all([
                      tx.get(purchaseRef),
                      tx.get(voidLockRef),
                      tx.get(returnProgressRef),
                    ]);
                  const targetCheck = validatePurchaseVoidTarget({
                    purchaseExists: purchaseSnap.exists,
                    purchaseData: purchaseSnap.exists
                      ? (purchaseSnap.data() as Record<string, unknown>)
                      : undefined,
                    voidLockExists: voidLockSnap.exists,
                    voidLockData: voidLockSnap.exists
                      ? (voidLockSnap.data() as Record<string, unknown>)
                      : undefined,
                    returnProgressExists: returnProgressSnap.exists,
                    voidDocId: item.docId,
                    branchId: item.resolvedBranchId,
                    voidPayload: cleanPayload,
                  });
                  if (!targetCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: targetCheck.reason,
                    };
                  }
                  if (!voidLockSnap.exists) {
                    purchaseVoidLockToWrite = {
                      ref: voidLockRef,
                      data: {
                        purchaseId: checked.purchaseId,
                        voidId: item.docId,
                        companyId: claims.companyId,
                        branchId: item.resolvedBranchId,
                        createdBy: actorMemberId,
                        createdAt: nowTs,
                      },
                    };
                  }
                } else if (
                  item.collection === "purchaseReturns" &&
                  checked.purchaseId &&
                  item.resolvedBranchId !== null
                ) {
                  const purchaseRef = db.doc(
                    `companies/${claims.companyId}/purchases/${checked.purchaseId}`
                  );
                  const voidLockRef = db.doc(
                    `companies/${claims.companyId}/purchaseVoidLocks/${checked.purchaseId}`
                  );
                  const returnProgressRef = db.doc(
                    `companies/${claims.companyId}/purchaseReturnProgress/${checked.purchaseId}`
                  );
                  const [purchaseSnap, voidLockSnap, returnProgressSnap] =
                    await Promise.all([
                      tx.get(purchaseRef),
                      tx.get(voidLockRef),
                      tx.get(returnProgressRef),
                    ]);
                  const targetCheck = validatePurchaseReturnTarget({
                    purchaseExists: purchaseSnap.exists,
                    purchaseData: purchaseSnap.exists
                      ? (purchaseSnap.data() as Record<string, unknown>)
                      : undefined,
                    voidLockExists: voidLockSnap.exists,
                    returnProgressExists: returnProgressSnap.exists,
                    returnProgressData: returnProgressSnap.exists
                      ? (returnProgressSnap.data() as Record<string, unknown>)
                      : undefined,
                    returnDocId: item.docId,
                    branchId: item.resolvedBranchId,
                    returnPayload: cleanPayload,
                  });
                  if (!targetCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: targetCheck.reason,
                    };
                  }
                  purchaseReturnProgressToWrite = {
                    ref: returnProgressRef,
                    exists: returnProgressSnap.exists,
                    data: {
                      purchaseId: checked.purchaseId,
                      companyId: claims.companyId,
                      branchId: item.resolvedBranchId,
                      returnedByLineNo: targetCheck.nextReturnedByLineNo,
                      returnedNetByLineNo: targetCheck.nextReturnedNetByLineNo,
                      returnedTaxByLineNo: targetCheck.nextReturnedTaxByLineNo,
                      returnIds: targetCheck.nextReturnIds,
                      updatedAt: nowTs,
                      ...(returnProgressSnap.exists
                        ? {}
                        : { createdAt: nowTs }),
                    },
                  };
                }
              } else if (isPosDocumentCollection(item.collection)) {
                // Step 11 POS documents (`sales` -> `pos.sell` + discount/price
                // override enforcement, `saleReturns` -> `pos.cancel` /
                // `pos.refund` + atomic void/return guards, `TAS2-21`).
                const rawSaleItems =
                  item.collection === "sales" &&
                  Array.isArray(cleanPayload.items)
                    ? cleanPayload.items
                    : [];
                const hasScalePriceLines = rawSaleItems.some(
                  (line) =>
                    typeof line === "object" &&
                    line !== null &&
                    (line as Record<string, unknown>).scaleLabelPricePiastres !==
                      undefined &&
                    (line as Record<string, unknown>).scaleLabelPricePiastres !==
                      null
                );
                const productsModuleSnap = hasScalePriceLines
                  ? await tx.get(
                      db.doc(`companies/${claims.companyId}/modules/products`)
                    )
                  : null;
                const scaleBarcodeConfig = hasScalePriceLines
                  ? extractScalePriceBarcodeConfig(
                      productsModuleSnap?.exists
                        ? (productsModuleSnap.data() as Record<string, unknown>)
                        : undefined
                    )
                  : undefined;

                const checked = validatePosDocumentPayload(
                  item.collection,
                  cleanPayload,
                  {
                    expectedInvoicePrefix: deviceInvoicePrefix || undefined,
                    deviceSeq: item.seq,
                    scaleBarcodeConfig,
                  }
                );
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }

                const actorMemberId = checked.createdBy;
                const approverMemberId = checked.approvedBy;
                const [actorMemberSnap, approverMemberSnap] = await Promise.all(
                  [
                    tx.get(
                      db.doc(
                        `companies/${claims.companyId}/members/${actorMemberId}`
                      )
                    ),
                    approverMemberId
                      ? tx.get(
                          db.doc(
                            `companies/${claims.companyId}/members/${approverMemberId}`
                          )
                        )
                      : Promise.resolve(null),
                  ]
                );

                const actorMemberData = actorMemberSnap.exists
                  ? (actorMemberSnap.data() as Record<string, unknown>)
                  : undefined;
                const actorRoleId =
                  typeof actorMemberData?.roleId === "string"
                    ? actorMemberData.roleId.trim()
                    : "";

                const approverMemberData = approverMemberSnap?.exists
                  ? (approverMemberSnap.data() as Record<string, unknown>)
                  : undefined;
                const approverRoleId =
                  typeof approverMemberData?.roleId === "string"
                    ? approverMemberData.roleId.trim()
                    : "";

                const [actorRoleSnap, approverRoleSnap] = await Promise.all([
                  actorMemberSnap.exists &&
                  actorRoleId &&
                  actorRoleId !== "owner"
                    ? tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${actorRoleId}`
                        )
                      )
                    : Promise.resolve(null),
                  approverMemberSnap?.exists &&
                  approverRoleId &&
                  approverRoleId !== "owner"
                    ? tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${approverRoleId}`
                        )
                      )
                    : Promise.resolve(null),
                ]);

                const actorSnapshot = {
                  memberExists: actorMemberSnap.exists,
                  memberData: actorMemberData,
                  roleExists: actorRoleSnap?.exists ?? false,
                  roleData: actorRoleSnap?.exists
                    ? (actorRoleSnap.data() as Record<string, unknown>)
                    : undefined,
                };
                const approverSnapshot = approverMemberId
                  ? {
                      memberExists: approverMemberSnap?.exists ?? false,
                      memberData: approverMemberData,
                      roleExists: approverRoleSnap?.exists ?? false,
                      roleData: approverRoleSnap?.exists
                        ? (approverRoleSnap.data() as Record<string, unknown>)
                        : undefined,
                    }
                  : null;

                const resolvedPosBranch =
                  item.resolvedBranchId ?? claims.branchId;
                if (checked.collection === "sales") {
                  // Verify every line's unitPrice against Firestore catalog
                  // (`products` + `productBranchPrices`) inside the transaction
                  // so a forged `priceOverridden: false` cannot bypass
                  // `pos.price_override` enforcement (`TAS2-21`).
                  const uniqueProductIds = Array.from(
                    new Set(checked.linePriceChecks.map((l) => l.productId))
                  );
                  const uniqueUnitKeys = Array.from(
                    new Set(
                      checked.linePriceChecks
                        .filter((l) => l.productUnitId !== null)
                        .map((l) => `${l.productId}:${l.productUnitId!}`)
                    )
                  );
                  const uniqueScaleBarcodes = Array.from(
                    new Set(
                      checked.linePriceChecks
                        .map((l) => l.scaleLookupBarcode)
                        .filter((c): c is string => c !== null)
                    )
                  );
                  const uniqueOfferIds = Array.from(
                    new Set(
                      checked.lineOfferChecks
                        .map((l) => l.offerId)
                        .filter((id): id is string => id !== null)
                    )
                  );
                  const uniqueOfferRevisionRefs = Array.from(
                    new Map(
                      checked.lineOfferChecks
                        .filter(
                          (l) => l.offerId !== null && l.offerRevision !== null
                        )
                        .map((l) => [
                          offerRevisionKey(l.offerId!, l.offerRevision!),
                          {
                            offerId: l.offerId!,
                            revision: l.offerRevision!,
                          },
                        ])
                    ).entries()
                  );
                  const [
                    prodSnaps,
                    basePriceSnaps,
                    unitPriceSnaps,
                    scaleBarcodeSnaps,
                    offerSnaps,
                    offerRevSnaps,
                  ] = await Promise.all([
                    Promise.all(
                      uniqueProductIds.map((pid) =>
                        tx.get(
                          db.doc(
                            `companies/${claims.companyId}/products/${pid}`
                          )
                        )
                      )
                    ),
                    Promise.all(
                      uniqueProductIds.map((pid) =>
                        tx.get(
                          db.doc(
                            `companies/${claims.companyId}/productBranchPrices/${resolvedPosBranch}_${pid}_base`
                          )
                        )
                      )
                    ),
                    Promise.all(
                      uniqueUnitKeys.map((key) => {
                        const [pid, uid] = key.split(":");
                        return tx.get(
                          db.doc(
                            `companies/${claims.companyId}/productBranchPrices/${resolvedPosBranch}_${pid}_${uid}`
                          )
                        );
                      })
                    ),
                    Promise.all(
                      uniqueScaleBarcodes.map((code) =>
                        tx.get(
                          db.doc(
                            `companies/${claims.companyId}/productBarcodes/${code}`
                          )
                        )
                      )
                    ),
                    Promise.all(
                      uniqueOfferIds.map((oid) =>
                        tx.get(
                          db.doc(
                            `companies/${claims.companyId}/offers/${oid}`
                          )
                        )
                      )
                    ),
                    Promise.all(
                      uniqueOfferRevisionRefs.map(([, ref]) =>
                        tx.get(
                          db.doc(
                            `companies/${claims.companyId}/offers/${ref.offerId}/revisions/${ref.revision}`
                          )
                        )
                      )
                    ),
                  ]);

                  const productsById = new Map<
                    string,
                    Record<string, unknown>
                  >();
                  for (let i = 0; i < uniqueProductIds.length; i++) {
                    const snap = prodSnaps[i];
                    if (snap?.exists) {
                      productsById.set(
                        uniqueProductIds[i]!,
                        snap.data() as Record<string, unknown>
                      );
                    }
                  }
                  const barcodesByCode = new Map<
                    string,
                    Record<string, unknown>
                  >();
                  for (let i = 0; i < uniqueScaleBarcodes.length; i++) {
                    const snap = scaleBarcodeSnaps[i];
                    if (snap?.exists) {
                      barcodesByCode.set(
                        uniqueScaleBarcodes[i]!,
                        snap.data() as Record<string, unknown>
                      );
                    }
                  }
                  const scaleCatalogCheck = validateScalePriceCatalogLines({
                    items: checked.linePriceChecks,
                    productsById,
                    barcodesByCode,
                  });
                  if (!scaleCatalogCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: scaleCatalogCheck.reason,
                    };
                  }
                  const branchBasePrices = new Map<string, number>();
                  for (let i = 0; i < uniqueProductIds.length; i++) {
                    const snap = basePriceSnaps[i];
                    const d = snap?.exists
                      ? (snap.data() as Record<string, unknown>)
                      : null;
                    if (
                      d &&
                      (d.deletedAt === null || d.deletedAt === undefined) &&
                      typeof d.sellingPrice === "number" &&
                      Number.isSafeInteger(d.sellingPrice)
                    ) {
                      branchBasePrices.set(uniqueProductIds[i]!, d.sellingPrice);
                    }
                  }
                  const branchUnitPrices = new Map<string, number>();
                  for (let i = 0; i < uniqueUnitKeys.length; i++) {
                    const snap = unitPriceSnaps[i];
                    const d = snap?.exists
                      ? (snap.data() as Record<string, unknown>)
                      : null;
                    if (
                      d &&
                      (d.deletedAt === null || d.deletedAt === undefined) &&
                      typeof d.sellingPrice === "number" &&
                      Number.isSafeInteger(d.sellingPrice)
                    ) {
                      branchUnitPrices.set(uniqueUnitKeys[i]!, d.sellingPrice);
                    }
                  }

                  const catalogPriceOverride = detectCatalogPriceOverride({
                    items: checked.linePriceChecks,
                    productsById,
                    branchBasePrices,
                    branchUnitPrices,
                  });

                  const offersById = new Map<string, Record<string, unknown>>();
                  for (let i = 0; i < uniqueOfferIds.length; i++) {
                    const snap = offerSnaps[i];
                    if (snap?.exists) {
                      offersById.set(
                        uniqueOfferIds[i]!,
                        snap.data() as Record<string, unknown>
                      );
                    }
                  }
                  const offerRevisionsByKey = new Map<
                    string,
                    Record<string, unknown>
                  >();
                  for (let i = 0; i < uniqueOfferRevisionRefs.length; i++) {
                    const snap = offerRevSnaps[i];
                    if (snap?.exists) {
                      offerRevisionsByKey.set(
                        uniqueOfferRevisionRefs[i]![0],
                        snap.data() as Record<string, unknown>
                      );
                    }
                  }
                  const offerCheck = validateSaleOffers({
                    items: checked.lineOfferChecks,
                    branchId: resolvedPosBranch,
                    deviceTimeMs: item.deviceTime,
                    offersById,
                    offerRevisionsByKey,
                    productsById,
                  });
                  if (!offerCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: offerCheck.reason,
                    };
                  }
                  saleOfferVerification = offerCheck.verification;
                  for (const flag of offerCheck.flags) {
                    if (!flags.includes(flag)) {
                      flags.push(flag);
                    }
                  }
                  if (offerCheck.reviewFlags.length > 0) {
                    saleOfferReviewFlags = offerCheck.reviewFlags;
                    saleOfferActorMemberId = actorMemberId;
                    saleOfferBranchId = resolvedPosBranch;
                  }

                  const manualDiscount =
                    checked.totalDiscount - offerCheck.totalOfferDiscount;
                  const manualBase =
                    checked.subTotal - offerCheck.totalOfferDiscount;
                  const hasManualDiscount = manualDiscount > 0;
                  const manualDiscountBp = hasManualDiscount
                    ? computeDiscountBp(manualBase, manualDiscount)
                    : 0;

                  const authz = authorizeSaleActor({
                    branchId: resolvedPosBranch,
                    actor: actorSnapshot,
                    approver: approverSnapshot,
                    enabledModules: enabledModulesList,
                    hasDiscount: hasManualDiscount,
                    discountBp: manualDiscountBp,
                    hasPriceOverride:
                      checked.hasPriceOverride || catalogPriceOverride,
                    hasCreditPayment: checked.hasCreditPayment,
                  });
                  if (!authz.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: authz.reason,
                    };
                  }
                } else {
                  const authz = authorizeSaleReturnActor({
                    branchId: resolvedPosBranch,
                    kind: checked.kind,
                    actor: actorSnapshot,
                    approver: approverSnapshot,
                    enabledModules: enabledModulesList,
                  });
                  if (!authz.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: authz.reason,
                    };
                  }

                  const saleRef = db.doc(
                    `companies/${claims.companyId}/sales/${checked.saleId}`
                  );
                  const voidLockRef = db.doc(
                    `companies/${claims.companyId}/saleVoidLocks/${checked.saleId}`
                  );
                  const returnProgressRef = db.doc(
                    `companies/${claims.companyId}/saleReturnProgress/${checked.saleId}`
                  );
                  const [saleSnap, voidLockSnap, returnProgressSnap] =
                    await Promise.all([
                      tx.get(saleRef),
                      tx.get(voidLockRef),
                      tx.get(returnProgressRef),
                    ]);
                  const targetCheck = validateSaleReturnTarget({
                    saleExists: saleSnap.exists,
                    saleData: saleSnap.exists
                      ? (saleSnap.data() as Record<string, unknown>)
                      : undefined,
                    voidLockExists: voidLockSnap.exists,
                    voidLockData: voidLockSnap.exists
                      ? (voidLockSnap.data() as Record<string, unknown>)
                      : undefined,
                    returnProgressExists: returnProgressSnap.exists,
                    returnProgressData: returnProgressSnap.exists
                      ? (returnProgressSnap.data() as Record<string, unknown>)
                      : undefined,
                    returnDocId: item.docId,
                    branchId: resolvedPosBranch,
                    returnPayload: cleanPayload,
                  });
                  if (!targetCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: targetCheck.reason,
                    };
                  }

                  if (targetCheck.kind === "void") {
                    if (!voidLockSnap.exists) {
                      saleVoidLockToWrite = {
                        ref: voidLockRef,
                        data: {
                          saleId: checked.saleId,
                          voidId: item.docId,
                          companyId: claims.companyId,
                          branchId: resolvedPosBranch,
                          createdBy: actorMemberId,
                          createdAt: nowTs,
                        },
                      };
                    }
                  } else {
                    saleReturnProgressToWrite = {
                      ref: returnProgressRef,
                      exists: returnProgressSnap.exists,
                      data: {
                        saleId: checked.saleId,
                        companyId: claims.companyId,
                        branchId: resolvedPosBranch,
                        returnedByLineNo: targetCheck.nextReturnedByLineNo,
                        returnedNetByLineNo:
                          targetCheck.nextReturnedNetByLineNo,
                        returnedTaxByLineNo:
                          targetCheck.nextReturnedTaxByLineNo,
                        returnedRefundsByMethod:
                          targetCheck.nextReturnedRefundsByMethod,
                        returnIds: targetCheck.nextReturnIds,
                        updatedAt: nowTs,
                        ...(returnProgressSnap.exists
                          ? {}
                          : { createdAt: nowTs }),
                      },
                    };
                  }
                }
              } else if (isShiftDocumentCollection(item.collection)) {
                const checked = validateShiftDocumentPayload(
                  item.collection,
                  cleanPayload,
                  { docId: item.docId }
                );
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }
                const actorMemberRef = db.doc(
                  `companies/${claims.companyId}/members/${checked.createdBy}`
                );
                const actorMemberSnap = await tx.get(actorMemberRef);
                const actorMemberData = actorMemberSnap.exists
                  ? (actorMemberSnap.data() as Record<string, unknown>)
                  : undefined;
                const actorRoleId =
                  typeof actorMemberData?.roleId === "string"
                    ? actorMemberData.roleId
                    : "";
                const actorRoleSnap =
                  actorMemberSnap.exists &&
                  actorRoleId &&
                  actorRoleId !== "owner"
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${actorRoleId}`
                        )
                      )
                    : null;
                const resolvedShiftBranch =
                  item.resolvedBranchId ?? claims.branchId;
                const actorSnapshot = {
                  memberExists: actorMemberSnap.exists,
                  memberData: actorMemberData,
                  roleExists: actorRoleSnap?.exists ?? false,
                  roleData: actorRoleSnap?.exists
                    ? (actorRoleSnap.data() as Record<string, unknown>)
                    : undefined,
                };

                if (checked.collection === "cashMovements") {
                  let approverSnapshot = null;
                  let approverApprovalKeyB64: string | null = null;
                  if (checked.approvedBy) {
                    const [approverMemberSnap, approverSecretSnap] =
                      await Promise.all([
                        tx.get(
                          db.doc(
                            `companies/${claims.companyId}/members/${checked.approvedBy}`
                          )
                        ),
                        tx.get(
                          db.doc(
                            `companies/${claims.companyId}/memberApprovalSecrets/${checked.approvedBy}`
                          )
                        ),
                      ]);
                    const approverMemberData = approverMemberSnap.exists
                      ? (approverMemberSnap.data() as Record<string, unknown>)
                      : undefined;
                    const approverSecretData = approverSecretSnap.exists
                      ? (approverSecretSnap.data() as Record<string, unknown>)
                      : undefined;
                    approverApprovalKeyB64 =
                      typeof approverSecretData?.approvalKeyB64 === "string"
                        ? approverSecretData.approvalKeyB64
                        : null;
                    const approverRoleId =
                      typeof approverMemberData?.roleId === "string"
                        ? approverMemberData.roleId
                        : "";
                    const approverRoleSnap =
                      approverMemberSnap.exists &&
                      approverRoleId &&
                      approverRoleId !== "owner"
                        ? await tx.get(
                            db.doc(
                              `companies/${claims.companyId}/roles/${approverRoleId}`
                            )
                          )
                        : null;
                    approverSnapshot = {
                      memberExists: approverMemberSnap.exists,
                      memberData: approverMemberData,
                      roleExists: approverRoleSnap?.exists ?? false,
                      roleData: approverRoleSnap?.exists
                        ? (approverRoleSnap.data() as Record<string, unknown>)
                        : undefined,
                    };
                  }
                  const auditLogSnap = checked.approvalProof
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/auditLogs/${checked.approvalProof.auditLogId}`
                        )
                      )
                    : null;
                  const movementAuthz = authorizeCashMovementActor({
                    actor: actorSnapshot,
                    approver: approverSnapshot,
                    approverApprovalKeyB64,
                    branchId: resolvedShiftBranch,
                    deviceId: claims.deviceId,
                    docId: item.docId,
                    shiftId: checked.shiftId,
                    createdBy: checked.createdBy,
                    approvedBy: checked.approvedBy,
                    type: checked.type,
                    amount: checked.amount,
                    deviceTimeMs: item.deviceTime,
                    serverNowMs,
                    approvalProof: checked.approvalProof,
                    auditLogExists: auditLogSnap?.exists ?? false,
                    auditLogData: auditLogSnap?.exists
                      ? (auditLogSnap.data() as Record<string, unknown>)
                      : undefined,
                  });
                  if (!movementAuthz.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: movementAuthz.reason,
                    };
                  }
                  const [targetShiftSnap, targetShiftCloseSnap] =
                    await Promise.all([
                      tx.get(
                        db.doc(
                          `companies/${claims.companyId}/shifts/${checked.shiftId}`
                        )
                      ),
                      tx.get(
                        db.doc(
                          `companies/${claims.companyId}/shiftCloses/${checked.shiftId}`
                        )
                      ),
                    ]);
                  const movementTarget = validateCashMovementTarget({
                    shiftExists: targetShiftSnap.exists,
                    shiftData: targetShiftSnap.exists
                      ? (targetShiftSnap.data() as Record<string, unknown>)
                      : undefined,
                    shiftCloseExists: targetShiftCloseSnap.exists,
                    branchId: resolvedShiftBranch,
                    deviceId: claims.deviceId,
                  });
                  if (!movementTarget.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: movementTarget.reason,
                    };
                  }
                } else {
                  const shiftAuthz = authorizeShiftActor({
                    branchId: resolvedShiftBranch,
                    actor: actorSnapshot,
                  });
                  if (!shiftAuthz.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: shiftAuthz.reason,
                    };
                  }
                  if (checked.collection === "shiftCloses") {
                    const targetShiftSnap = await tx.get(
                      db.doc(
                        `companies/${claims.companyId}/shifts/${checked.shiftId}`
                      )
                    );
                    const targetCheck = validateShiftCloseTarget({
                      shiftExists: targetShiftSnap.exists,
                      shiftData: targetShiftSnap.exists
                        ? (targetShiftSnap.data() as Record<string, unknown>)
                        : undefined,
                      branchId: resolvedShiftBranch,
                      deviceId: claims.deviceId,
                      openingCash: checked.openingCash,
                    });
                    if (!targetCheck.ok) {
                      return {
                        seq: item.seq,
                        status: "failed" as const,
                        reason: targetCheck.reason,
                      };
                    }
                  }
                }
              } else if (item.collection === "vouchers") {
                // Step 13 credit vouchers (`vouchers/{id}` -> `credit.collect`):
                // validate payload invariants, authorize actor, verify open
                // shift target for cash vouchers, and atomically guard voids
                // via `voucherVoidLocks/{voidOfId}` (`TAS2-46`).
                const checked = validateVoucherPayload(cleanPayload, {
                  docId: item.docId,
                });
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }

                const resolvedVoucherBranch =
                  item.resolvedBranchId ?? claims.branchId;
                const actorMemberSnap = await tx.get(
                  db.doc(
                    `companies/${claims.companyId}/members/${checked.createdBy}`
                  )
                );
                const actorMemberData = actorMemberSnap.exists
                  ? (actorMemberSnap.data() as Record<string, unknown>)
                  : undefined;
                const actorRoleId =
                  typeof actorMemberData?.roleId === "string"
                    ? actorMemberData.roleId.trim()
                    : "";
                const actorRoleSnap =
                  actorMemberSnap.exists &&
                  actorRoleId &&
                  actorRoleId !== "owner"
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${actorRoleId}`
                        )
                      )
                    : null;
                const voucherAuthz = authorizeVoucherActor({
                  actor: {
                    memberExists: actorMemberSnap.exists,
                    memberData: actorMemberData,
                    roleExists: actorRoleSnap?.exists ?? false,
                    roleData: actorRoleSnap?.exists
                      ? (actorRoleSnap.data() as Record<string, unknown>)
                      : undefined,
                  },
                  branchId: resolvedVoucherBranch,
                  enabledModules: enabledModulesList,
                });
                if (!voucherAuthz.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: voucherAuthz.reason,
                  };
                }

                if (checked.method === "cash" && checked.shiftId !== null) {
                  const [targetShiftSnap, targetShiftCloseSnap] =
                    await Promise.all([
                      tx.get(
                        db.doc(
                          `companies/${claims.companyId}/shifts/${checked.shiftId}`
                        )
                      ),
                      tx.get(
                        db.doc(
                          `companies/${claims.companyId}/shiftCloses/${checked.shiftId}`
                        )
                      ),
                    ]);
                  const shiftCheck = validateVoucherCashShiftTarget({
                    shiftExists: targetShiftSnap.exists,
                    shiftData: targetShiftSnap.exists
                      ? (targetShiftSnap.data() as Record<string, unknown>)
                      : undefined,
                    shiftCloseExists: targetShiftCloseSnap.exists,
                    branchId: resolvedVoucherBranch,
                    deviceId: claims.deviceId,
                  });
                  if (!shiftCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: shiftCheck.reason,
                    };
                  }
                }

                if (checked.voidOfId !== null) {
                  const targetVoucherRef = db.doc(
                    `companies/${claims.companyId}/vouchers/${checked.voidOfId}`
                  );
                  const voidLockRef = db.doc(
                    `companies/${claims.companyId}/voucherVoidLocks/${checked.voidOfId}`
                  );
                  const [targetVoucherSnap, voidLockSnap] = await Promise.all([
                    tx.get(targetVoucherRef),
                    tx.get(voidLockRef),
                  ]);
                  const voidCheck = validateVoucherVoidTarget({
                    targetExists: targetVoucherSnap.exists,
                    targetData: targetVoucherSnap.exists
                      ? (targetVoucherSnap.data() as Record<string, unknown>)
                      : undefined,
                    voidLockExists: voidLockSnap.exists,
                    voidLockData: voidLockSnap.exists
                      ? (voidLockSnap.data() as Record<string, unknown>)
                      : undefined,
                    voidDocId: item.docId,
                    branchId: resolvedVoucherBranch,
                    kind: checked.kind,
                    customerId: checked.customerId,
                    supplierId: checked.supplierId,
                    amount: checked.amount,
                    method: checked.method,
                  });
                  if (!voidCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: voidCheck.reason,
                    };
                  }
                  if (!voidLockSnap.exists) {
                    voucherVoidLockToWrite = {
                      ref: voidLockRef,
                      data: {
                        voucherId: checked.voidOfId,
                        voidId: item.docId,
                        companyId: claims.companyId,
                        branchId: resolvedVoucherBranch,
                        createdBy: checked.createdBy,
                        createdAt: nowTs,
                      },
                    };
                  }
                }
              } else if (item.collection === "expenses") {
                // Step 14 expenses (`expenses/{id}` -> `expenses.create`):
                // validate payload invariants, authorize actor, verify open
                // shift target for drawer expenses, and atomically guard voids
                // via `expenseVoidLocks/{voidOfId}` (`TAS2-40`).
                const checked = validateExpensePayload(cleanPayload, {
                  docId: item.docId,
                });
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }

                const resolvedExpenseBranch =
                  item.resolvedBranchId ?? claims.branchId;
                const actorMemberSnap = await tx.get(
                  db.doc(
                    `companies/${claims.companyId}/members/${checked.createdBy}`
                  )
                );
                const actorMemberData = actorMemberSnap.exists
                  ? (actorMemberSnap.data() as Record<string, unknown>)
                  : undefined;
                const actorRoleId =
                  typeof actorMemberData?.roleId === "string"
                    ? actorMemberData.roleId.trim()
                    : "";
                const actorRoleSnap =
                  actorMemberSnap.exists &&
                  actorRoleId &&
                  actorRoleId !== "owner"
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${actorRoleId}`
                        )
                      )
                    : null;
                const expenseAuthz = authorizeExpenseActor({
                  actor: {
                    memberExists: actorMemberSnap.exists,
                    memberData: actorMemberData,
                    roleExists: actorRoleSnap?.exists ?? false,
                    roleData: actorRoleSnap?.exists
                      ? (actorRoleSnap.data() as Record<string, unknown>)
                      : undefined,
                  },
                  branchId: resolvedExpenseBranch,
                  enabledModules: enabledModulesList,
                });
                if (!expenseAuthz.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: expenseAuthz.reason,
                  };
                }

                if (checked.source === "drawer" && checked.shiftId !== null) {
                  const [targetShiftSnap, targetShiftCloseSnap] =
                    await Promise.all([
                      tx.get(
                        db.doc(
                          `companies/${claims.companyId}/shifts/${checked.shiftId}`
                        )
                      ),
                      tx.get(
                        db.doc(
                          `companies/${claims.companyId}/shiftCloses/${checked.shiftId}`
                        )
                      ),
                    ]);
                  const shiftCheck = validateExpenseDrawerShiftTarget({
                    shiftExists: targetShiftSnap.exists,
                    shiftData: targetShiftSnap.exists
                      ? (targetShiftSnap.data() as Record<string, unknown>)
                      : undefined,
                    shiftCloseExists: targetShiftCloseSnap.exists,
                    branchId: resolvedExpenseBranch,
                    deviceId: claims.deviceId,
                  });
                  if (!shiftCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: shiftCheck.reason,
                    };
                  }
                }

                if (checked.voidOfId !== null) {
                  const targetExpenseRef = db.doc(
                    `companies/${claims.companyId}/expenses/${checked.voidOfId}`
                  );
                  const voidLockRef = db.doc(
                    `companies/${claims.companyId}/expenseVoidLocks/${checked.voidOfId}`
                  );
                  const [targetExpenseSnap, voidLockSnap] = await Promise.all([
                    tx.get(targetExpenseRef),
                    tx.get(voidLockRef),
                  ]);
                  const targetExpenseData = targetExpenseSnap.exists
                    ? (targetExpenseSnap.data() as Record<string, unknown>)
                    : undefined;
                  const origShiftId =
                    typeof targetExpenseData?.shiftId === "string" &&
                    targetExpenseData.shiftId.length > 0
                      ? targetExpenseData.shiftId
                      : null;
                  const targetShiftCloseSnap =
                    targetExpenseData?.source === "drawer" &&
                    origShiftId !== null
                      ? await tx.get(
                          db.doc(
                            `companies/${claims.companyId}/shiftCloses/${origShiftId}`
                          )
                        )
                      : null;

                  const voidCheck = validateExpenseVoidTarget({
                    targetExists: targetExpenseSnap.exists,
                    targetData: targetExpenseData,
                    voidLockExists: voidLockSnap.exists,
                    voidLockData: voidLockSnap.exists
                      ? (voidLockSnap.data() as Record<string, unknown>)
                      : undefined,
                    voidDocId: item.docId,
                    branchId: resolvedExpenseBranch,
                    deviceId: claims.deviceId,
                    categoryId: checked.categoryId,
                    amount: checked.amount,
                    source: checked.source,
                    shiftId: checked.shiftId,
                    targetShiftCloseExists:
                      targetShiftCloseSnap?.exists ?? false,
                  });
                  if (!voidCheck.ok) {
                    return {
                      seq: item.seq,
                      status: "failed" as const,
                      reason: voidCheck.reason,
                    };
                  }
                  if (!voidLockSnap.exists) {
                    expenseVoidLockToWrite = {
                      ref: voidLockRef,
                      data: {
                        expenseId: checked.voidOfId,
                        voidId: item.docId,
                        companyId: claims.companyId,
                        branchId: resolvedExpenseBranch,
                        createdBy: checked.createdBy,
                        createdAt: nowTs,
                      },
                    };
                  }
                }
              } else if (item.collection === "auditLogs") {
                const checked = validateAuditLogDocumentPayload(
                  cleanPayload,
                  item.docType
                );
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }
              } else if (item.collection === "stockTransfers") {
                const checked = validateStockTransferPayload(cleanPayload, {
                  deviceBranchId: claims.branchId,
                });
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }

                const [actorMemberSnap, toBranchSnap] = await Promise.all([
                  tx.get(
                    db.doc(
                      `companies/${claims.companyId}/members/${checked.createdBy}`
                    )
                  ),
                  tx.get(
                    db.doc(
                      `companies/${claims.companyId}/branches/${checked.toBranchId}`
                    )
                  ),
                ]);
                const actorMemberData = actorMemberSnap.exists
                  ? (actorMemberSnap.data() as Record<string, unknown>)
                  : undefined;
                const actorRoleId =
                  typeof actorMemberData?.roleId === "string"
                    ? actorMemberData.roleId.trim()
                    : "";
                const actorRoleSnap =
                  actorMemberSnap.exists &&
                  actorRoleId &&
                  actorRoleId !== "owner"
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${actorRoleId}`
                        )
                      )
                    : null;
                const transferAuthz = authorizeStockTransferActor({
                  actor: {
                    memberExists: actorMemberSnap.exists,
                    memberData: actorMemberData,
                    roleExists: actorRoleSnap?.exists ?? false,
                    roleData: actorRoleSnap?.exists
                      ? (actorRoleSnap.data() as Record<string, unknown>)
                      : undefined,
                  },
                  branchId: checked.fromBranchId,
                  enabledModules: enabledModulesList,
                });
                if (!transferAuthz.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: transferAuthz.reason,
                  };
                }

                const toBranchData = toBranchSnap.exists
                  ? (toBranchSnap.data() as Record<string, unknown>)
                  : undefined;
                if (
                  !toBranchSnap.exists ||
                  !toBranchData ||
                  toBranchData.isActive === false ||
                  (toBranchData.deletedAt !== null &&
                    toBranchData.deletedAt !== undefined)
                ) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: "destination_branch_not_found",
                  };
                }
              } else if (item.collection === "transferReceipts") {
                const checked = validateTransferReceiptPayload(cleanPayload, {
                  deviceBranchId: claims.branchId,
                });
                if (!checked.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: checked.reason,
                  };
                }

                const receiptLockRef = db.doc(
                  `companies/${claims.companyId}/transferReceiptLocks/${checked.transferId}`
                );
                const [actorMemberSnap, sourceTransferSnap, receiptLockSnap] =
                  await Promise.all([
                    tx.get(
                      db.doc(
                        `companies/${claims.companyId}/members/${checked.createdBy}`
                      )
                    ),
                    tx.get(
                      db.doc(
                        `companies/${claims.companyId}/stockTransfers/${checked.transferId}`
                      )
                    ),
                    tx.get(receiptLockRef),
                  ]);
                const actorMemberData = actorMemberSnap.exists
                  ? (actorMemberSnap.data() as Record<string, unknown>)
                  : undefined;
                const actorRoleId =
                  typeof actorMemberData?.roleId === "string"
                    ? actorMemberData.roleId.trim()
                    : "";
                const actorRoleSnap =
                  actorMemberSnap.exists &&
                  actorRoleId &&
                  actorRoleId !== "owner"
                    ? await tx.get(
                        db.doc(
                          `companies/${claims.companyId}/roles/${actorRoleId}`
                        )
                      )
                    : null;
                const receiptAuthz = authorizeStockTransferActor({
                  actor: {
                    memberExists: actorMemberSnap.exists,
                    memberData: actorMemberData,
                    roleExists: actorRoleSnap?.exists ?? false,
                    roleData: actorRoleSnap?.exists
                      ? (actorRoleSnap.data() as Record<string, unknown>)
                      : undefined,
                  },
                  branchId: checked.toBranchId,
                  enabledModules: enabledModulesList,
                });
                if (!receiptAuthz.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: receiptAuthz.reason,
                  };
                }

                const sourceCheck = validateTransferReceiptAgainstSource({
                  receiptDocId: item.docId,
                  fromBranchId: checked.fromBranchId,
                  toBranchId: checked.toBranchId,
                  lines: checked.lines,
                  transferExists: sourceTransferSnap.exists,
                  transferData: sourceTransferSnap.exists
                    ? (sourceTransferSnap.data() as Record<string, unknown>)
                    : undefined,
                  receiptLockExists: receiptLockSnap.exists,
                  receiptLockData: receiptLockSnap.exists
                    ? (receiptLockSnap.data() as Record<string, unknown>)
                    : undefined,
                });
                if (!sourceCheck.ok) {
                  return {
                    seq: item.seq,
                    status: "failed" as const,
                    reason: sourceCheck.reason,
                  };
                }
                if (!receiptLockSnap.exists) {
                  transferReceiptLockToWrite = {
                    ref: receiptLockRef,
                    data: {
                      transferId: checked.transferId,
                      receiptId: item.docId,
                      companyId: claims.companyId,
                      fromBranchId: checked.fromBranchId,
                      toBranchId: checked.toBranchId,
                      createdBy: checked.createdBy,
                      createdAt: nowTs,
                    },
                  };
                }
              }

              docToWrite = {
                ...cleanPayload,
                id: item.docId,
                companyId: claims.companyId,
                deviceId: claims.deviceId,
                deviceSeq: item.seq,
                deviceTime: Timestamp.fromMillis(item.deviceTime),
                deviceTimeMs: item.deviceTime,
                payloadHash: item.hash,
                prevHash: item.prevHash,
                hashVersion: HASH_VERSION,
                serverReceivedAt: nowTs,
                ...(item.collection === "stockTransfers" ||
                item.collection === "transferReceipts"
                  ? { updatedAt: nowTs }
                  : {}),
                flags,
              };
            }

            if (docNumberRef && docNumberSnap && !docNumberSnap.exists) {
              tx.create(docNumberRef, {
                id: item.printedNumber,
                companyId: claims.companyId,
                collection: item.collection,
                docId: item.docId,
                deviceId: claims.deviceId,
                branchId: item.resolvedBranchId,
                createdAt: nowTs,
              });
            }
            // Customers and products are company-level reference docs, not
            // branch-scoped.
            if (
              item.resolvedBranchId !== null &&
              item.collection !== "customers" &&
              item.collection !== "products"
            ) {
              docToWrite.branchId = item.resolvedBranchId;
            }
            if (item.docType !== undefined) {
              docToWrite.docType = item.docType;
            } else if (item.collection === "auditLogs") {
              docToWrite.docType = AUDIT_LOG_DOC_TYPE;
            }
            if (saleOfferVerification !== "none") {
              docToWrite.offerVerification = saleOfferVerification;
            }

            tx.create(docRef, docToWrite);

            if (saleOfferReviewFlags.length > 0) {
              const auditId = nextUlid();
              const auditRef = db.doc(
                `companies/${claims.companyId}/auditLogs/${auditId}`
              );
              tx.create(auditRef, {
                id: auditId,
                companyId: claims.companyId,
                branchId: saleOfferBranchId ?? claims.branchId,
                deviceId: claims.deviceId,
                action: "sale.offer_review_flag",
                entityType: "sale",
                entityId: item.docId,
                actorMemberId: saleOfferActorMemberId,
                offerVerification: saleOfferVerification,
                flags: saleOfferReviewFlags.map((f) => f.flag),
                details: {
                  saleId: item.docId,
                  deviceSeq: item.seq,
                  deviceTimeMs: item.deviceTime,
                  reviewFlags: saleOfferReviewFlags,
                },
                occurredAt: nowTs,
                createdAt: nowTs,
              });
            }

            if (purchaseVoidLockToWrite) {
              tx.create(
                purchaseVoidLockToWrite.ref,
                purchaseVoidLockToWrite.data
              );
            }

            if (purchaseReturnProgressToWrite) {
              if (purchaseReturnProgressToWrite.exists) {
                tx.set(
                  purchaseReturnProgressToWrite.ref,
                  purchaseReturnProgressToWrite.data,
                  { merge: true }
                );
              } else {
                tx.create(
                  purchaseReturnProgressToWrite.ref,
                  purchaseReturnProgressToWrite.data
                );
              }
            }

            if (saleVoidLockToWrite) {
              tx.create(saleVoidLockToWrite.ref, saleVoidLockToWrite.data);
            }

            if (voucherVoidLockToWrite) {
              tx.create(
                voucherVoidLockToWrite.ref,
                voucherVoidLockToWrite.data
              );
            }

            if (expenseVoidLockToWrite) {
              tx.create(
                expenseVoidLockToWrite.ref,
                expenseVoidLockToWrite.data
              );
            }

            if (transferReceiptLockToWrite) {
              tx.create(
                transferReceiptLockToWrite.ref,
                transferReceiptLockToWrite.data
              );
            }

            if (saleReturnProgressToWrite) {
              if (saleReturnProgressToWrite.exists) {
                tx.set(
                  saleReturnProgressToWrite.ref,
                  saleReturnProgressToWrite.data,
                  { merge: true }
                );
              } else {
                tx.create(
                  saleReturnProgressToWrite.ref,
                  saleReturnProgressToWrite.data
                );
              }
            }

            for (const bc of productBarcodesToWrite) {
              const bcDoc = buildProductBarcodeDocPayload({
                companyId: claims.companyId,
                productId: item.docId,
                entry: bc.entry,
                exists: bc.exists,
                existingData: bc.data,
                actorMemberId: bc.actorMemberId,
                now: nowTs,
              });
              if (bc.exists) {
                tx.set(bc.ref, bcDoc);
              } else {
                tx.create(bc.ref, bcDoc);
              }
            }

            return {
              seq: item.seq,
              status: "created" as const,
              flags,
            };
          }

          const existingData = docSnap.data()!;
          const existingHash =
            typeof existingData.payloadHash === "string"
              ? existingData.payloadHash
              : "";

          if (existingHash === item.hash) {
            return {
              seq: item.seq,
              status: "duplicate" as const,
              flags: readExistingFlags(existingData),
            };
          }

          tx.set(deadLetterRef, {
            id: `${claims.deviceId}_${item.seq}`,
            companyId: claims.companyId,
            deviceId: claims.deviceId,
            branchId: claims.branchId,
            seq: item.seq,
            collection: item.collection,
            docId: item.docId,
            reason: "hash_conflict",
            existingHash,
            incomingHash: item.hash,
            incomingPayload: sanitizeClientPayload(item.payload),
            deviceTime: Timestamp.fromMillis(item.deviceTime),
            deviceTimeMs: item.deviceTime,
            createdAt: FieldValue.serverTimestamp(),
          });

          return {
            seq: item.seq,
            status: "conflict" as const,
            reason: "hash_conflict",
          };
        });
      } catch (error) {
        const classified = classifyFirestoreTransactionError(error);
        if (classified.retryable) {
          throw new HttpsError(
            classified.httpsCode,
            `Transient Firestore error at seq ${item.seq}: ${classified.reason}`
          );
        }
        txOutcome = {
          seq: item.seq,
          status: "failed",
          reason: classified.reason,
        };
      }

      results.push(txOutcome);
      receivedDocs.push({
        seq: item.seq,
        status: txOutcome.status,
        hash: item.hash,
        prevHash: item.prevHash,
      });

      if (
        txOutcome.status === "created" &&
        item.collection !== "auditLogs" &&
        txOutcome.flags
      ) {
        if (txOutcome.flags.includes("device_revoked")) {
          alertEvents.push({
            action: "sync.revoked_device_doc",
            targetType: item.collection,
            targetId: item.docId,
            details: {
              deviceId: claims.deviceId,
              branchId: claims.branchId,
              seq: item.seq,
              deviceTimeMs: item.deviceTime,
            },
          });
        }
        if (txOutcome.flags.includes("duplicate_number")) {
          alertEvents.push({
            action: "sync.duplicate_document_number",
            targetType: item.collection,
            targetId: item.docId,
            details: {
              deviceId: claims.deviceId,
              branchId: claims.branchId,
              seq: item.seq,
              printedNumber: item.printedNumber ?? null,
            },
          });
        }
      }
    }

    const effectiveDeviceNowMs =
      batch.deviceNowMs ?? lastValidDeviceTimeMs ?? serverNowMs;

    const deviceProgress = await db.runTransaction(async (tx) => {
      const freshDeviceSnap = await tx.get(deviceRef);
      const freshData = freshDeviceSnap.exists ? freshDeviceSnap.data()! : {};
      const previousLastAckedSeq =
        typeof freshData.lastAckedSeq === "number"
          ? freshData.lastAckedSeq
          : 0;
      const previousLastChainHash =
        typeof freshData.lastChainHash === "string"
          ? freshData.lastChainHash
          : "";

      const progress = evaluateDeviceSyncProgress({
        previousLastAckedSeq,
        previousLastChainHash,
        serverNowMs,
        deviceNowMs: effectiveDeviceNowMs,
        receivedDocs,
      });

      const nowTs = FieldValue.serverTimestamp();
      const deviceUpdate: Record<string, unknown> = {
        lastAckedSeq: progress.nextLastAckedSeq,
        lastChainHash: progress.nextLastChainHash,
        clockOffsetMs: progress.clockOffsetMs,
        clockSkew: progress.clockSkew,
        lastPushAt: nowTs,
        updatedAt: nowTs,
      };
      if (batch.remainingPendingCount !== undefined) {
        deviceUpdate.outboxPendingCount = batch.remainingPendingCount;
        const isSoftRevoked =
          freshData.status === "revoked" &&
          freshData.immediateLockout !== true;
        if (isSoftRevoked) {
          if (batch.remainingPendingCount === 0) {
            deviceUpdate.outboxDrainedAt = nowTs;
          } else {
            deviceUpdate.outboxDrainedAt = null;
          }
        }
      }
      tx.update(deviceRef, deviceUpdate);

      return progress;
    });

    if (deviceProgress.seqGapDetected) {
      alertEvents.push({
        action: "sync.seq_gap",
        targetType: "device",
        targetId: claims.deviceId,
        details: {
          deviceId: claims.deviceId,
          branchId: claims.branchId,
          lastAckedSeq: deviceProgress.nextLastAckedSeq,
        },
      });
    }
    if (deviceProgress.chainBreakDetected) {
      alertEvents.push({
        action: "sync.chain_break",
        targetType: "device",
        targetId: claims.deviceId,
        details: {
          deviceId: claims.deviceId,
          branchId: claims.branchId,
          lastAckedSeq: deviceProgress.nextLastAckedSeq,
        },
      });
    }

    if (alertEvents.length > 0) {
      const writeBatch = db.batch();
      for (const alert of alertEvents) {
        const auditId = nextUlid();
        writeBatch.create(
          db.doc(`companies/${claims.companyId}/auditLogs/${auditId}`),
          {
            id: auditId,
            companyId: claims.companyId,
            branchId: claims.branchId,
            action: alert.action,
            targetType: alert.targetType,
            targetId: alert.targetId,
            actorMemberId: `device_${claims.deviceId}`,
            details: alert.details,
            createdAt: FieldValue.serverTimestamp(),
          }
        );
      }
      await writeBatch.commit();
    }

    return {
      serverTimeMs: serverNowMs,
      clockOffsetMs: deviceProgress.clockOffsetMs,
      clockSkew: deviceProgress.clockSkew,
      deviceStatus: deviceStatus as "active" | "revoked",
      lastAckedSeq: deviceProgress.nextLastAckedSeq,
      results,
    };
  }
);
