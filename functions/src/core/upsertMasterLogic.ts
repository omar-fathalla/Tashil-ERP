import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import { hasPermission, PERMISSIONS, type Permission } from "./permissions";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().refine(isValidUlid, "Must be a valid ULID.");
const nonEmptyStr = (max = 200) => z.string().trim().min(1).max(max);
const optionalStr = (max = 200) =>
  z.string().trim().min(1).max(max).nullable().optional();

const addressSchema = z
  .object({
    governorate: z.string().trim().max(100).optional(),
    regionCity: z.string().trim().max(100).optional(),
    street: z.string().trim().max(200).optional(),
    buildingNumber: z.string().trim().max(50).optional(),
  })
  .strict()
  .nullable()
  .optional();

const productUnitSchema = z
  .object({
    id: ulidSchema,
    name: nonEmptyStr(80),
    factorMilli: z.number().int().positive().max(1_000_000_000),
    sellingPrice: z.number().int().min(0).nullable().optional(),
    isDefaultSale: z.boolean().default(false),
    isDefaultPurchase: z.boolean().default(false),
  })
  .strict();

export const MASTER_COLLECTIONS = [
  "company",
  "branches",
  "categories",
  "units",
  "products",
  "productBarcodes",
  "productBranchPrices",
  "customers",
  "suppliers",
  "expenseCategories",
] as const;

export type MasterCollection = (typeof MASTER_COLLECTIONS)[number];

export interface MasterCollectionSpec {
  readonly permission: Permission;
  readonly allowTombstone: boolean;
  readonly idKind: "company" | "ulid" | "barcode" | "branchPriceKey";
}

export const MASTER_COLLECTION_SPECS: Readonly<
  Record<MasterCollection, MasterCollectionSpec>
> = {
  company: {
    permission: PERMISSIONS.adminSettings,
    allowTombstone: false,
    idKind: "company",
  },
  branches: {
    permission: PERMISSIONS.adminBranches,
    allowTombstone: true,
    idKind: "ulid",
  },
  categories: {
    permission: PERMISSIONS.productsEdit,
    allowTombstone: true,
    idKind: "ulid",
  },
  units: {
    permission: PERMISSIONS.productsEdit,
    allowTombstone: true,
    idKind: "ulid",
  },
  products: {
    permission: PERMISSIONS.productsEdit,
    allowTombstone: true,
    idKind: "ulid",
  },
  productBarcodes: {
    permission: PERMISSIONS.productsEdit,
    allowTombstone: true,
    idKind: "barcode",
  },
  productBranchPrices: {
    permission: PERMISSIONS.productsPriceChange,
    allowTombstone: true,
    idKind: "branchPriceKey",
  },
  customers: {
    permission: PERMISSIONS.partiesEdit,
    allowTombstone: true,
    idKind: "ulid",
  },
  suppliers: {
    permission: PERMISSIONS.partiesEdit,
    allowTombstone: true,
    idKind: "ulid",
  },
  expenseCategories: {
    permission: PERMISSIONS.expensesCreate,
    allowTombstone: true,
    idKind: "ulid",
  },
};

const CompanyPatchSchema = z
  .object({
    legalName: nonEmptyStr(200).optional(),
    tradeName: nonEmptyStr(200).optional(),
    taxRegistrationNo: optionalStr(50),
    commercialRegisterNo: optionalStr(50),
    address: addressSchema,
    pricesIncludeVat: z.boolean().optional(),
    defaultVatRateBp: z.number().int().min(0).max(10000).optional(),
    maxOfflineHours: z.number().int().min(1).max(720).optional(),
    receiptHeader: optionalStr(500),
    receiptFooter: optionalStr(500),
  })
  .strict();

const BranchDataSchema = z
  .object({
    name: nonEmptyStr(120),
    code: nonEmptyStr(32),
    kind: z.enum(["store", "warehouse"]).default("store"),
    address: addressSchema,
    etaBranchId: optionalStr(64),
    phone: optionalStr(32),
    isActive: z.boolean().default(true),
  })
  .strict();

const CategoryDataSchema = z
  .object({
    name: nonEmptyStr(120),
    parentId: ulidSchema.nullable().optional(),
    sortOrder: z.number().int().min(0).max(1_000_000).default(0),
    isActive: z.boolean().default(true),
  })
  .strict();

