import { getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { REGION } from "../core/config";
import { processEtaQueueCore } from "../core/etaWorkerCore";

/**
 * Scheduled ETA e-Receipt submission & status-polling worker (`TAS2-42`,
 * `docs/eta.md` §4.2).
 *
 * Runs every 5 minutes in `Africa/Cairo`:
 * - Submits queued receipts per POS device strictly in `deviceSeq ASC` order
 *   (single-POS batches only per ETA FAQ Validator Rule #24).
 * - Polls `submitted` batches for `Valid` / `Invalid` confirmation.
 * - Enforces `submissionDeadlineHours` and applies exponential backoff for
 *   transient failures without ever blocking POS sales.
 */
export const processEtaQueue = onSchedule(
  {
    schedule: "every 5 minutes",
    region: REGION,
    timeZone: "Africa/Cairo",
    timeoutSeconds: 120,
  },
  async () => {
    const summaries = await processEtaQueueCore(getFirestore());
    logger.info("processEtaQueue completed", {
      companiesProcessed: summaries.length,
    });
  }
);
