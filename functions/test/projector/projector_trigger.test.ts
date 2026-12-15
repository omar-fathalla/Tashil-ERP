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
  handleDocumentCreatedEvent,
  projectDeviceDocument,
  rebuildCompanyStockLevels,
  sweepProjections,
  sweepStuckProjections,
} from "../../src/projector";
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

  it("writes projectionFailures on permanent errors and after N transient retries, and scheduled sweeper recovers failures and stuck pending queues", async () => {
    const companyId = ulids.next();
    const branchId = ulids.next();
    const deviceId = ulids.next();
    const deviceDeadLetter = ulids.next();
    const prodId = ulids.next();

    await db.doc(`companies/${companyId}`).set({ status: "active" });
    const baseMs = Date.UTC(2026, 11, 15, 12, 0, 0);

    // 1) Permanent error -> writes projectionFailures immediately without throwing.
    const badSaleId = ulids.next(baseMs);
    await fireCreatedTrigger(companyId, "sales", badSaleId, {
      id: badSaleId,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTimeMs: baseMs,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodId, quantityMilli: 2.5 }],
    });

    const permFailureRef = db.doc(
      `companies/${companyId}/projectionFailures/sales_${badSaleId}`
    );
    const permFailure = (await permFailureRef.get()).data()!;
    expect(permFailure.status).toBe("failed");
    expect(permFailure.errorKind).toBe("permanent");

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
          collection: "sales",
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
          collection: "sales",
          docId: transientSaleId,
          data: transientData,
        },
        { maxRetries: 3, nowMs: baseMs + 2000 }
      )
    ).rejects.toThrow("ABORTED");

    // 3rd attempt reaches maxRetries -> stops throwing and writes status: "failed".
    const exhaustedOutcome = await handleDocumentCreatedEvent(
      failingDb,
      {
        companyId,
        collection: "sales",
        docId: transientSaleId,
        data: transientData,
      },
      { maxRetries: 3, nowMs: baseMs + 3000 }
    );
    expect(exhaustedOutcome.status).toBe("recorded_failure");
    const transientFailureSnap = await db
      .doc(`companies/${companyId}/projectionFailures/sales_${transientSaleId}`)
      .get();
    expect(transientFailureSnap.data()?.status).toBe("failed");
    expect(transientFailureSnap.data()?.errorKind).toBe("exhausted_retries");
    expect(transientFailureSnap.data()?.attempts).toBe(3);

    // Fix the source doc of badSaleId + write transientSaleId, then run sweeper!
    await db.doc(`companies/${companyId}/sales/${badSaleId}`).set({
      id: badSaleId,
      branchId,
      deviceId,
      deviceSeq: 1,
      deviceTimeMs: baseMs,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodId, quantityMilli: 2000 }],
    });
    await db.doc(`companies/${companyId}/sales/${transientSaleId}`).set(transientData);

    // 3) Also seed a device with a stuck pending queue behind a dead-lettered seq 1.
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
    await db.doc(`companies/${companyId}/sales/${stuckSale2Id}`).set({
      id: stuckSale2Id,
      branchId,
      deviceId: deviceDeadLetter,
      deviceSeq: 2,
      deviceTimeMs: baseMs + 4000,
      businessDay: "20261215",
      lines: [{ lineNo: 1, productId: prodId, quantityMilli: 500 }],
    });
    // Force stuck state (pending seq 2 queued 15 minutes ago, appliedSeq = 0).
    await db
      .doc(`companies/${companyId}/devices/${deviceDeadLetter}/projection/state`)
      .set({
        companyId,
        deviceId: deviceDeadLetter,
        appliedSeq: 0,
        pending: {
          "2": {
            collection: "sales",
            docId: stuckSale2Id,
            queuedAtMs: baseMs - 15 * 60 * 1000,
          },
        },
        pendingSeqs: [2],
        oldestPendingAt: Timestamp.fromMillis(baseMs - 15 * 60 * 1000),
      });

    const summary = await sweepStuckProjections(db, {
      companyId,
      nowMs: baseMs + 5000,
      stuckThresholdMs: 10 * 60 * 1000,
    });
    expect(summary.companiesScanned).toBe(1);
    expect(summary.failuresRetried).toBe(2);
    expect(summary.failuresResolved).toBe(2);
    expect(summary.deadLetterGapsSkipped).toBe(1);
    expect(summary.pendingRecovered).toBe(1);

    expect((await permFailureRef.get()).data()?.status).toBe("resolved");
    const dlState = (
      await db
        .doc(`companies/${companyId}/devices/${deviceDeadLetter}/projection/state`)
        .get()
    ).data()!;
    expect(dlState.appliedSeq).toBe(2);
    expect(dlState.pendingSeqs).toEqual([]);

    const levelId = buildStockLevelId(branchId, prodId);
    const levelAfterSweep = (
      await db.doc(`companies/${companyId}/stockLevels/${levelId}`).get()
    ).data()!;
    // -2000 (badSale fixed) - 1000 (transientSale) - 500 (stuckSale2) = -3500
    expect(levelAfterSweep.quantityMilli).toBe(-3500);

    // Smoke-test invoking the scheduled Cloud Function handler itself.
    await sweepProjections.run({ scheduleTime: new Date().toISOString() });
  });

  it("AC #5: projector replays from scratch to identical stockLevels across multiple devices, branches, and movement types", async () => {
    const companyId = ulids.next();
    const branchA = ulids.next();
    const branchB = ulids.next();
    const devA1 = ulids.next();
    const devA2 = ulids.next();
    const devB1 = ulids.next();
    const prod1 = ulids.next();
    const prod2 = ulids.next();

    await db.doc(`companies/${companyId}`).set({ status: "active" });
    await db.doc(`companies/${companyId}/devices/${devA1}`).set({ branchId: branchA });
    await db.doc(`companies/${companyId}/devices/${devA2}`).set({ branchId: branchA });
    await db.doc(`companies/${companyId}/devices/${devB1}`).set({ branchId: branchB });

    const t0 = Date.UTC(2026, 11, 15, 13, 0, 0);

    // Live stream (mix of opening, purchase, 2 offline devices selling, return,
    // transfer out/in, stock count variance, and waste).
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
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 6000, unitCost: 1100 }],
        },
      },
      {
        collection: "sales",
        docId: ulids.next(t0 + 2500),
        data: {
          branchId: branchA,
          deviceId: devA2,
          deviceSeq: 1,
          deviceTimeMs: t0 + 2500,
          businessDay: "20261215",
          lines: [{ lineNo: 1, productId: prod2, quantityMilli: 7000, unitCost: 2000 }],
        },
      },
      {
        collection: "saleReturns",
        docId: ulids.next(t0 + 3000),
        data: {
          branchId: branchA,
          deviceId: devA2,
          deviceSeq: 2,
          deviceTimeMs: t0 + 3000,
          businessDay: "20261215",
          restock: true,
          lines: [{ lineNo: 1, productId: prod2, quantityMilli: 1000, unitCost: 2000 }],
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
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 3000, unitCost: 1100 }],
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
          lines: [{ lineNo: 1, productId: prod1, quantityMilli: 3000, unitCost: 1100 }],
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

    for (const d of docs) {
      await fireCreatedTrigger(companyId, d.collection, d.docId, {
        id: d.docId,
        ...d.data,
      });
    }

    async function snapshotStockLevels(): Promise<
      Record<
        string,
        {
          quantityMilli: unknown;
          lastSeqByDevice: unknown;
          oversold: unknown;
          flags: unknown;
        }
      >
    > {
      const snap = await db
        .collection(`companies/${companyId}/stockLevels`)
        .get();
      const out: Record<
        string,
        {
          quantityMilli: unknown;
          lastSeqByDevice: unknown;
          oversold: unknown;
          flags: unknown;
        }
      > = {};
      for (const doc of snap.docs) {
        const d = doc.data();
        out[doc.id] = {
          quantityMilli: d.quantityMilli,
          lastSeqByDevice: d.lastSeqByDevice,
          oversold: d.oversold,
          flags: d.flags,
        };
      }
      return out;
    }

    const beforeReplay = await snapshotStockLevels();
    const movementsBefore = (
      await db.collection(`companies/${companyId}/stockMovements`).get()
    ).docs
      .map((d) => d.id)
      .sort();

    // Expected quantities:
    // branchA_prod1 = 10000 + 5000 - 6000 - 3000 - 500 = 5500
    // branchA_prod2 = 5000 - 7000 + 1000 = -1000 (oversold!)
    // branchB_prod1 = 3000 - 250 = 2750
    expect(beforeReplay[buildStockLevelId(branchA, prod1)]?.quantityMilli).toBe(5500);
    expect(beforeReplay[buildStockLevelId(branchA, prod2)]?.quantityMilli).toBe(-1000);
    expect(beforeReplay[buildStockLevelId(branchA, prod2)]?.oversold).toBe(true);
    expect(beforeReplay[buildStockLevelId(branchB, prod1)]?.quantityMilli).toBe(2750);

    // Replay from scratch and verify bit-for-bit identical stockLevels + movements!
    const rebuildSummary = await rebuildCompanyStockLevels(db, companyId, {
      nowMs: t0 + 10000,
    });
    expect(rebuildSummary.replayedDocs).toBe(docs.length);
    expect(rebuildSummary.appliedDocs).toBe(docs.length);
    expect(rebuildSummary.stockLevelCount).toBe(3);

    const afterReplay = await snapshotStockLevels();
    const movementsAfter = (
      await db.collection(`companies/${companyId}/stockMovements`).get()
    ).docs
      .map((d) => d.id)
      .sort();

    expect(afterReplay).toEqual(beforeReplay);
    expect(movementsAfter).toEqual(movementsBefore);
  });
});
