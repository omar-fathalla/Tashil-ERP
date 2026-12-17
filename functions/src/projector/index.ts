import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { REGION } from "../core/config";
import { enqueueEtaDocumentForSale } from "../core/etaWorkerCore";
import {
  handleDocumentCreatedEvent,
  sweepStuckProjections,
} from "./projectorEngine";
import { isProjectedCollection } from "./registry";
import { sweepRevokedDeviceAuth } from "./revokedDeviceAuth";

/**
 * Firestore document creation trigger (`sync-strategy §11.4`, `§12.5`,
 * `TAS2-109`).
 *
 * Applies every immutable device document per-device in strict `deviceSeq`
 * order, writes deterministic `stockMovements/{SOURCE}_{id}_{line}`, updates
 * `stockLevels/{branchId}_{productId}` + `lastSeqByDevice`, flags negative
 * stock (`oversold` + `stockAlerts`), and records permanent or retry-exhausted
 * failures in `projectionFailures`.
 */
export const projectDeviceDocument = onDocumentCreated(
  {
    document: "companies/{cid}/{col}/{docId}",
    region: REGION,
    retry: true,
    timeoutSeconds: 60,
  },
  async (event) => {
    const { cid, col, docId } = event.params;
    if (!isProjectedCollection(col)) {
      return;
    }

    const snap = event.data;
    if (!snap) {
      return;
    }

    const data = snap.data() as Record<string, unknown>;
    const parsedTime = event.time ? Date.parse(event.time) : Number.NaN;
    const eventTimeMs = Number.isFinite(parsedTime) ? parsedTime : Date.now();

    await handleDocumentCreatedEvent(
      getFirestore(),
      {
        companyId: cid,
        collection: col,
        docId,
        data,
      },
      { eventTimeMs }
    );

    if (col === "sales" || col === "saleReturns") {
      try {
        await enqueueEtaDocumentForSale(getFirestore(), {
          companyId: cid,
          collection: col,
          docId,
          data,
        });
      } catch (etaErr) {
        logger.error("Non-blocking ETA enqueue failed", {
          companyId: cid,
          collection: col,
          docId,
          error: etaErr instanceof Error ? etaErr.message : String(etaErr),
        });
      }
    }
  }
);

/**
 * Scheduled projection sweeper (`sync-strategy §12.4(2)`, `TAS2-109`).
 *
 * Runs every 5 minutes in `Africa/Cairo`:
 * - Retries stuck `projectionFailures` (`status == "failed"`).
 * - Recovers devices with stuck `pending` queues (> 10 min) or missed
 *   triggers (`lastAckedSeq > appliedSeq`), and skips verified
 *   `syncDeadLetters` conflict seqs so subsequent sales unblock.
 */
export const sweepProjections = onSchedule(
  {
    schedule: "every 5 minutes",
    region: REGION,
    timeZone: "Africa/Cairo",
    timeoutSeconds: 120,
  },
  async () => {
    await sweepStuckProjections(getFirestore());
  }
);

/**
 * Scheduled Auth lockout sweep for soft-revoked POS devices
 * (`sync-strategy §3.2`, `TAS2-82`).
 *
 * Runs every 15 minutes in `Africa/Cairo`: disables `device_<did>` and revokes
 * refresh tokens once either the device's outbox queue has drained or 72 hours
 * have elapsed since `revokedAt`, writing a `device.auth_disabled` audit log.
 */
export const disableRevokedDevicesAuth = onSchedule(
  {
    schedule: "every 15 minutes",
    region: REGION,
    timeZone: "Africa/Cairo",
    timeoutSeconds: 120,
  },
  async () => {
    const summary = await sweepRevokedDeviceAuth(getFirestore(), getAuth());
    logger.info("disableRevokedDevicesAuth sweep completed", summary);
  }
);

export * from "./dailySummary";
export * from "./errorClassification";
export * from "./projectorEngine";
export * from "./registry";
export * from "./revokedDeviceAuth";