const UnitDataSchema = z
  .object({
    name: nonEmptyStr(80),
    etaUnitCode: optionalStr(20),
    decimals: z.number().int().min(0).max(3).default(0),
  })
  .strict();

const ProductDataSchema = z
  .object({
    name: nonEmptyStr(200),
    nameEn: optionalStr(200),
    categoryId: ulidSchema.nullable().optional(),
    baseUnitId: ulidSchema,
    sku: optionalStr(64),
    sellingPrice: z.number().int().min(0),
    vatRateBp: z.number().int().min(0).max(10000).nullable().optional(),
    etaItemType: optionalStr(32),
    etaItemCode: optionalStr(64),
    etaTaxType: optionalStr(32),
    etaTaxSubtype: optionalStr(32),
    minStockMilli: z.number().int().min(0).default(0),
    trackStock: z.boolean().default(true),
    allowNegativeStock: z.boolean().default(true),
    isWeighed: z.boolean().default(false),
    isActive: z.boolean().default(true),
    units: z.array(productUnitSchema).max(20).default([]),
  })
  .strict();

const ProductBarcodeDataSchema = z
  .object({
    productId: ulidSchema,
    productUnitId: ulidSchema.nullable().optional(),
  })
  .strict();

const ProductBranchPriceDataSchema = z
  .object({
    branchId: ulidSchema,
    productId: ulidSchema,
    productUnitId: ulidSchema.nullable().optional(),
    sellingPrice: z.number().int().min(0),
  })
  .strict();

const CustomerDataSchema = z
  .object({
    name: nonEmptyStr(200),
    phone: z.string().trim().max(32).default(""),
    buyerType: z.enum(["P", "B", "F"]).default("P"),
    taxId: optionalStr(50),
    nationalId: optionalStr(50),
    address: addressSchema,
    creditLimit: z.number().int().min(0).default(0),
    isActive: z.boolean().default(true),
  })
  .strict();

const SupplierDataSchema = z
  .object({
    name: nonEmptyStr(200),
    phone: z.string().trim().max(32).default(""),
    taxId: optionalStr(50),
    address: addressSchema,
    isActive: z.boolean().default(true),
  })
  .strict();

const ExpenseCategoryDataSchema = z
  .object({
    name: nonEmptyStr(120),
    isActive: z.boolean().default(true),
  })
  .strict();

const UpsertMasterEnvelopeSchema = z
  .object({
    collection: z.enum(MASTER_COLLECTIONS),
    id: z.string().trim().min(1).max(128),
    data: z.record(z.unknown()).optional(),
    expectedRevision: z.number().int().min(0).optional(),
    delete: z.boolean().default(false),
  })
  .strict();

export interface ParsedUpsertMasterRequest {
  collection: MasterCollection;
  spec: MasterCollectionSpec;
  id: string;
  data?: Record<string, unknown>;
  expectedRevision?: number;
  delete: boolean;
}

/**
 * Validates the outer `upsertMaster` envelope, collection allow-list,
 * document ID format, tombstone rules, and collection-specific field schema
 * (enforcing integer piastres, integer `*Milli`, and integer basis points).
 */
export function parseUpsertMasterRequest(
  rawData: unknown,
  companyId: string
): ParsedUpsertMasterRequest {
  const envelope = UpsertMasterEnvelopeSchema.safeParse(rawData);
  if (!envelope.success) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid upsertMaster request.",
      envelope.error.flatten()
    );
  }

  const input = envelope.data;
  const spec = MASTER_COLLECTION_SPECS[input.collection];

  if (input.delete && !spec.allowTombstone) {
    throw new HttpsError(
      "invalid-argument",
      `Collection '${input.collection}' does not support tombstones.`
    );
  }

  // Validate document ID format per collection kind.
  if (spec.idKind === "company") {
    if (input.id !== companyId) {
      throw new HttpsError(
        "permission-denied",
        "Company document ID must match caller's active company."
      );
    }
  } else if (spec.idKind === "ulid") {
    if (!isValidUlid(input.id)) {
      throw new HttpsError(
        "invalid-argument",
        `Document ID for '${input.collection}' must be a valid ULID.`
      );
    }
  } else if (spec.idKind === "barcode") {
    if (input.id.includes("/") || input.id.startsWith("__")) {
      throw new HttpsError(
        "invalid-argument",
        "Barcode ID contains forbidden path characters."
      );
    }
  } else if (spec.idKind === "branchPriceKey") {
    if (input.id.includes("/") || input.id.startsWith("__")) {
      throw new HttpsError(
        "invalid-argument",
        "Branch price key contains forbidden path characters."
      );
    }
  }

  if (input.delete) {
    return {
      collection: input.collection,
      spec,
      id: input.id,
      expectedRevision: input.expectedRevision,
      delete: true,
    };
  }

  if (!input.data) {
    throw new HttpsError(
      "invalid-argument",
      "upsertMaster requires 'data' when delete is false."
    );
  }

  const validatedData = validateCollectionPayload(
    input.collection,
    input.id,
    input.data
  );

  return {
    collection: input.collection,
    spec,
    id: input.id,
    data: validatedData,
    expectedRevision: input.expectedRevision,
    delete: false,
  };
}

