import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import functionsTest from "firebase-functions-test";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { REGION } from "../../src/core/config";
import { UlidFactory } from "../../src/core/ulid";
import {
  buildNegativeStockAlertId,
  buildStockLevelId,
  buildStockMovementId,
  deriveMovementsForDocument,
  handleDocumentCreatedEvent,
  projectDeviceDocument,
  rebuildCompanyStockLevels,
  registerCollectionProjector,
  resetProjectorRegistry,
  sweepProjections,
  sweepStuckProjections,
} from "../../src/projector";
import { PermanentProjectionError } from "../../src/projector/errorClassification";
import { PROJECT_ID } from "../helpers/callable_client";

interface TriggerMeta {
  region?: string[];
  eventTrigger?: {
    retry?: boolean;
  };
  scheduleTrigger?: {
    schedule?: string;
  };
}

describe("Projector Firestore trigger, negative stock, failures, sweeper & replay (Emulator + firebase-functions-test, TAS2-109)", () => {
  const ulids = new UlidFactory();
  const fft = functionsTest({ projectId: PROJECT_ID });
  const wrappedProjector = fft.wrap(projectDeviceDocument);

  let db: Firestore;

  beforeAll(() => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    db = getFirestore();
  });

  afterAll(() => {
    resetProjectorRegistry();
    fft.cleanup();
  });

  async function fireCreatedTrigger(
    companyId: string,
    collection: string,
    docId: string,
    data: Record<string, unknown>,
    options?: { writeToFirestore?: boolean; timeIso?: string }
  ): Promise<void> {
    const path = `companies/${companyId}/${collection}/${docId}`;
    if (options?.writeToFirestore !== false) {
      await db.doc(path).set(data);
    }
    const snap = fft.firestore.makeDocumentSnapshot(data, path);
    await wrappedProjector({
      data: snap,
      params: { cid: companyId, col: collection, docId },
      time: options?.timeIso ?? new Date().toISOString(),
    });
  }

  it("declares europe-west1 region, retry: true on projectDeviceDocument, and schedule on sweepProjections", () => {
    const triggerEndpoint = (
      projectDeviceDocument as unknown as { __endpoint?: TriggerMeta }
    ).__endpoint;
    const sweeperEndpoint = (
      sweepProjections as unknown as { __endpoint?: TriggerMeta }
    ).__endpoint;

    expect(triggerEndpoint?.region).toEqual([REGION]);
    expect(triggerEndpoint?.eventTrigger?.retry).toBe(true);
    expect(sweeperEndpoint?.region).toEqual([REGION]);
    expect(sweeperEndpoint?.scheduleTrigger?.schedule).toBe("every 5 minutes");
  });

  it("applies per-device documents strictly in deviceSeq order (including mixed non-stock docs) and is 100% idempotent", async () => {
    const companyId = ulids.next();
    const branchId = ulids.next();
    const deviceId = ulids.next();
    const prodTracked = ulids.next();
    const prodService = ulids.next();

    await db.doc(`companies/${companyId}`).set({ status: "active" });
    await db.doc(`companies/${companyId}/products/${prodTracked}`).set({
      name: "لبن 1 لتر",
      trackStock: true,
      costPrice: 2000,
      revision: 1,
    });
    await db.doc(`companies/${companyId}/products/${prodService}`).set({
      name: "خدمة توصيل",
      trackStock: false,
      costPrice: 0,
      revision: 1,
    });

    const baseMs = Date.UTC(2026, 11, 15, 10, 0, 0);
    const shift1Id = ulids.next(baseMs);
    const sale2Id = ulids.next(baseMs + 1000);
    const sale3Id = ulids.next(baseMs + 2000);

    const sale3Data = {
      id: sale3Id,
      branchId,
      deviceId,
      deviceSeq: 3,
      deviceTimeMs: baseMs + 2000,
      businessDay: "20261215",
      lines: [
        { lineNo: 1, productId: prodTracked, quantityMilli: 1500 },
        { lineNo: 2, productId: prodService, quantityMilli: 1000 },
      ],
    };
    const sale2Data = {
      id: sale2Id,
      branchId,
      deviceId,
      deviceSeq: 2,
      deviceTimeMs: baseMs + 1000,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodTracked, quantityMilli: 2500 }],
    };
    const shift1Data = {
      id: shift1Id,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTimeMs: baseMs,
      businessDay: "20261215",
      openingCash: 50000,
    };

    // Out-of-order delivery: seq 3 arrives first, then seq 2 (seq 1 missing).
    await fireCreatedTrigger(companyId, "sales", sale3Id, sale3Data);
    await fireCreatedTrigger(companyId, "sales", sale2Id, sale2Data);

    const stateBeforeSeq1 = (
      await db
        .doc(`companies/${companyId}/devices/${deviceId}/projection/state`)
        .get()
    ).data()!;
    expect(stateBeforeSeq1.appliedSeq).toBe(0);
    expect(stateBeforeSeq1.pendingSeqs).toEqual([2, 3]);

    const levelId = buildStockLevelId(branchId, prodTracked);
    expect(
      (await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get()).exists
    ).toBe(false);

    // Non-stock seq 1 (`shifts`) arrives -> unblocks and drains seq 2 and seq 3!
    await fireCreatedTrigger(companyId, "shifts", shift1Id, shift1Data);

    const stateAfter = (
      await db
        .doc(`companies/${companyId}/devices/${deviceId}/projection/state`)
        .get()
    ).data()!;
    expect(stateAfter.appliedSeq).toBe(3);
    expect(stateAfter.pendingSeqs).toEqual([]);

    const levelData = (
      await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get()
    ).data()!;
    expect(levelData.quantityMilli).toBe(-4000);
    expect(levelData.lastSeqByDevice).toEqual({ [deviceId]: 3 });

    // Deterministic stockMovements exist for tracked product, NOT for service.
    const m2 = await db
      .doc(
        `companies/${companyId}/stockMovements/${buildStockMovementId("SALE", sale2Id, 1)}`
      )
      .get();
    const m3 = await db
      .doc(
        `companies/${companyId}/stockMovements/${buildStockMovementId("SALE", sale3Id, 1)}`
      )
      .get();
    const mService = await db
      .doc(
        `companies/${companyId}/stockMovements/${buildStockMovementId("SALE", sale3Id, 2)}`
      )
      .get();
    expect(m2.exists).toBe(true);
    expect(m2.data()?.unitCost).toBe(2000); // fallback from product.costPrice
    expect(m3.exists).toBe(true);
    expect(mService.exists).toBe(false);

    // Duplicate delivery of seq 2 and seq 3 -> strictly idempotent no-op!
    await fireCreatedTrigger(companyId, "sales", sale2Id, sale2Data, {
      writeToFirestore: false,
    });
    await fireCreatedTrigger(companyId, "sales", sale3Id, sale3Data, {
      writeToFirestore: false,
    });
    const levelAfterDup = (
      await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get()
    ).data()!;
    expect(levelAfterDup.quantityMilli).toBe(-4000);
    expect(levelAfterDup.lastSeqByDevice).toEqual({ [deviceId]: 3 });
  });

  it("AC #4: two devices offline sell the same item -> both accepted, stock goes negative, oversold alert written (and resolves on restock)", async () => {
    const companyId = ulids.next();
    const branchId = ulids.next();
    const deviceA = ulids.next();
    const deviceB = ulids.next();
    const deviceAdmin = ulids.next();
    const prodId = ulids.next();

    await db.doc(`companies/${companyId}`).set({ status: "active" });
    await db.doc(`companies/${companyId}/products/${prodId}`).set({
      name: "سكر 1 كيلو",
      trackStock: true,
      costPrice: 3000,
      revision: 1,
    });

    const baseMs = Date.UTC(2026, 11, 15, 11, 0, 0);

    // Opening stock: 5 units (5000 milli).
    const openId = ulids.next(baseMs);
    await fireCreatedTrigger(companyId, "openingBalances", openId, {
      id: openId,
      branchId,
      deviceId: deviceAdmin,
      deviceSeq: 1,
      deviceTimeMs: baseMs,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodId, quantityMilli: 5000, unitCost: 3000 }],
    });

    // Device A offline sells 4 units; Device B offline sells 3 units.
    const saleAId = ulids.next(baseMs + 1000);
    const saleBId = ulids.next(baseMs + 1500);
    await fireCreatedTrigger(companyId, "sales", saleAId, {
      id: saleAId,
      branchId,
      deviceId: deviceA,
      deviceSeq: 1,
      deviceTimeMs: baseMs + 1000,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodId, quantityMilli: 4000, unitCost: 3000 }],
    });
    await fireCreatedTrigger(companyId, "sales", saleBId, {
      id: saleBId,
      branchId,
      deviceId: deviceB,
      deviceSeq: 1,
      deviceTimeMs: baseMs + 1500,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodId, quantityMilli: 3000, unitCost: 3000 }],
    });

    const levelId = buildStockLevelId(branchId, prodId);
    const alertId = buildNegativeStockAlertId(branchId, prodId);
    const level = (
      await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get()
    ).data()!;
    expect(level.quantityMilli).toBe(-2000);
    expect(level.oversold).toBe(true);
    expect(level.flags).toEqual(["oversold"]);
    expect(level.lastSeqByDevice).toEqual({
      [deviceAdmin]: 1,
      [deviceA]: 1,
      [deviceB]: 1,
    });

    const alert = (
      await db.doc(`companies/${companyId}/stockAlerts/${alertId}`).get()
    ).data()!;
    expect(alert.type).toBe("negative_stock");
    expect(alert.flag).toBe("oversold");
    expect(alert.quantityMilli).toBe(-2000);
    expect(alert.resolved).toBe(false);

    // Receiving a PURCHASE of +6 units brings stock back to +4000, updates
    // weighted average cost (`oldQty <= 0` -> inCost = 3400), and resolves alert.
    const purchaseId = ulids.next(baseMs + 2000);
    await fireCreatedTrigger(companyId, "purchases", purchaseId, {
      id: purchaseId,
      branchId,
      deviceId: deviceAdmin,
      deviceSeq: 2,
      deviceTimeMs: baseMs + 2000,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodId, quantityMilli: 6000, unitCost: 3400 }],
    });

    const levelAfterPurchase = (
      await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get()
    ).data()!;
    expect(levelAfterPurchase.quantityMilli).toBe(4000);
    expect(levelAfterPurchase.oversold).toBe(false);
    expect(levelAfterPurchase.flags).toEqual([]);

    const alertAfterPurchase = (
      await db.doc(`companies/${companyId}/stockAlerts/${alertId}`).get()
    ).data()!;
    expect(alertAfterPurchase.resolved).toBe(true);

    const productAfterPurchase = (
      await db.doc(`companies/${companyId}/products/${prodId}`).get()
    ).data()!;
    expect(productAfterPurchase.costPrice).toBe(3400);
  });

  it("writes projectionFailures on permanent errors without stalling the till, recovers via sweeper after code fix without mutating source docs, and isolates per-device sweeper errors (Findings #1 & #2)", async () => {
    const companyId = ulids.next();
    const branchId = ulids.next();
    const devicePermanent = ulids.next();
    const devicePoisonedSweep = ulids.next();
    const deviceHealthySweep = ulids.next();
    const deviceDeadLetter = ulids.next();
    const prodId = ulids.next();

    await db.doc(`companies/${companyId}`).set({ status: "active" });
    const baseMs = Date.UTC(2026, 11, 15, 12, 0, 0);

    // 1) Finding #2: Permanent failure on seq 1 does NOT stall seq 2 & seq 3!
    //    Register a custom collection delegating to the real `sales` mapper
    //    with a toggleable bug so the immutable source doc is never edited and
    //    the background Functions Emulator does not race the test.
    let simulateBuggyMapper = true;
    registerCollectionProjector("testSalesPerm", (ctx) => {
      if (simulateBuggyMapper && ctx.data.triggerBug === true) {
        throw new PermanentProjectionError("Simulated mapper bug for seq 1");
      }
      return deriveMovementsForDocument({ ...ctx, collection: "sales" });
    });
    registerCollectionProjector("testSalesSweep", (ctx) =>
      deriveMovementsForDocument({ ...ctx, collection: "sales" })
    );

    try {
      const seq1BuggyId = ulids.next(baseMs);
      const seq2ValidId = ulids.next(baseMs + 100);
      const seq3ValidId = ulids.next(baseMs + 200);

      // Seq 1 fails permanently -> writes projectionFailures, advances
      // appliedSeq to 1 with skippedSeqs: [1].
      await fireCreatedTrigger(companyId, "testSalesPerm", seq1BuggyId, {
        id: seq1BuggyId,
        branchId,
        deviceId: devicePermanent,
        deviceSeq: 1,
        deviceTimeMs: baseMs,
        businessDay: "20261215",
        triggerBug: true,
        lines: [{ lineNo: 1, productId: prodId, quantityMilli: 2000 }],
      });

      const permFailureRef = db.doc(
        `companies/${companyId}/projectionFailures/testSalesPerm_${seq1BuggyId}`
      );
      expect((await permFailureRef.get()).data()?.status).toBe("failed");
      expect((await permFailureRef.get()).data()?.errorKind).toBe("permanent");

      // Seq 2 and Seq 3 arrive right after -> NOT stalled! They apply immediately.
      await fireCreatedTrigger(companyId, "testSalesPerm", seq2ValidId, {
        id: seq2ValidId,
        branchId,
        deviceId: devicePermanent,
        deviceSeq: 2,
        deviceTimeMs: baseMs + 100,
        businessDay: "20261215",
        lines: [{ lineNo: 1, productId: prodId, quantityMilli: 1000 }],
      });
      await fireCreatedTrigger(companyId, "testSalesPerm", seq3ValidId, {
        id: seq3ValidId,
        branchId,
        deviceId: devicePermanent,
        deviceSeq: 3,
        deviceTimeMs: baseMs + 200,
        businessDay: "20261215",
        lines: [{ lineNo: 1, productId: prodId, quantityMilli: 500 }],
      });

      const devPermStateBeforeFix = (
        await db
          .doc(
            `companies/${companyId}/devices/${devicePermanent}/projection/state`
          )
          .get()
      ).data()!;
      expect(devPermStateBeforeFix.appliedSeq).toBe(3);
      expect(devPermStateBeforeFix.skippedSeqs).toEqual([1]);

      const levelId = buildStockLevelId(branchId, prodId);
      expect(
        (await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get())
          .data()?.quantityMilli
      ).toBe(-1500);

      // "Deploy code fix" (source doc is NOT mutated!) -> sweeper replays seq 1
      // idempotently via bypassAppliedSeqCheck, clears skippedSeqs, resolves failure!
      simulateBuggyMapper = false;
      const fixSweep = await sweepStuckProjections(db, {
        companyId,
        nowMs: baseMs + 1000,
      });
      expect(fixSweep.failuresRetried).toBe(1);
      expect(fixSweep.failuresResolved).toBe(1);
      expect((await permFailureRef.get()).data()?.status).toBe("resolved");
      expect(
        (
          await db
            .doc(
              `companies/${companyId}/devices/${devicePermanent}/projection/state`
            )
            .get()
        ).data()?.skippedSeqs
      ).toEqual([]);
      // -1500 (seq 2 + 3) + -2000 (seq 1 replayed after fix) = -3500!
      expect(
        (await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get())
          .data()?.quantityMilli
      ).toBe(-3500);

      // 2) Transient error retries up to maxRetries (3) then records projectionFailures.
      const transientSaleId = ulids.next(baseMs + 500);
      const transientData = {
        id: transientSaleId,
        branchId,
        deviceId: ulids.next(),
        deviceSeq: 1,
        deviceTimeMs: baseMs + 500,
        businessDay: "20261215",
        lines: [{ lineNo: 1, productId: prodId, quantityMilli: 1000 }],
      };
      const failingDb = Object.create(db) as Firestore;
      failingDb.runTransaction = (() =>
        Promise.reject(
          Object.assign(new Error("ABORTED: contention"), { code: 10 })
        )) as Firestore["runTransaction"];

      await expect(
        handleDocumentCreatedEvent(
          failingDb,
          {
            companyId,
            collection: "testSalesSweep",
            docId: transientSaleId,
            data: transientData,
          },
          { maxRetries: 3, nowMs: baseMs + 1000 }
        )
      ).rejects.toThrow("ABORTED");
      await expect(
        handleDocumentCreatedEvent(
          failingDb,
          {
            companyId,
            collection: "testSalesSweep",
            docId: transientSaleId,
            data: transientData,
          },
          { maxRetries: 3, nowMs: baseMs + 2000 }
        )
      ).rejects.toThrow("ABORTED");

      const exhaustedOutcome = await handleDocumentCreatedEvent(
        failingDb,
        {
          companyId,
          collection: "testSalesSweep",
          docId: transientSaleId,
          data: transientData,
        },
        { maxRetries: 3, nowMs: baseMs + 3000 }
      );
      expect(exhaustedOutcome.status).toBe("recorded_failure");
      const transientFailureSnap = await db
        .doc(
          `companies/${companyId}/projectionFailures/testSalesSweep_${transientSaleId}`
        )
        .get();
      expect(transientFailureSnap.data()?.status).toBe("failed");
      expect(transientFailureSnap.data()?.errorKind).toBe("exhausted_retries");
      expect(transientFailureSnap.data()?.attempts).toBe(3);
      await db
        .doc(`companies/${companyId}/testSalesSweep/${transientSaleId}`)
        .set(transientData);

      // 3) Finding #1: Sweeper fault isolation across two devices —
      //    `devicePoisonedSweep` has a permanently malformed doc at appliedSeq+1,
      //    while `deviceHealthySweep` has a valid missed doc at appliedSeq+1.
      //    Sweeper MUST NOT crash: it records the poisoned doc failure AND recovers
      //    `deviceHealthySweep` in the same run!
      const poisonedDocId = ulids.next(baseMs + 3500);
      const healthyDocId = ulids.next(baseMs + 3600);
      await db.doc(`companies/${companyId}/devices/${devicePoisonedSweep}`).set({
        branchId,
        status: "active",
        lastAckedSeq: 1,
        lastSyncAt: Timestamp.fromMillis(baseMs - 20 * 60 * 1000),
      });
      await db.doc(`companies/${companyId}/devices/${deviceHealthySweep}`).set({
        branchId,
        status: "active",
        lastAckedSeq: 1,
        lastSyncAt: Timestamp.fromMillis(baseMs - 20 * 60 * 1000),
      });
      await db
        .doc(`companies/${companyId}/testSalesSweep/${poisonedDocId}`)
        .set({
          id: poisonedDocId,
          branchId,
          deviceId: devicePoisonedSweep,
          deviceSeq: 1,
          deviceTimeMs: baseMs + 3500,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prodId, quantityMilli: 3.75 }],
        });
      await db
        .doc(`companies/${companyId}/testSalesSweep/${healthyDocId}`)
        .set({
          id: healthyDocId,
          branchId,
          deviceId: deviceHealthySweep,
          deviceSeq: 1,
          deviceTimeMs: baseMs + 3600,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prodId, quantityMilli: 250 }],
        });

      // 4) Also seed a device with a stuck pending queue behind a dead-lettered seq 1.
      const stuckSale2Id = ulids.next(baseMs + 4000);
      await db.doc(`companies/${companyId}/devices/${deviceDeadLetter}`).set({
        branchId,
        status: "active",
        lastAckedSeq: 2,
        lastSyncAt: Timestamp.fromMillis(baseMs - 20 * 60 * 1000),
      });
      await db
        .doc(`companies/${companyId}/syncDeadLetters/${deviceDeadLetter}_1`)
        .set({ id: `${deviceDeadLetter}_1`, reason: "hash_conflict" });
      await db
        .doc(`companies/${companyId}/testSalesSweep/${stuckSale2Id}`)
        .set({
          id: stuckSale2Id,
          branchId,
          deviceId: deviceDeadLetter,
          deviceSeq: 2,
          deviceTimeMs: baseMs + 4000,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prodId, quantityMilli: 500 }],
        });
      await db
        .doc(
          `companies/${companyId}/devices/${deviceDeadLetter}/projection/state`
        )
        .set({
          companyId,
          deviceId: deviceDeadLetter,
          appliedSeq: 0,
          pending: {
            "2": {
              collection: "testSalesSweep",
              docId: stuckSale2Id,
              queuedAtMs: baseMs - 15 * 60 * 1000,
            },
          },
          pendingSeqs: [2],
          skippedSeqs: [],
          oldestPendingAt: Timestamp.fromMillis(baseMs - 15 * 60 * 1000),
        });

      const summary = await sweepStuckProjections(db, {
        companyId,
        nowMs: baseMs + 5000,
        stuckThresholdMs: 10 * 60 * 1000,
      });
      expect(summary.companiesScanned).toBe(1);
      expect(summary.failuresRetried).toBe(1);
      expect(summary.failuresResolved).toBe(1);
      expect(summary.deadLetterGapsSkipped).toBe(1);
      expect(summary.deviceErrorsRecorded).toBe(1);

      // Poisoned device logged failure under its own docId and advanced past seq 1;
      // healthy device STILL recovered its missed seq 1 in the same sweep!
      const poisonedFailSnap = await db
        .doc(
          `companies/${companyId}/projectionFailures/testSalesSweep_${poisonedDocId}`
        )
        .get();
      expect(poisonedFailSnap.exists).toBe(true);
      expect(poisonedFailSnap.data()?.errorKind).toBe("permanent");

      const healthyStateAfter = (
        await db
          .doc(
            `companies/${companyId}/devices/${deviceHealthySweep}/projection/state`
          )
          .get()
      ).data()!;
      expect(healthyStateAfter.appliedSeq).toBe(1);

      const dlState = (
        await db
          .doc(
            `companies/${companyId}/devices/${deviceDeadLetter}/projection/state`
          )
          .get()
      ).data()!;
      expect(dlState.appliedSeq).toBe(2);
      expect(dlState.pendingSeqs).toEqual([]);

      const levelAfterSweep = (
        await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get()
      ).data()!;
      // -3500 (devicePermanent) - 1000 (transientSale) - 250 (deviceHealthySweep) - 500 (stuckSale2) = -5250
      expect(levelAfterSweep.quantityMilli).toBe(-5250);

      // Smoke-test invoking the scheduled Cloud Function handler itself.
      await sweepProjections.run({ scheduleTime: new Date().toISOString() });
    } finally {
      resetProjectorRegistry();
    }
  });

  it("Finding #3: a malformed pending successor commits the valid arriving prefix and blames the bad pending doc's own ID (draining valid seqs after it)", async () => {
    const companyId = ulids.next();
    const branchId = ulids.next();
    const deviceId = ulids.next();
    const prodId = ulids.next();

    await db.doc(`companies/${companyId}`).set({ status: "active" });
    const baseMs = Date.UTC(2026, 11, 15, 12, 30, 0);

    registerCollectionProjector("testSalesPending", (ctx) =>
      deriveMovementsForDocument({ ...ctx, collection: "sales" })
    );

    try {
      const seq1ValidId = ulids.next(baseMs);
      const seq2BadId = ulids.next(baseMs + 1000);
      const seq3ValidId = ulids.next(baseMs + 2000);

      // Seed seq 2 (malformed fractional qty) and seq 3 (valid) in Firestore
      // and place them in `pending` before seq 1 arrives.
      await db.doc(`companies/${companyId}/testSalesPending/${seq2BadId}`).set({
        id: seq2BadId,
        branchId,
        deviceId,
        deviceSeq: 2,
        deviceTimeMs: baseMs + 1000,
        businessDay: "20261215",
        lines: [{ lineNo: 1, productId: prodId, quantityMilli: 1.5 }],
      });
      await db
        .doc(`companies/${companyId}/testSalesPending/${seq3ValidId}`)
        .set({
          id: seq3ValidId,
          branchId,
          deviceId,
          deviceSeq: 3,
          deviceTimeMs: baseMs + 2000,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prodId, quantityMilli: 3000 }],
        });
      await db
        .doc(`companies/${companyId}/devices/${deviceId}/projection/state`)
        .set({
          companyId,
          deviceId,
          appliedSeq: 0,
          pending: {
            "2": {
              collection: "testSalesPending",
              docId: seq2BadId,
              queuedAtMs: baseMs,
            },
            "3": {
              collection: "testSalesPending",
              docId: seq3ValidId,
              queuedAtMs: baseMs,
            },
          },
          pendingSeqs: [2, 3],
          skippedSeqs: [],
          oldestPendingAt: Timestamp.fromMillis(baseMs),
        });

      // Now valid seq 1 arrives!
      await fireCreatedTrigger(companyId, "testSalesPending", seq1ValidId, {
        id: seq1ValidId,
        branchId,
        deviceId,
        deviceSeq: 1,
        deviceTimeMs: baseMs,
        businessDay: "20261215",
        lines: [{ lineNo: 1, productId: prodId, quantityMilli: 1000 }],
      });

      // Valid seq 1 has NO failure record!
      expect(
        (
          await db
            .doc(
              `companies/${companyId}/projectionFailures/testSalesPending_${seq1ValidId}`
            )
            .get()
        ).exists
      ).toBe(false);

      // Failure is recorded under the BAD pending doc's OWN ID (`seq2BadId`)!
      const badPendingFailure = await db
        .doc(
          `companies/${companyId}/projectionFailures/testSalesPending_${seq2BadId}`
        )
        .get();
      expect(badPendingFailure.exists).toBe(true);
      expect(badPendingFailure.data()?.errorKind).toBe("permanent");
      expect(badPendingFailure.data()?.docId).toBe(seq2BadId);

      // Both valid seq 1 (-1000) AND valid seq 3 (-3000) applied cleanly!
      const state = (
        await db
          .doc(`companies/${companyId}/devices/${deviceId}/projection/state`)
          .get()
      ).data()!;
      expect(state.appliedSeq).toBe(3);
      expect(state.skippedSeqs).toEqual([2]);
      expect(state.pendingSeqs).toEqual([]);

      const level = (
        await db
          .doc(
            `companies/${companyId}/stockLevels/${buildStockLevelId(branchId, prodId)}`
          )
          .get()
      ).data()!;
      expect(level.quantityMilli).toBe(-4000);
    } finally {
      resetProjectorRegistry();
    }
  });

  it("AC #5 (Finding #4): projector replays from scratch to identical stockLevels, stockMovements.unitCost, and products.costPrice across PURCHASE weighted cost and dead-letter gaps", async () => {
    const companyId = ulids.next();
    const branchA = ulids.next();
    const branchB = ulids.next();
    const devA1 = ulids.next();
    const devA2 = ulids.next();
    const devB1 = ulids.next();
    const prod1 = ulids.next();
    const prod2 = ulids.next();

    await db.doc(`companies/${companyId}`).set({ status: "active" });
    await db.doc(`companies/${companyId}/products/${prod1}`).set({
      name: "أرز 1 كيلو",
      trackStock: true,
      costPrice: 0,
      revision: 1,
    });
    await db.doc(`companies/${companyId}/products/${prod2}`).set({
      name: "زيت 1 لتر",
      trackStock: true,
      costPrice: 0,
      revision: 1,
    });
    await db.doc(`companies/${companyId}/devices/${devA1}`).set({ branchId: branchA });
    await db.doc(`companies/${companyId}/devices/${devA2}`).set({
      branchId: branchA,
      lastAckedSeq: 3,
      lastSyncAt: Timestamp.fromMillis(Date.UTC(2026, 11, 15, 12, 0, 0)),
    });
    await db.doc(`companies/${companyId}/devices/${devB1}`).set({ branchId: branchB });

    // Seed a dead-lettered seq 1 on devA2 (so devA2's real docs start at seq 2).
    await db
      .doc(`companies/${companyId}/syncDeadLetters/${devA2}_1`)
      .set({ id: `${devA2}_1`, deviceId: devA2, seq: 1, reason: "hash_conflict" });

    const t0 = Date.UTC(2026, 11, 15, 13, 0, 0);

    // Live stream (opening sets initial cost, purchase updates weighted avg cost,
    // sale omits unitCost so it inherits computed product.costPrice, plus devA2
    // docs after dead-letter gap seq 1, transfer out/in, count, and waste).
    const docs: Array<{
      collection: string;
      docId: string;
      data: Record<string, unknown>;
    }> = [
      {
        collection: "openingBalances",
        docId: ulids.next(t0),
        data: {
          branchId: branchA,
          deviceId: devA1,
          deviceSeq: 1,
          deviceTimeMs: t0,
          businessDay: "20261215",
          lines: [
            { lineNo: 1, productId: prod1, quantityMilli: 10000, unitCost: 1000 },
            { lineNo: 2, productId: prod2, quantityMilli: 5000, unitCost: 2000 },
          ],
        },
      },
      {
        collection: "purchases",
        docId: ulids.next(t0 + 1000),
        data: {
          branchId: branchA,
          deviceId: devA1,
          deviceSeq: 2,
          deviceTimeMs: t0 + 1000,
          businessDay: "20261215",
          // Weighted avg cost: (10000*1000 + 5000*1300) / 15000 = 1100
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 5000, unitCost: 1300 }],
        },
      },
      {
        collection: "sales",
        docId: ulids.next(t0 + 2000),
        data: {
          branchId: branchA,
          deviceId: devA1,
          deviceSeq: 3,
          deviceTimeMs: t0 + 2000,
          businessDay: "20261215",
          // Omit unitCost so projector fills fallback from products/{prod1}.costPrice (1100)
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 6000 }],
        },
      },
      {
        collection: "sales",
        docId: ulids.next(t0 + 2500),
        data: {
          branchId: branchA,
          deviceId: devA2,
          deviceSeq: 2, // seq 1 is in syncDeadLetters!
          deviceTimeMs: t0 + 2500,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prod2, quantityMilli: 7000 }],
        },
      },
      {
        collection: "saleReturns",
        docId: ulids.next(t0 + 3000),
        data: {
          branchId: branchA,
          deviceId: devA2,
          deviceSeq: 3,
          deviceTimeMs: t0 + 3000,
          businessDay: "20261215",
          restock: true,
          lines: [{ lineNo: 1, productId: prod2, quantityMilli: 1000 }],
        },
      },
      {
        collection: "stockTransfers",
        docId: ulids.next(t0 + 4000),
        data: {
          fromBranchId: branchA,
          toBranchId: branchB,
          deviceId: devA1,
          deviceSeq: 4,
          deviceTimeMs: t0 + 4000,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 3000 }],
        },
      },
      {
        collection: "transferReceipts",
        docId: ulids.next(t0 + 5000),
        data: {
          fromBranchId: branchA,
          toBranchId: branchB,
          deviceId: devB1,
          deviceSeq: 1,
          deviceTimeMs: t0 + 5000,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 3000 }],
        },
      },
      {
        collection: "stockCounts",
        docId: ulids.next(t0 + 6000),
        data: {
          branchId: branchB,
          deviceId: devB1,
          deviceSeq: 2,
          deviceTimeMs: t0 + 6000,
          businessDay: "20261215",
          items: [{ lineNo: 1, productId: prod1, diffMilli: -250 }],
        },
      },
      {
        collection: "stockWaste",
        docId: ulids.next(t0 + 7000),
        data: {
          branchId: branchA,
          deviceId: devA1,
          deviceSeq: 5,
          deviceTimeMs: t0 + 7000,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 500 }],
        },
      },
    ];

    async function waitForProjectionCondition(
      predicate: () => Promise<boolean>,
      timeoutMs = 15000
    ): Promise<void> {
      const deadline = Date.now() + timeoutMs;
      while (Date.now() < deadline) {
        if (await predicate()) return;
        await new Promise((resolve) => setTimeout(resolve, 40));
      }
      throw new Error("Timed out waiting for live Functions Emulator projector triggers.");
    }

    async function readDeviceState(did: string) {
      const snap = await db
        .doc(`companies/${companyId}/devices/${did}/projection/state`)
        .get();
      return snap.exists
        ? (snap.data() as { appliedSeq?: number; pendingSeqs?: number[] })
        : {};
    }

    async function isFunctionsEmulatorRunning(): Promise<boolean> {
      if (process.env.FUNCTIONS_EMULATOR_HOST) return true;
      const hub = process.env.FIREBASE_EMULATOR_HUB;
      if (!hub) return false;
      try {
        const res = await fetch(`http://${hub}/emulators`);
        if (!res.ok) return false;
        const json = (await res.json()) as Record<string, unknown>;
        return Boolean(json.functions);
      } catch {
        return false;
      }
    }

    if (await isFunctionsEmulatorRunning()) {
      // Let the live Functions Emulator trigger project each doc so every
      // background event has demonstrably settled before rebuild wipes state.
      await db
        .doc(`companies/${companyId}/${docs[0]!.collection}/${docs[0]!.docId}`)
        .set({ id: docs[0]!.docId, ...docs[0]!.data });
      await waitForProjectionCondition(
        async () => (await readDeviceState(devA1)).appliedSeq === 1
      );

      await db
        .doc(`companies/${companyId}/${docs[1]!.collection}/${docs[1]!.docId}`)
        .set({ id: docs[1]!.docId, ...docs[1]!.data });
      await waitForProjectionCondition(
        async () => (await readDeviceState(devA1)).appliedSeq === 2
      );

      for (const d of docs.slice(2)) {
        await db
          .doc(`companies/${companyId}/${d.collection}/${d.docId}`)
          .set({ id: d.docId, ...d.data });
      }
      await waitForProjectionCondition(async () => {
        const [a1, b1, a2] = await Promise.all([
          readDeviceState(devA1),
          readDeviceState(devB1),
          readDeviceState(devA2),
        ]);
        return (
          a1.appliedSeq === 5 &&
          b1.appliedSeq === 2 &&
          Array.isArray(a2.pendingSeqs) &&
          a2.pendingSeqs.length === 2
        );
      });
    } else {
      for (const d of docs) {
        await fireCreatedTrigger(companyId, d.collection, d.docId, {
          id: d.docId,
          ...d.data,
        });
      }
    }

    // Run sweeper (simulating >10m later) so devA2's dead-letter seq 1 is
    // skipped and devA2 seq 2 & seq 3 drain in live operation.
    const liveSweep = await sweepStuckProjections(db, {
      companyId,
      nowMs: t0 + 20 * 60 * 1000,
      stuckThresholdMs: 10 * 60 * 1000,
    });
    expect(liveSweep.deadLetterGapsSkipped).toBe(1);
    expect(liveSweep.pendingRecovered).toBe(2);

    async function snapshotState() {
      const levelsSnap = await db
        .collection(`companies/${companyId}/stockLevels`)
        .get();
      const levels: Record<string, unknown> = {};
      for (const doc of levelsSnap.docs) {
        const d = doc.data();
        levels[doc.id] = {
          quantityMilli: d.quantityMilli,
          lastSeqByDevice: d.lastSeqByDevice,
          oversold: d.oversold,
          flags: d.flags,
        };
      }

      const movesSnap = await db
        .collection(`companies/${companyId}/stockMovements`)
        .get();
      const movements: Record<
        string,
        { quantityMilli: unknown; unitCost: unknown; createdBy: unknown }
      > = {};
      for (const doc of movesSnap.docs) {
        const d = doc.data();
        movements[doc.id] = {
          quantityMilli: d.quantityMilli,
          unitCost: d.unitCost,
          createdBy: d.createdBy ?? null,
        };
      }

      const prod1Cost = (
        await db.doc(`companies/${companyId}/products/${prod1}`).get()
      ).data()?.costPrice;
      const prod2Cost = (
        await db.doc(`companies/${companyId}/products/${prod2}`).get()
      ).data()?.costPrice;

      return { levels, movements, prod1Cost, prod2Cost };
    }

    const beforeReplay = await snapshotState();
    expect(beforeReplay.prod1Cost).toBe(1100);
    expect(beforeReplay.prod2Cost).toBe(2000);
    expect(
      (beforeReplay.levels[buildStockLevelId(branchA, prod1)] as { quantityMilli: number })
        ?.quantityMilli
    ).toBe(5500);
    expect(
      (beforeReplay.levels[buildStockLevelId(branchA, prod2)] as { quantityMilli: number })
        ?.quantityMilli
    ).toBe(-1000);
    expect(
      (beforeReplay.levels[buildStockLevelId(branchB, prod1)] as { quantityMilli: number })
        ?.quantityMilli
    ).toBe(2750);

    // Replay from scratch and verify bit-for-bit identical stockLevels,
    // stockMovements (including every unitCost!), and products.costPrice!
    const rebuildSummary = await rebuildCompanyStockLevels(db, companyId, {
      nowMs: t0 + 30 * 60 * 1000,
    });
    expect(rebuildSummary.replayedDocs).toBe(docs.length);
    expect(rebuildSummary.appliedDocs).toBe(docs.length);
    expect(rebuildSummary.deadLetterGapsSkipped).toBe(1);
    expect(rebuildSummary.stockLevelCount).toBe(3);

    const afterReplay = await snapshotState();
    expect(afterReplay).toEqual(beforeReplay);
  });
});
