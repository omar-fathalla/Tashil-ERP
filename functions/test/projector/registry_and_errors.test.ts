import { afterEach, describe, expect, it } from "vitest";
import {
  formatProjectionError,
  isPermanentProjectionError,
  PermanentProjectionError,
} from "../../src/projector/errorClassification";
import {
  buildNegativeStockAlertId,
  buildStockLevelId,
  buildStockMovementId,
  computeWeightedAverageCost,
  deriveMovementsForDocument,
  isProjectedCollection,
  listProjectedCollections,
  registerCollectionProjector,
  resetProjectorRegistry,
  type DocumentProjectionContext,
} from "../../src/projector/registry";

const COMPANY_ID = "01J0000000C0MPANYA00000001";
const BRANCH_A = "01J0000000BRANCH0A00000001";
const BRANCH_B = "01J0000000BRANCH0B00000002";
const DEVICE_ID = "01J0000000DEV1CE0A00000001";
const PROD_A = "01J0000000PR0DVCTA00000001";
const PROD_B = "01J0000000PR0DVCTB00000002";
const DOC_ID = "01J0000000D0C0000100000001";

function makeCtx(
  collection: string,
  data: Record<string, unknown>,
  overrides?: Partial<DocumentProjectionContext>
): DocumentProjectionContext {
  return {
    companyId: COMPANY_ID,
    collection,
    docId: DOC_ID,
    deviceId: DEVICE_ID,
    deviceSeq: 1,
    occurredAtMs: 1765792800000,
    businessDay: "20261215",
    data,
    ...overrides,
  };
}