function validateCollectionPayload(
  collection: MasterCollection,
  docId: string,
  data: Record<string, unknown>
): Record<string, unknown> {
  const schemaMap: Record<MasterCollection, z.ZodTypeAny> = {
    company: CompanyPatchSchema,
    branches: BranchDataSchema,
    categories: CategoryDataSchema,
    units: UnitDataSchema,
    products: ProductDataSchema,
    productBarcodes: ProductBarcodeDataSchema,
    productBranchPrices: ProductBranchPriceDataSchema,
    customers: CustomerDataSchema,
    suppliers: SupplierDataSchema,
    expenseCategories: ExpenseCategoryDataSchema,
  };

  const parsed = schemaMap[collection].safeParse(data);
  if (!parsed.success) {
    throw new HttpsError(
      "invalid-argument",
      `Invalid '${collection}' payload.`,
      parsed.error.flatten()
    );
  }

  const normalized = parsed.data as Record<string, unknown>;

  if (collection === "company" && Object.keys(normalized).length === 0) {
    throw new HttpsError(
      "invalid-argument",
      "Company settings update must include at least one field."
    );
  }

  if (collection === "productBranchPrices") {
    const branchId = String(normalized.branchId);
    const productId = String(normalized.productId);
    const unitKey =
      typeof normalized.productUnitId === "string" &&
      normalized.productUnitId.length > 0
        ? normalized.productUnitId
        : "base";
    const expectedId = `${branchId}_${productId}_${unitKey}`;
    if (docId !== expectedId) {
      throw new HttpsError(
        "invalid-argument",
        `productBranchPrices id must match '${expectedId}'.`
      );
    }
  }

  if (collection === "productBarcodes") {
    return {
      ...normalized,
      barcode: docId,
    };
  }

  return normalized;
}

/**
 * Verifies optimistic concurrency (`expectedRevision`) and computes the next
 * monotonic revision integer (`sync-strategy §4`, `05-sync-engine.md` PR B).
 */
export function resolveNextRevision(options: {
  exists: boolean;
  existingRevision: number;
  expectedRevision?: number;
  isDelete: boolean;
}): number {
  if (options.isDelete && !options.exists) {
    throw new HttpsError("not-found", "Cannot tombstone a non-existent document.");
  }

  if (!options.exists) {
    if (
      options.expectedRevision !== undefined &&
      options.expectedRevision !== 0
    ) {
      throw new HttpsError(
        "failed-precondition",
        `Revision conflict: expected revision ${options.expectedRevision}, but document does not exist.`
      );
    }
    return 1;
  }

  if (
    options.expectedRevision !== undefined &&
    options.expectedRevision !== options.existingRevision
  ) {
    throw new HttpsError(
      "failed-precondition",
      `Revision conflict: expected ${options.expectedRevision}, current is ${options.existingRevision}.`
    );
  }

  return options.existingRevision + 1;
}

/**
 * Checks secondary authorization rules that depend on existing document state:
 * - Changing `sellingPrice` on an existing `products` doc requires
 *   `products.price_change` in addition to `products.edit`.
 * - Operating on a branch-scoped doc (`productBranchPrices`, `branches`)
 *   checks caller's `branchIds` scope.
 */
