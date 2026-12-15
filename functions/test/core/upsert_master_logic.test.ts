import { describe, expect, it } from "vitest";
import { PERMISSIONS } from "../../src/core/permissions";
import {
  enforceCatalogIntegrityGuards,
  enforceSecondaryMasterGuards,
  parseUpsertMasterRequest,
  resolveNextRevision,
} from "../../src/core/upsertMasterLogic";

const COMPANY_ID = "01J0000000C0MPANYA00000001";
const BRANCH_A = "01J0000000BRANCH0000000001";
const BRANCH_B = "01J0000000BRANCH0000000002";
const PROD_ID = "01J0000000PR0DVCT000000001";
const UNIT_ID = "01J0000000VN1T000000000001";
const PACK_UNIT_ID = "01J0000000PACKVN1T00000001";
const CAT_ID = "01J0000000CATEG0RY00000001";

describe("upsertMasterLogic pure unit tests (TAS2-78)", () => {
  describe("parseUpsertMasterRequest", () => {
    it("accepts valid payloads for company, products, barcodes, branch prices, customers, and tombstones", () => {
      const company = parseUpsertMasterRequest(
        {
          collection: "company",
          id: COMPANY_ID,
          data: { defaultVatRateBp: 1400, pricesIncludeVat: true },
          expectedRevision: 1,
        },
        COMPANY_ID
      );
      expect(company.collection).toBe("company");
      expect(company.data?.defaultVatRateBp).toBe(1400);

      const product = parseUpsertMasterRequest(
        {
          collection: "products",
          id: PROD_ID,
          data: {
            name: "لبن كامل الدسم",
            baseUnitId: UNIT_ID,
            categoryId: CAT_ID,
            sellingPrice: 3500,
            minStockMilli: 5000,
            units: [
              {
                id: PACK_UNIT_ID,
                name: "كرتونة 12",
                factorMilli: 12000,
                sellingPrice: 40000,
              },
            ],
          },
        },
        COMPANY_ID
      );
      expect(product.data?.sellingPrice).toBe(3500);

      const barcode = parseUpsertMasterRequest(
        {
          collection: "productBarcodes",
          id: "6221234567890",
          data: { productId: PROD_ID },
        },
        COMPANY_ID
      );
      expect(barcode.data?.barcode).toBe("6221234567890");

      const branchPrice = parseUpsertMasterRequest(
        {
          collection: "productBranchPrices",
          id: `${BRANCH_A}_${PROD_ID}_base`,
          data: { branchId: BRANCH_A, productId: PROD_ID, sellingPrice: 3700 },
        },
        COMPANY_ID
      );
      expect(branchPrice.data?.sellingPrice).toBe(3700);

      const tombstone = parseUpsertMasterRequest(
        {
          collection: "categories",
          id: CAT_ID,
          delete: true,
          expectedRevision: 2,
        },
        COMPANY_ID
      );
      expect(tombstone.delete).toBe(true);
      expect(tombstone.data).toBeUndefined();
    });

    it("rejects floats, bad IDs, forbidden company tombstone, unknown collections, and mismatched branch price keys", () => {
      expect(() =>
        parseUpsertMasterRequest({ collection: "sales", id: PROD_ID }, COMPANY_ID)
      ).toThrow(/Invalid upsertMaster/);

      expect(() =>
        parseUpsertMasterRequest(
          { collection: "company", id: COMPANY_ID, delete: true },
          COMPANY_ID
        )
      ).toThrow(/does not support tombstones/);

      expect(() =>
        parseUpsertMasterRequest(
          {
            collection: "company",
            id: "01J0000000C0MPANYB00000002",
            data: { tradeName: "Other" },
          },
          COMPANY_ID
        )
      ).toThrow(/must match/);

      expect(() =>
        parseUpsertMasterRequest(
          { collection: "company", id: COMPANY_ID, data: {} },
          COMPANY_ID
        )
      ).toThrow(/at least one field/);

      expect(() =>
        parseUpsertMasterRequest(
          { collection: "categories", id: "not-a-ulid", data: { name: "x" } },
          COMPANY_ID
        )
      ).toThrow(/valid ULID/);

      expect(() =>
        parseUpsertMasterRequest(
          {
            collection: "productBarcodes",
            id: "bad/barcode",
            data: { productId: PROD_ID },
          },
          COMPANY_ID
        )
      ).toThrow(/forbidden/);

      expect(() =>
        parseUpsertMasterRequest(
          {
            collection: "productBranchPrices",
            id: "__bad__",
            data: { branchId: BRANCH_A, productId: PROD_ID, sellingPrice: 100 },
          },
          COMPANY_ID
        )
      ).toThrow(/forbidden/);

      expect(() =>
        parseUpsertMasterRequest(
          {
            collection: "productBranchPrices",
            id: `${BRANCH_B}_${PROD_ID}_base`,
            data: { branchId: BRANCH_A, productId: PROD_ID, sellingPrice: 100 },
          },
          COMPANY_ID
        )
      ).toThrow(/must match/);

      expect(() =>
        parseUpsertMasterRequest(
          { collection: "categories", id: CAT_ID },
          COMPANY_ID
        )
      ).toThrow(/requires 'data'/);

      // Float sellingPrice rejected!
      expect(() =>
        parseUpsertMasterRequest(
          {
            collection: "products",
            id: PROD_ID,
            data: {
              name: "صنف",
              baseUnitId: UNIT_ID,
              sellingPrice: 12.5,
            },
          },
          COMPANY_ID
        )
      ).toThrow(/Invalid 'products'/);

      // Client trying to forge server-computed costPrice rejected by .strict()!
      expect(() =>
        parseUpsertMasterRequest(
          {
            collection: "products",
            id: PROD_ID,
            data: {
              name: "صنف",
              baseUnitId: UNIT_ID,
              sellingPrice: 1200,
              costPrice: 500,
            },
          },
          COMPANY_ID
        )
      ).toThrow(/Invalid 'products'/);
    });
  });

  describe("resolveNextRevision", () => {
    it("increments revision monotonically and enforces expectedRevision & tombstone existence", () => {
      expect(
        resolveNextRevision({ exists: false, existingRevision: 0, isDelete: false })
      ).toBe(1);
      expect(
        resolveNextRevision({
          exists: false,
          existingRevision: 0,
          expectedRevision: 0,
          isDelete: false,
        })
      ).toBe(1);
      expect(
        resolveNextRevision({
          exists: true,
          existingRevision: 3,
          expectedRevision: 3,
          isDelete: false,
        })
      ).toBe(4);

      expect(() =>
        resolveNextRevision({ exists: false, existingRevision: 0, isDelete: true })
      ).toThrow(/non-existent/);
      expect(() =>
        resolveNextRevision({
          exists: false,
          existingRevision: 0,
          expectedRevision: 2,
          isDelete: false,
        })
      ).toThrow(/Revision conflict/);
      expect(() =>
        resolveNextRevision({
          exists: true,
          existingRevision: 4,
          expectedRevision: 3,
          isDelete: false,
        })
      ).toThrow(/Revision conflict/);
    });
  });

  describe("enforceSecondaryMasterGuards", () => {
    it("enforces products.price_change on sellingPrice edits and branch scope on branch-owned docs", () => {
      // Storekeeper with products.edit (no products.price_change) CAN edit name without changing price
      expect(() =>
        enforceSecondaryMasterGuards({
          collection: "products",
          docId: PROD_ID,
          incomingData: { sellingPrice: 1000, name: "جديد" },
          existingData: { sellingPrice: 1000, name: "قديم" },
          isDelete: false,
          caller: {
            roleId: "storekeeper",
            rolePermissions: [PERMISSIONS.productsEdit],
            enabledModules: ["core", "products"],
            branchIds: [BRANCH_A],
          },
        })
      ).not.toThrow();

      // Same storekeeper CANNOT change sellingPrice
      expect(() =>
        enforceSecondaryMasterGuards({
          collection: "products",
          docId: PROD_ID,
          incomingData: { sellingPrice: 1200 },
          existingData: { sellingPrice: 1000 },
          isDelete: false,
          caller: {
            roleId: "storekeeper",
            rolePermissions: [PERMISSIONS.productsEdit],
            enabledModules: ["core", "products"],
            branchIds: [BRANCH_A],
          },
        })
      ).toThrow(/products\.price_change/);

      // Branch-scoped manager cannot modify another branch or its branch prices
      expect(() =>
        enforceSecondaryMasterGuards({
          collection: "branches",
          docId: BRANCH_B,
          incomingData: { name: "فرع تاني" },
          isDelete: false,
          caller: {
            roleId: "manager",
            rolePermissions: [PERMISSIONS.adminBranches],
            enabledModules: ["core"],
            branchIds: [BRANCH_A],
          },
        })
      ).toThrow(/assigned branch scope/);

      expect(() =>
        enforceSecondaryMasterGuards({
          collection: "productBranchPrices",
          docId: `${BRANCH_B}_${PROD_ID}_base`,
          incomingData: { branchId: BRANCH_B, productId: PROD_ID, sellingPrice: 500 },
          isDelete: false,
          caller: {
            roleId: "manager",
            rolePermissions: [PERMISSIONS.productsPriceChange],
            enabledModules: ["core", "products"],
            branchIds: [BRANCH_A],
          },
        })
      ).toThrow(/assigned branch scope/);
    });
  });

  describe("enforceCatalogIntegrityGuards (TAS2-9)", () => {
    it("blocks deleting in-use units/categories and lowering decimals on in-use units", () => {
      // Deleting a unit still referenced by products -> blocked
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "units",
          isDelete: true,
          dependants: { referencedProductCount: 2, childCategoryCount: 0 },
        })
      ).toThrow(/Cannot delete unit/);

      // Deleting an unused unit -> allowed
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "units",
          isDelete: true,
          dependants: { referencedProductCount: 0, childCategoryCount: 0 },
        })
      ).not.toThrow();

      // Deleting a category with products OR child categories -> blocked
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "categories",
          isDelete: true,
          dependants: { referencedProductCount: 1, childCategoryCount: 0 },
        })
      ).toThrow(/Cannot delete category/);
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "categories",
          isDelete: true,
          dependants: { referencedProductCount: 0, childCategoryCount: 1 },
        })
      ).toThrow(/Cannot delete category/);

      // Deleting an unused category -> allowed
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "categories",
          isDelete: true,
          dependants: { referencedProductCount: 0, childCategoryCount: 0 },
        })
      ).not.toThrow();

      // Lowering decimals on an in-use unit (3 -> 0) -> blocked
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "units",
          isDelete: false,
          existingData: { name: "كيلو", decimals: 3 },
          incomingData: { name: "كيلو", decimals: 0 },
          dependants: { referencedProductCount: 1, childCategoryCount: 0 },
        })
      ).toThrow(/Cannot lower unit decimals/);

      // Raising decimals on an in-use unit (0 -> 3) -> allowed
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "units",
          isDelete: false,
          existingData: { name: "قطعة", decimals: 0 },
          incomingData: { name: "قطعة", decimals: 3 },
          dependants: { referencedProductCount: 1, childCategoryCount: 0 },
        })
      ).not.toThrow();

      // Lowering decimals on an unused unit (3 -> 0) -> allowed
      expect(() =>
        enforceCatalogIntegrityGuards({
          collection: "units",
          isDelete: false,
          existingData: { name: "كيلو", decimals: 3 },
          incomingData: { name: "كيلو", decimals: 0 },
          dependants: { referencedProductCount: 0, childCategoryCount: 0 },
        })
      ).not.toThrow();
    });
  });
});