describe("Projector registry & stock movement derivation (TAS2-109)", () => {
  afterEach(() => {
    resetProjectorRegistry();
  });

  it("registers all syncPush collections and ignores reference/projection collections", () => {
    expect(isProjectedCollection("sales")).toBe(true);
    expect(isProjectedCollection("saleReturns")).toBe(true);
    expect(isProjectedCollection("purchases")).toBe(true);
    expect(isProjectedCollection("purchaseVoids")).toBe(true);
    expect(isProjectedCollection("purchaseReturns")).toBe(true);
    expect(isProjectedCollection("openingBalances")).toBe(true);
    expect(isProjectedCollection("stockTransfers")).toBe(true);
    expect(isProjectedCollection("transferReceipts")).toBe(true);
    expect(isProjectedCollection("stockCounts")).toBe(true);
    expect(isProjectedCollection("stockWaste")).toBe(true);
    expect(isProjectedCollection("shifts")).toBe(true);
    expect(isProjectedCollection("auditLogs")).toBe(true);
    // Offline-creatable hybrid reference collections (`customers`, `products`
    // via syncPush) register no-op mappers so device `appliedSeq` never stalls.
    expect(isProjectedCollection("customers")).toBe(true);
    expect(isProjectedCollection("products")).toBe(true);

    // Online-only reference & projection collections must NEVER trigger the projector.
    expect(isProjectedCollection("categories")).toBe(false);
    expect(isProjectedCollection("units")).toBe(false);
    expect(isProjectedCollection("productBarcodes")).toBe(false);
    expect(isProjectedCollection("stockLevels")).toBe(false);
    expect(isProjectedCollection("stockMovements")).toBe(false);
    expect(isProjectedCollection("projectionFailures")).toBe(false);
    expect(listProjectedCollections().length).toBeGreaterThanOrEqual(18);
  });

  it("builds deterministic IDs for stockMovements, stockLevels, and stockAlerts", () => {
    expect(buildStockMovementId("SALE", DOC_ID, 2)).toBe(`SALE_${DOC_ID}_2`);
    expect(buildStockLevelId(BRANCH_A, PROD_A)).toBe(`${BRANCH_A}_${PROD_A}`);
    expect(buildNegativeStockAlertId(BRANCH_A, PROD_A)).toBe(
      `${BRANCH_A}_${PROD_A}_negative`
    );
  });

  it("derives SALE movements with negative quantityMilli, createdBy, and deterministic IDs", () => {
    const memberId = "01J000000000000000000000M1";
    const moves = deriveMovementsForDocument(
      makeCtx("sales", {
        branchId: BRANCH_A,
        createdBy: memberId,
        lines: [
          { lineNo: 1, productId: PROD_A, quantityMilli: 2500, unitCost: 1200 },
          {
            lineNo: 2,
            productId: PROD_B,
            quantityMilli: 1000,
            baseQuantityMilli: 12000,
            costPrice: 800,
          },
          { lineNo: 3, productId: PROD_A, quantityMilli: 1000, trackStock: false },
        ],
      })
    );

    expect(moves).toHaveLength(2);
    expect(moves[0]).toMatchObject({
      movementId: `SALE_${DOC_ID}_1`,
      branchId: BRANCH_A,
      productId: PROD_A,
      quantityMilli: -2500,
      unitCost: 1200,
      sourceType: "SALE",
      createdBy: memberId,
      updatesWeightedCost: false,
    });
    expect(moves[1]).toMatchObject({
      movementId: `SALE_${DOC_ID}_2`,
      productId: PROD_B,
      quantityMilli: -12000,
      unitCost: 800,
      createdBy: memberId,
    });

    // Legacy documents without `createdBy` produce `createdBy: null` (no backfill).
    const legacyMoves = deriveMovementsForDocument(
      makeCtx("sales", {
        branchId: BRANCH_A,
        lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 1000, unitCost: 500 }],
      })
    );
    expect(legacyMoves).toHaveLength(1);
    expect(legacyMoves[0]?.createdBy).toBeNull();
  });

  it("derives SALE_RETURN only when restock is not false (doc and line level)", () => {
    const restocked = deriveMovementsForDocument(
      makeCtx("saleReturns", {
        branchId: BRANCH_A,
        restock: true,
        lines: [
          { lineNo: 1, productId: PROD_A, quantityMilli: 1000, restock: true },
          { lineNo: 2, productId: PROD_B, quantityMilli: 1000, restock: false },
        ],
      })
    );
    expect(restocked).toHaveLength(1);
    expect(restocked[0]).toMatchObject({
      movementId: `SALE_RETURN_${DOC_ID}_1`,
      quantityMilli: 1000,
      sourceType: "SALE_RETURN",
    });

    const notRestocked = deriveMovementsForDocument(
      makeCtx("saleReturns", {
        branchId: BRANCH_A,
        restock: false,
        lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 1000 }],
      })
    );
    expect(notRestocked).toEqual([]);
  });

  it("derives PURCHASE, PURCHASE_RETURN (void & return), OPENING, TRANSFER_OUT/IN, COUNT, and WASTE", () => {
    const purchase = deriveMovementsForDocument(
      makeCtx("purchases", {
        branchId: BRANCH_A,
        items: [{ lineNo: 1, productId: PROD_A, quantityMilli: 10000, unitCost: 2200 }],
      })
    );
    expect(purchase[0]).toMatchObject({
      movementId: `PURCHASE_${DOC_ID}_1`,
      quantityMilli: 10000,
      unitCost: 2200,
      updatesWeightedCost: true,
    });

    const voided = deriveMovementsForDocument(
      makeCtx("purchaseVoids", {
        branchId: BRANCH_A,
        lines: [{ productId: PROD_A, quantityMilli: 5000 }],
      })
    );
    expect(voided[0]).toMatchObject({
      movementId: `PURCHASE_RETURN_${DOC_ID}_1`,
      quantityMilli: -5000,
      sourceType: "PURCHASE_RETURN",
    });

    const purchaseRet = deriveMovementsForDocument(
      makeCtx("purchaseReturns", {
        branchId: BRANCH_A,
        lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 3000 }],
      })
    );
    expect(purchaseRet[0]!.quantityMilli).toBe(-3000);

    const opening = deriveMovementsForDocument(
      makeCtx("openingBalances", {
        branchId: BRANCH_A,
        lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 20000, unitCost: 1000 }],
      })
    );
    expect(opening[0]).toMatchObject({
      movementId: `OPENING_${DOC_ID}_1`,
      quantityMilli: 20000,
      sourceType: "OPENING",
    });

    const transferOut = deriveMovementsForDocument(
      makeCtx("stockTransfers", {
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 4000 }],
      })
    );
    expect(transferOut[0]).toMatchObject({
      movementId: `TRANSFER_OUT_${DOC_ID}_1`,
      branchId: BRANCH_A,
      quantityMilli: -4000,
    });

    const transferIn = deriveMovementsForDocument(
      makeCtx("transferReceipts", {
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 4000 }],
      })
    );
    expect(transferIn[0]).toMatchObject({
      movementId: `TRANSFER_IN_${DOC_ID}_1`,
      branchId: BRANCH_B,
      quantityMilli: 4000,
    });

    const count = deriveMovementsForDocument(
      makeCtx("stockCounts", {
        branchId: BRANCH_A,
        items: [
          { lineNo: 1, productId: PROD_A, diffMilli: -1500 },
          { lineNo: 2, productId: PROD_B, diffMilli: 0 },
          { lineNo: 3, productId: PROD_B, quantityMilli: 2500 },
        ],
      })
    );
    expect(count).toHaveLength(2);
    expect(count[0]!.quantityMilli).toBe(-1500);
    expect(count[1]!.quantityMilli).toBe(2500);

    const waste = deriveMovementsForDocument(
      makeCtx("stockWaste", {
        branchId: BRANCH_A,
        lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 500 }],
      })
    );
    expect(waste[0]).toMatchObject({
      movementId: `WASTE_${DOC_ID}_1`,
      quantityMilli: -500,
    });

    // Non-stock collections return empty list cleanly.
    expect(deriveMovementsForDocument(makeCtx("shifts", { branchId: BRANCH_A }))).toEqual([]);
    expect(deriveMovementsForDocument(makeCtx("auditLogs", { branchId: BRANCH_A }))).toEqual([]);
    expect(deriveMovementsForDocument(makeCtx("unknownCollection", {}))).toEqual([]);
    // Document with omitted lines returns empty list cleanly.
    expect(deriveMovementsForDocument(makeCtx("sales", { branchId: BRANCH_A }))).toEqual([]);
  });

  it("supports registering custom collection projectors cleanly", () => {
    registerCollectionProjector("customBundle", (ctx) => [
      {
        movementId: `OPENING_${ctx.docId}_1`,
        branchId: BRANCH_A,
        productId: PROD_A,
        quantityMilli: 1000,
        unitCost: 500,
        sourceType: "OPENING",
        sourceId: ctx.docId,
        lineNo: 1,
        deviceId: ctx.deviceId,
        deviceSeq: ctx.deviceSeq,
        createdBy: null,
        occurredAtMs: ctx.occurredAtMs,
        businessDay: ctx.businessDay,
        updatesWeightedCost: false,
      },
    ]);

    expect(isProjectedCollection("customBundle")).toBe(true);
    expect(deriveMovementsForDocument(makeCtx("customBundle", {}))).toHaveLength(1);
    expect(() => registerCollectionProjector("   ", () => [])).toThrow();
  });

  it("rejects malformed lines, non-integers, duplicate lineNos, and invalid ULIDs as PermanentProjectionError", () => {
    expect(() =>
      deriveMovementsForDocument(makeCtx("sales", { branchId: BRANCH_A, lines: "bad" }))
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(makeCtx("sales", { branchId: BRANCH_A, lines: [42] }))
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(
        makeCtx("sales", {
          branchId: "not-a-ulid",
          lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 1000 }],
        })
      )
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(
        makeCtx("sales", {
          branchId: BRANCH_A,
          lines: [{ lineNo: 1, productId: "bad-prod", quantityMilli: 1000 }],
        })
      )
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(
        makeCtx("sales", {
          branchId: BRANCH_A,
          lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 2.5 }],
        })
      )
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(
        makeCtx("sales", {
          branchId: BRANCH_A,
          lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 0 }],
        })
      )
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(
        makeCtx("sales", {
          branchId: BRANCH_A,
          lines: [{ lineNo: 1, productId: PROD_A, quantityMilli: 1000, unitCost: -1 }],
        })
      )
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(
        makeCtx("sales", {
          branchId: BRANCH_A,
          lines: [
            { lineNo: 1, productId: PROD_A, quantityMilli: 1000 },
            { lineNo: 1, productId: PROD_B, quantityMilli: 1000 },
          ],
        })
      )
    ).toThrow(PermanentProjectionError);

    expect(() =>
      deriveMovementsForDocument(
        makeCtx("sales", {
          branchId: BRANCH_A,
          lines: [{ lineNo: 0, productId: PROD_A, quantityMilli: 1000 }],
        })
      )
    ).toThrow(PermanentProjectionError);
  });

  it("computes integer weighted average cost (half away from zero) per core-schema §5.3", () => {
    expect(computeWeightedAverageCost(0, 1000, 5000, 1400)).toBe(1400);
    expect(computeWeightedAverageCost(-2000, 1000, 5000, 1400)).toBe(1400);
    expect(computeWeightedAverageCost(10000, 1000, 10000, 2000)).toBe(1500);
    // Halfway case: (1000*1 + 1000*2) / 2000 = 1.5 -> rounds half away from zero -> 2
    expect(computeWeightedAverageCost(1000, 1, 1000, 2)).toBe(2);
    expect(computeWeightedAverageCost(10000, 1000, 0, 2000)).toBe(1000);
    expect(() => computeWeightedAverageCost(10.5, 1000, 1000, 1000)).toThrow(
      PermanentProjectionError
    );
  });

  it("classifies permanent vs transient errors accurately", () => {
    expect(isPermanentProjectionError(new PermanentProjectionError("bad"))).toBe(true);
    expect(isPermanentProjectionError(new TypeError("type"))).toBe(true);
    expect(isPermanentProjectionError(new RangeError("range"))).toBe(true);
    expect(isPermanentProjectionError(new SyntaxError("syntax"))).toBe(true);
    expect(isPermanentProjectionError({ code: 3 })).toBe(true);
    expect(isPermanentProjectionError({ code: 7 })).toBe(true);
    expect(isPermanentProjectionError({ code: "functions/invalid-argument" })).toBe(true);

    // Transient Firestore codes must return false so platform retries.
    expect(isPermanentProjectionError({ code: 10 })).toBe(false); // ABORTED
    expect(isPermanentProjectionError({ code: 14 })).toBe(false); // UNAVAILABLE
    expect(isPermanentProjectionError({ code: 4 })).toBe(false); // DEADLINE_EXCEEDED
    expect(isPermanentProjectionError(new Error("socket hang up"))).toBe(false);

    expect(formatProjectionError(new Error("oops"))).toBe("oops");
    expect(formatProjectionError("plain error")).toBe("plain error");
  });
});
