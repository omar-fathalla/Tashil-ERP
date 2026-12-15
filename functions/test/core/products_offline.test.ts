import { describe, expect, it } from "vitest";
import { PERMISSIONS } from "../../src/core/permissions";
import {
  authorizeOfflineProductActor,
  buildBarcodeConflictDetails,
  isSafeBarcodeDocId,
  normalizeBarcodeDigits,
  validateOfflineProductCreate,
} from "../../src/core/productsOffline";
import {
  enforceBarcodeUniquenessGuard,
  parseUpsertMasterRequest,
} from "../../src/core/upsertMasterLogic";
import { nextUlid } from "../../src/core/ulid";

const COMPANY_ID = "01JABCDEF00000000000000001";
const UNIT_ID = "01JABCDEF00000000000000002";
const PROD_ID = "01JABCDEF00000000000000003";
const PACK_UNIT_ID = "01JABCDEF00000000000000004";
const MEMBER_ID = "01JABCDEF00000000000000005";

describe("productsOffline unit tests (TAS2-116)", () => {
  it("normalizes Arabic-Indic and Extended Arabic-Indic barcode digits", () => {
    expect(normalizeBarcodeDigits("  ٦٢٢١١١٢٢٢٣٣٣٤  ")).toBe("6221112223334");
    expect(normalizeBarcodeDigits("۰۱۲۳۴۵۶۷۸۹")).toBe("0123456789");
    expect(isSafeBarcodeDocId("6221112223334")).toBe(true);
    expect(isSafeBarcodeDocId("bad/barcode")).toBe(false);
    expect(isSafeBarcodeDocId("__reserved")).toBe(false);
    expect(isSafeBarcodeDocId("")).toBe(false);
  });

  it("validates offline product_create payloads with units and normalized barcodes", () => {
    const res = validateOfflineProductCreate(
      {
        id: PROD_ID,
        name: "لبن كامل الدسم",
        baseUnitId: UNIT_ID,
        sellingPrice: 4500,
        units: [
          {
            id: PACK_UNIT_ID,
            name: "كرتونة 12",
            factorMilli: 12000,
            sellingPrice: 52000,
            isDefaultSale: false,
            isDefaultPurchase: true,
          },
        ],
        barcodes: [
          { barcode: "٦٢٢١١١٢٢٢٣٣٣٤", productUnitId: null },
          { barcode: "6221112223399", productUnitId: PACK_UNIT_ID },
        ],
        createdBy: MEMBER_ID,
      },
      PROD_ID
    );

    expect(res.ok).toBe(true);
    if (!res.ok) return;
    expect(res.referenceFields.name).toBe("لبن كامل الدسم");
    expect(res.referenceFields.sellingPrice).toBe(4500);
    expect(res.referenceFields.costPrice).toBe(0);
    expect(res.referenceFields.createdBy).toBe(MEMBER_ID);
    expect(res.barcodes).toEqual([
      { barcode: "6221112223334", productUnitId: null },
      { barcode: "6221112223399", productUnitId: PACK_UNIT_ID },
    ]);
  });

  it("rejects missing/invalid createdBy, mismatched id, duplicate barcodes, and dangling unit refs", () => {
    const missingActor = validateOfflineProductCreate(
      { name: "صنف", baseUnitId: UNIT_ID, sellingPrice: 100 },
      PROD_ID
    );
    expect(missingActor).toEqual({
      ok: false,
      reason: "offline_product_create_forbidden",
    });

    const idMismatch = validateOfflineProductCreate(
      {
        id: nextUlid(),
        name: "صنف",
        baseUnitId: UNIT_ID,
        sellingPrice: 100,
        createdBy: MEMBER_ID,
      },
      PROD_ID
    );
    expect(idMismatch).toEqual({ ok: false, reason: "product_id_mismatch" });

    const dupBarcode = validateOfflineProductCreate(
      {
        name: "صنف",
        baseUnitId: UNIT_ID,
        sellingPrice: 100,
        barcodes: [
          { barcode: "622000111", productUnitId: null },
          { barcode: "٦٢٢٠٠٠١١١", productUnitId: null },
        ],
        createdBy: MEMBER_ID,
      },
      PROD_ID
    );
    expect(dupBarcode).toEqual({
      ok: false,
      reason: "duplicate_payload_barcode",
    });

    const badUnitRef = validateOfflineProductCreate(
      {
        name: "صنف",
        baseUnitId: UNIT_ID,
        sellingPrice: 100,
        barcodes: [{ barcode: "622000111", productUnitId: nextUlid() }],
        createdBy: MEMBER_ID,
      },
      PROD_ID
    );
    expect(badUnitRef).toEqual({
      ok: false,
      reason: "invalid_barcode_unit_reference",
    });
  });

  it("authorizes owner/manager/storekeeper with products.edit and rejects cashier/inactive/missing", () => {
    expect(
      authorizeOfflineProductActor({
        memberExists: true,
        memberData: { roleId: "owner", status: "active", deletedAt: null },
        roleExists: false,
        enabledModules: ["core", "products"],
      })
    ).toEqual({ ok: true });

    expect(
      authorizeOfflineProductActor({
        memberExists: true,
        memberData: {
          roleId: "storekeeper",
          status: "active",
          deletedAt: null,
        },
        roleExists: true,
        roleData: { permissions: [PERMISSIONS.productsEdit], deletedAt: null },
        enabledModules: ["core", "products"],
      })
    ).toEqual({ ok: true });

    // Cashier lacks products.edit -> MUST be rejected.
    expect(
      authorizeOfflineProductActor({
        memberExists: true,
        memberData: { roleId: "cashier", status: "active", deletedAt: null },
        roleExists: true,
        roleData: { permissions: [PERMISSIONS.posSell], deletedAt: null },
        enabledModules: ["core", "products", "pos"],
      })
    ).toEqual({ ok: false, reason: "offline_product_create_forbidden" });

    // Disabled products module -> rejected.
    expect(
      authorizeOfflineProductActor({
        memberExists: true,
        memberData: { roleId: "owner", status: "active", deletedAt: null },
        roleExists: false,
        enabledModules: ["core"],
      })
    ).toEqual({ ok: false, reason: "offline_product_create_forbidden" });

    // Suspended member -> rejected.
    expect(
      authorizeOfflineProductActor({
        memberExists: true,
        memberData: { roleId: "owner", status: "suspended", deletedAt: null },
        roleExists: false,
        enabledModules: ["core", "products"],
      })
    ).toEqual({ ok: false, reason: "offline_product_create_forbidden" });
  });

  it("builds typed barcode conflict details and propagates them through enforceBarcodeUniquenessGuard", () => {
    const info = buildBarcodeConflictDetails({
      barcode: "6221112223334",
      existingProductId: PROD_ID,
      existingProductData: { name: "جهينة لبن", sellingPrice: 4500 },
    });
    expect(info).toEqual({
      barcode: "6221112223334",
      existingProductId: PROD_ID,
      existingProductName: "جهينة لبن",
      existingSellingPrice: 4500,
    });

    try {
      enforceBarcodeUniquenessGuard({
        barcode: "6221112223334",
        exists: true,
        existingData: { productId: PROD_ID, deletedAt: null },
        incomingProductId: nextUlid(),
        existingProductName: "جهينة لبن",
        existingSellingPrice: 4500,
      });
      expect.fail("Expected HttpsError");
    } catch (err: unknown) {
      const e = err as { code?: string; details?: Record<string, unknown> };
      expect(e.code).toBe("already-exists");
      expect(e.details).toEqual({
        reason: "barcode_already_exists",
        barcode: "6221112223334",
        existingProductId: PROD_ID,
        existingProductName: "جهينة لبن",
        existingSellingPrice: 4500,
      });
    }
  });

  it("parses optional inline barcodes on upsertMaster products and normalizes digits", () => {
    const parsed = parseUpsertMasterRequest(
      {
        collection: "products",
        id: PROD_ID,
        data: {
          name: "شاي العروسة",
          baseUnitId: UNIT_ID,
          sellingPrice: 1850,
          barcodes: [{ barcode: "٦٢٢٤٠٠١١٢٢٣٣٤", productUnitId: null }],
        },
      },
      COMPANY_ID
    );
    expect(parsed.data?.barcodes).toEqual([
      { barcode: "6224001122334", productUnitId: null },
    ]);
  });
});