export function enforceSecondaryMasterGuards(options: {
  collection: MasterCollection;
  docId: string;
  incomingData?: Record<string, unknown>;
  existingData?: Record<string, unknown>;
  isDelete: boolean;
  caller: {
    roleId: string;
    rolePermissions: readonly string[];
    enabledModules: readonly string[];
    branchIds: readonly string[];
  };
}): void {
  const { collection, docId, incomingData, existingData, isDelete, caller } =
    options;

  // Enforce branch scope on branch-specific reference collections.
  if (caller.branchIds.length > 0) {
    if (collection === "branches" && !caller.branchIds.includes(docId)) {
      throw new HttpsError(
        "permission-denied",
        "Caller cannot modify a branch outside their assigned branch scope."
      );
    }
    if (collection === "productBranchPrices") {
      const targetBranchId =
        typeof incomingData?.branchId === "string"
          ? incomingData.branchId
          : typeof existingData?.branchId === "string"
            ? existingData.branchId
            : docId.split("_")[0] ?? "";
      if (!caller.branchIds.includes(targetBranchId)) {
        throw new HttpsError(
          "permission-denied",
          "Caller cannot modify branch prices outside their assigned branch scope."
        );
      }
    }
  }

  // Changing sellingPrice on an existing product requires `products.price_change`.
  if (
    collection === "products" &&
    !isDelete &&
    existingData !== undefined &&
    incomingData !== undefined &&
    typeof existingData.sellingPrice === "number" &&
    typeof incomingData.sellingPrice === "number" &&
    existingData.sellingPrice !== incomingData.sellingPrice
  ) {
    const canChangePrice = hasPermission({
      roleId: caller.roleId,
      rolePermissions: caller.rolePermissions,
      enabledModules: caller.enabledModules,
      permission: PERMISSIONS.productsPriceChange,
    });
    if (!canChangePrice) {
      throw new HttpsError(
        "permission-denied",
        "Missing permission 'products.price_change' to change product selling price."
      );
    }
  }
}

export interface CatalogDependantCounts {
  readonly referencedProductCount: number;
  readonly childCategoryCount: number;
}

/**
 * Enforces catalog referential & quantity-precision integrity (`TAS2-9`):
 * - Tombstoning a `units` doc is blocked while non-deleted `products` reference
 *   it as `baseUnitId`.
 * - Tombstoning a `categories` doc is blocked while non-deleted `products`
 *   reference it as `categoryId` or non-deleted child `categories` reference it
 *   as `parentId`.
 * - Lowering `decimals` on an existing `units` doc is blocked while non-deleted
 *   `products` reference it (raising `decimals` remains allowed).
 */
export function enforceCatalogIntegrityGuards(options: {
  collection: MasterCollection;
  isDelete: boolean;
  incomingData?: Record<string, unknown>;
  existingData?: Record<string, unknown>;
  dependants: CatalogDependantCounts;
}): void {
  const { collection, isDelete, incomingData, existingData, dependants } =
    options;

  if (collection === "units" && isDelete) {
    if (dependants.referencedProductCount > 0) {
      throw new HttpsError(
        "failed-precondition",
        "Cannot delete unit because non-deleted products still reference it.",
        {
          reason: "unit_in_use",
          dependantProductCount: dependants.referencedProductCount,
        }
      );
    }
    return;
  }

  if (collection === "categories" && isDelete) {
    if (
      dependants.referencedProductCount > 0 ||
      dependants.childCategoryCount > 0
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Cannot delete category because products or child categories still reference it.",
        {
          reason: "category_in_use",
          dependantProductCount: dependants.referencedProductCount,
          dependantCategoryCount: dependants.childCategoryCount,
        }
      );
    }
    return;
  }

  if (
    collection === "units" &&
    !isDelete &&
    existingData !== undefined &&
    incomingData !== undefined
  ) {
    const existingDecimals =
      typeof existingData.decimals === "number" ? existingData.decimals : 0;
    const incomingDecimals =
      typeof incomingData.decimals === "number"
        ? incomingData.decimals
        : existingDecimals;
    if (
      incomingDecimals < existingDecimals &&
      dependants.referencedProductCount > 0
    ) {
      throw new HttpsError(
        "failed-precondition",
        `Cannot lower unit decimals from ${existingDecimals} to ${incomingDecimals} while products reference this unit.`,
        {
          reason: "unit_decimals_lowered",
          existingDecimals,
          requestedDecimals: incomingDecimals,
          dependantProductCount: dependants.referencedProductCount,
        }
      );
    }
  }
}
