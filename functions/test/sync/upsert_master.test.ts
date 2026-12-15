import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { nextUlid } from "../../src/core/ulid";
import {
  callFunction,
  freshIdTokenForUid,
  PROJECT_ID,
  signInWithCustomToken,
} from "../helpers/callable_client";

interface UpsertMasterResult {
  collection: string;
  id: string;
  revision: number;
  deleted: boolean;
}

describe("upsertMaster callable (Auth + Firestore + Functions Emulators, TAS2-78)", () => {
  const suffix = Date.now();
  const ownerUid = `master_owner_${suffix}`;
  const cashierUid = `master_cashier_${suffix}`;

  let companyId = "";
  let branchId = "";
  let ownerToken = "";
  let cashierToken = "";
  let deviceToken = "";

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    await auth.createUser({
      uid: ownerUid,
      email: `${ownerUid}@tashil.test`,
    });
    await auth.createUser({
      uid: cashierUid,
      email: `${cashierUid}@tashil.test`,
    });
    ownerToken = await freshIdTokenForUid(ownerUid);

    const created = await callFunction<{
      companyId: string;
      branchId: string;
    }>(
      "createCompany",
      {
        code: `UM${String(suffix).slice(-6)}`,
        legalName: "شركة تسهيل لاختبار البيانات المرجعية",
        tradeName: "تسهيل كتالوج",
        branchName: "الفرع الرئيسي",
        branchCode: "MAIN",
        ownerDisplayName: "مالك الكتالوج",
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    // Add a cashier (lacks products.edit)
    const memberRes = await callFunction(
      "upsertMember",
      {
        uid: cashierUid,
        displayName: "كاشير 1",
        roleId: "cashier",
        branchIds: [branchId],
      },
      ownerToken
    );
    expect(memberRes.status).toBe(200);
    cashierToken = await freshIdTokenForUid(cashierUid);

    // Activate a POS device (devices cannot call upsertMaster)
    const devRes = await callFunction<{ customToken: string }>(
      "activateDevice",
      {
        branchId,
        label: "كاشير 1",
      },
      ownerToken
    );
    expect(devRes.status).toBe(200);
    deviceToken = await signInWithCustomToken(devRes.result!.customToken);
  });

  it("creates, updates with optimistic concurrency (expectedRevision), preserves costPrice, and tombstones cleanly", async () => {
    const db = getFirestore();
    const catId = nextUlid();
    const unitId = nextUlid();
    const prodId = nextUlid();
    const packUnitId = nextUlid();

    // 1. Create category -> revision 1
    const catCreate = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "categories",
        id: catId,
        data: { name: "ألبان", sortOrder: 1, isActive: true },
        expectedRevision: 0,
      },
      ownerToken
    );
    expect(catCreate.status).toBe(200);
    expect(catCreate.result).toEqual({
      collection: "categories",
      id: catId,
      revision: 1,
      deleted: false,
    });

    // 2. Create unit & product with units[]
    const unitCreate = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "units",
        id: unitId,
        data: { name: "قطعة", etaUnitCode: "EA", decimals: 0 },
      },
      ownerToken
    );
    expect(unitCreate.status).toBe(200);

    const prodCreate = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "products",
        id: prodId,
        data: {
          name: "لبن 1 لتر",
          categoryId: catId,
          baseUnitId: unitId,
          sellingPrice: 3500,
          minStockMilli: 5000,
          units: [
            {
              id: packUnitId,
              name: "كرتونة 12",
              factorMilli: 12000,
              sellingPrice: 40000,
              isDefaultSale: false,
              isDefaultPurchase: true,
            },
          ],
        },
      },
      ownerToken
    );
    expect(prodCreate.status).toBe(200);
    expect(prodCreate.result?.revision).toBe(1);

    // Simulate projector setting server-computed weighted average costPrice = 2400
    await db
      .doc(`companies/${companyId}/products/${prodId}`)
      .update({ costPrice: 2400 });

    // 3. Stale expectedRevision -> FAILED_PRECONDITION
    const staleUpdate = await callFunction(
      "upsertMaster",
      {
        collection: "products",
        id: prodId,
        data: {
          name: "لبن 1 لتر محدث",
          baseUnitId: unitId,
          sellingPrice: 3600,
        },
        expectedRevision: 99,
      },
      ownerToken
    );
    expect(staleUpdate.error?.status).toBe("FAILED_PRECONDITION");

    // 4. Matching expectedRevision -> revision 2, preserves costPrice = 2400
    const prodUpdate = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "products",
        id: prodId,
        data: {
          name: "لبن 1 لتر محدث",
          categoryId: catId,
          baseUnitId: unitId,
          sellingPrice: 3800,
          minStockMilli: 6000,
          units: [],
        },
        expectedRevision: 1,
      },
      ownerToken
    );
    expect(prodUpdate.status).toBe(200);
    expect(prodUpdate.result?.revision).toBe(2);

    const prodSnap = await db
      .doc(`companies/${companyId}/products/${prodId}`)
      .get();
    expect(prodSnap.data()?.revision).toBe(2);
    expect(prodSnap.data()?.costPrice).toBe(2400);
    expect(prodSnap.data()?.sellingPrice).toBe(3800);
    expect(prodSnap.data()?.updatedAt).toBeDefined();

    // 5. Tombstoning an in-use category is blocked while a non-deleted product
    // references it (`TAS2-9`), then succeeds once the product is tombstoned.
    const blockedCatDelete = await callFunction(
      "upsertMaster",
      {
        collection: "categories",
        id: catId,
        delete: true,
        expectedRevision: 1,
      },
      ownerToken
    );
    expect(blockedCatDelete.error?.status).toBe("FAILED_PRECONDITION");
    expect((blockedCatDelete.error?.details as { reason?: string })?.reason).toBe(
      "category_in_use"
    );

    const prodDelete = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "products",
        id: prodId,
        delete: true,
        expectedRevision: 2,
      },
      ownerToken
    );
    expect(prodDelete.status).toBe(200);

    // Tombstone delete sets deletedAt & increments revision (never hard-deletes)
    const catDelete = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "categories",
        id: catId,
        delete: true,
        expectedRevision: 1,
      },
      ownerToken
    );
    expect(catDelete.status).toBe(200);
    expect(catDelete.result).toEqual({
      collection: "categories",
      id: catId,
      revision: 2,
      deleted: true,
    });

    const catSnap = await db
      .doc(`companies/${companyId}/categories/${catId}`)
      .get();
    expect(catSnap.exists).toBe(true);
    expect(catSnap.data()?.deletedAt).not.toBeNull();
    expect(catSnap.data()?.revision).toBe(2);
  });

  it("blocks deleting referenced units/parent categories and lowering in-use unit decimals (TAS2-9)", async () => {
    const parentCatId = nextUlid();
    const childCatId = nextUlid();
    const kiloUnitId = nextUlid();
    const prodId = nextUlid();

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "categories",
            id: parentCatId,
            data: { name: "مشروبات", sortOrder: 1, isActive: true },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "categories",
            id: childCatId,
            data: {
              name: "عصائر",
              parentId: parentCatId,
              sortOrder: 1,
              isActive: true,
            },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "units",
            id: kiloUnitId,
            data: { name: "كيلو", etaUnitCode: "KGM", decimals: 2 },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "products",
            id: prodId,
            data: {
              name: "جبنة رومي",
              categoryId: childCatId,
              baseUnitId: kiloUnitId,
              sellingPrice: 28000,
              isWeighed: true,
            },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    // 1. Cannot delete parent category while child category references it
    const parentDelBlocked = await callFunction(
      "upsertMaster",
      {
        collection: "categories",
        id: parentCatId,
        delete: true,
        expectedRevision: 1,
      },
      ownerToken
    );
    expect(parentDelBlocked.error?.status).toBe("FAILED_PRECONDITION");
    expect(
      (parentDelBlocked.error?.details as { reason?: string })?.reason
    ).toBe("category_in_use");

    // 2. Cannot delete unit while product references it as baseUnitId
    const unitDelBlocked = await callFunction(
      "upsertMaster",
      {
        collection: "units",
        id: kiloUnitId,
        delete: true,
        expectedRevision: 1,
      },
      ownerToken
    );
    expect(unitDelBlocked.error?.status).toBe("FAILED_PRECONDITION");
    expect(
      (unitDelBlocked.error?.details as { reason?: string })?.reason
    ).toBe("unit_in_use");

    // 3. Cannot lower decimals (2 -> 0) on an in-use unit
    const lowerDecimalsBlocked = await callFunction(
      "upsertMaster",
      {
        collection: "units",
        id: kiloUnitId,
        expectedRevision: 1,
        data: { name: "كيلو", etaUnitCode: "KGM", decimals: 0 },
      },
      ownerToken
    );
    expect(lowerDecimalsBlocked.error?.status).toBe("FAILED_PRECONDITION");
    expect(
      (lowerDecimalsBlocked.error?.details as { reason?: string })?.reason
    ).toBe("unit_decimals_lowered");

    // 4. Raising decimals (2 -> 3) on an in-use unit IS allowed
    const raiseDecimalsOk = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "units",
        id: kiloUnitId,
        expectedRevision: 1,
        data: { name: "كيلو", etaUnitCode: "KGM", decimals: 3 },
      },
      ownerToken
    );
    expect(raiseDecimalsOk.status).toBe(200);
    expect(raiseDecimalsOk.result?.revision).toBe(2);

    // 5. After tombstoning product & child category, deleting parent & unit succeeds
    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "products",
            id: prodId,
            delete: true,
            expectedRevision: 1,
          },
          ownerToken
        )
      ).status
    ).toBe(200);
    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "categories",
            id: childCatId,
            delete: true,
            expectedRevision: 1,
          },
          ownerToken
        )
      ).status
    ).toBe(200);
    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "categories",
            id: parentCatId,
            delete: true,
            expectedRevision: 1,
          },
          ownerToken
        )
      ).status
    ).toBe(200);
    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "units",
            id: kiloUnitId,
            delete: true,
            expectedRevision: 2,
          },
          ownerToken
        )
      ).status
    ).toBe(200);
  });

  it("enforces permissions, module enablement, and rejects device callers & disallowed collections", async () => {
    const catId = nextUlid();

    // Cashier lacks products.edit -> PERMISSION_DENIED
    const cashierAttempt = await callFunction(
      "upsertMaster",
      {
        collection: "categories",
        id: catId,
        data: { name: "غير مصرح" },
      },
      cashierToken
    );
    expect(cashierAttempt.error?.status).toBe("PERMISSION_DENIED");

    // Device cannot call upsertMaster -> PERMISSION_DENIED
    const deviceAttempt = await callFunction(
      "upsertMaster",
      {
        collection: "categories",
        id: catId,
        data: { name: "جهاز" },
      },
      deviceToken
    );
    expect(deviceAttempt.error?.status).toBe("PERMISSION_DENIED");

    // Disabled module (`parties` not enabled in starter modules) -> PERMISSION_DENIED
    const disabledMod = await callFunction(
      "upsertMaster",
      {
        collection: "customers",
        id: nextUlid(),
        data: { name: "عميل 1", phone: "01000000000" },
      },
      ownerToken
    );
    expect(disabledMod.error?.status).toBe("PERMISSION_DENIED");

    // Disallowed collection (`sales`) -> INVALID_ARGUMENT
    const disallowed = await callFunction(
      "upsertMaster",
      {
        collection: "sales",
        id: nextUlid(),
        data: { totalPiastres: 100 },
      },
      ownerToken
    );
    expect(disallowed.error?.status).toBe("INVALID_ARGUMENT");

    // Company settings update works for owner
    const companyUpdate = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "company",
        id: companyId,
        data: { defaultVatRateBp: 1500, receiptFooter: "شكراً لتسوقكم" },
      },
      ownerToken
    );
    expect(companyUpdate.status).toBe(200);
    expect(companyUpdate.result?.revision).toBeGreaterThanOrEqual(2);
  });

  it("enforces barcode uniqueness and writes priceChangeLogs audit docs on price edits (TAS2-8)", async () => {
    const db = getFirestore();
    const unitId = nextUlid();
    const prodA = nextUlid();
    const prodB = nextUlid();
    const packId = nextUlid();
    const barcode = "6221000888777";

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "units",
            id: unitId,
            data: { name: "زجاجة", decimals: 0 },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "products",
            id: prodA,
            data: {
              name: "زيت عباد شمس",
              baseUnitId: unitId,
              sellingPrice: 6000,
              units: [
                {
                  id: packId,
                  name: "كرتونة 12",
                  factorMilli: 12000,
                  sellingPrice: 70000,
                },
              ],
            },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "products",
            id: prodB,
            data: {
              name: "زيت ذرة",
              baseUnitId: unitId,
              sellingPrice: 7500,
            },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    // 1. Assign barcode to prodA -> succeeds (rev 1).
    const bcCreate = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "productBarcodes",
        id: barcode,
        data: { productId: prodA, productUnitId: null },
      },
      ownerToken
    );
    expect(bcCreate.status).toBe(200);
    expect(bcCreate.result?.revision).toBe(1);

    // 2. Assigning same active barcode to prodB -> ALREADY_EXISTS.
    const bcDup = await callFunction(
      "upsertMaster",
      {
        collection: "productBarcodes",
        id: barcode,
        data: { productId: prodB, productUnitId: null },
      },
      ownerToken
    );
    expect(bcDup.error?.status).toBe("ALREADY_EXISTS");

    // 3. Tombstone barcode on prodA (rev 2), then reclaim for prodB (rev 3).
    const bcDel = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "productBarcodes",
        id: barcode,
        expectedRevision: 1,
        delete: true,
      },
      ownerToken
    );
    expect(bcDel.status).toBe(200);
    expect(bcDel.result?.revision).toBe(2);

    const bcReclaim = await callFunction<UpsertMasterResult>(
      "upsertMaster",
      {
        collection: "productBarcodes",
        id: barcode,
        data: { productId: prodB, productUnitId: null },
      },
      ownerToken
    );
    expect(bcReclaim.status).toBe(200);
    expect(bcReclaim.result?.revision).toBe(3);

    // 4. Update prodA base price (6000 -> 6500) and unit price (70000 -> 75000)
    //    and set + tombstone a branch price -> verify priceChangeLogs written.
    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "products",
            id: prodA,
            expectedRevision: 1,
            data: {
              name: "زيت عباد شمس",
              baseUnitId: unitId,
              sellingPrice: 6500,
              units: [
                {
                  id: packId,
                  name: "كرتونة 12",
                  factorMilli: 12000,
                  sellingPrice: 75000,
                },
              ],
            },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    const bpId = `${branchId}_${prodA}_base`;
    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "productBranchPrices",
            id: bpId,
            data: {
              branchId,
              productId: prodA,
              productUnitId: null,
              sellingPrice: 6800,
            },
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    expect(
      (
        await callFunction(
          "upsertMaster",
          {
            collection: "productBranchPrices",
            id: bpId,
            expectedRevision: 1,
            delete: true,
          },
          ownerToken
        )
      ).status
    ).toBe(200);

    const logsSnap = await db
      .collection(`companies/${companyId}/priceChangeLogs`)
      .where("productId", "==", prodA)
      .get();

    const logs = logsSnap.docs.map((d) => d.data());
    expect(logs).toHaveLength(4);
    expect(logs).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          productId: prodA,
          branchId: null,
          productUnitId: null,
          scope: "company_base",
          oldPrice: 6000,
          newPrice: 6500,
          sourceCollection: "products",
          sourceRevision: 2,
        }),
        expect.objectContaining({
          productId: prodA,
          branchId: null,
          productUnitId: packId,
          scope: "product_unit",
          oldPrice: 70000,
          newPrice: 75000,
          sourceCollection: "products",
          sourceRevision: 2,
        }),
        expect.objectContaining({
          productId: prodA,
          branchId,
          productUnitId: null,
          scope: "branch_base",
          oldPrice: null,
          newPrice: 6800,
          sourceCollection: "productBranchPrices",
          sourceRevision: 1,
        }),
        expect.objectContaining({
          productId: prodA,
          branchId,
          productUnitId: null,
          scope: "branch_base",
          oldPrice: 6800,
          newPrice: null,
          sourceCollection: "productBranchPrices",
          sourceRevision: 2,
        }),
      ])
    );
  });
});
