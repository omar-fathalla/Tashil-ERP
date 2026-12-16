import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import {
  enforceCashCustomerProtection,
  normalizeOptionalIdDigits,
  parseAndNormalizePartyPhone,
} from "./parties";
import { hasPermission, PERMISSIONS, type Permission } from "./permissions";
import {
  isSafeBarcodeDocId,
  normalizeBarcodeDigits,
  type OfflineProductBarcode,
} from "./productsOffline";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().refine(isValidUlid, "Must be a valid ULID.");
const nonEmptyStr = (max = 200) => z.string().trim().min(1).max(max);
const optionalStr = (max = 200) =>
  z.string().trim().min(1).max(max).nullable().optional();

const addressSchema = z
  .object({
    country: z.string().trim().max(4).optional(),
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
  "offers",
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
  offers: {
    permission: PERMISSIONS.productsPriceChange,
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

const productBarcodeInlineSchema = z
  .object({
    barcode: z.string().trim().min(1).max(128),
    productUnitId: ulidSchema.nullable().optional(),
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
    barcodes: z.array(productBarcodeInlineSchema).max(50).optional(),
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

const OfferDataSchema = z
  .object({
    name: nonEmptyStr(160),
    kind: z.enum(["percent", "fixed_amount", "buy_x_get_y"]),
    targetType: z.enum(["product", "category"]),
    targetId: ulidSchema,
    branchId: ulidSchema.nullable().optional(),
    discountBp: z.number().int().min(0).max(10000).default(0),
    discountAmountPiastres: z.number().int().min(0).default(0),
    buyQtyMilli: z.number().int().min(0).default(0),
    freeQtyMilli: z.number().int().min(0).default(0),
    startsAt: z.number().int().positive(),
    endsAt: z.number().int().positive(),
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
    offers: OfferDataSchema,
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

  if (collection === "products") {
    const units = Array.isArray(normalized.units)
      ? (normalized.units as Array<{ id: string; name: string }>)
      : [];
    const seenIds = new Set<string>();
    const seenNames = new Set<string>();
    for (const unit of units) {
      if (seenIds.has(unit.id)) {
        throw new HttpsError(
          "invalid-argument",
          `Duplicate packaging unit id '${unit.id}' in products.units.`
        );
      }
      seenIds.add(unit.id);
      const normalizedName = unit.name.trim().toLowerCase();
      if (seenNames.has(normalizedName)) {
        throw new HttpsError(
          "invalid-argument",
          `Duplicate packaging unit name '${unit.name}' in products.units.`
        );
      }
      seenNames.add(normalizedName);
    }
  }

  if (collection === "customers") {
    return {
      ...normalized,
      phone: parseAndNormalizePartyPhone(String(normalized.phone ?? "")),
      taxId: normalizeOptionalIdDigits(
        normalized.taxId as string | null | undefined,
        "taxId"
      ),
      nationalId: normalizeOptionalIdDigits(
        normalized.nationalId as string | null | undefined,
        "nationalId"
      ),
    };
  }

  if (collection === "suppliers") {
    return {
      ...normalized,
      phone: parseAndNormalizePartyPhone(String(normalized.phone ?? "")),
      taxId: normalizeOptionalIdDigits(
        normalized.taxId as string | null | undefined,
        "taxId"
      ),
    };
  }

  if (collection === "products" && Array.isArray(normalized.barcodes)) {
    const unitIds = new Set<string>(
      Array.isArray(normalized.units)
        ? normalized.units
            .map((u) =>
              typeof u === "object" && u !== null
                ? (u as Record<string, unknown>).id
                : null
            )
            .filter((id): id is string => typeof id === "string")
        : []
    );
    const seen = new Set<string>();
    const cleanBarcodes: OfflineProductBarcode[] = [];
    for (const rawEntry of normalized.barcodes as Array<{
      barcode: string;
      productUnitId?: string | null;
    }>) {
      const code = normalizeBarcodeDigits(rawEntry.barcode);
      if (!isSafeBarcodeDocId(code)) {
        throw new HttpsError(
          "invalid-argument",
          "Product barcode contains forbidden characters or is empty."
        );
      }
      if (seen.has(code)) {
        throw new HttpsError(
          "invalid-argument",
          `Duplicate barcode '${code}' in product request.`
        );
      }
      const unitId = rawEntry.productUnitId ?? null;
      if (unitId !== null && !unitIds.has(unitId)) {
        throw new HttpsError(
          "invalid-argument",
          `Barcode '${code}' references an unknown productUnitId.`
        );
      }
      seen.add(code);
      cleanBarcodes.push({ barcode: code, productUnitId: unitId });
    }
    return {
      ...normalized,
      barcodes: cleanBarcodes,
    };
  }

  if (collection === "productBarcodes") {
    return {
      ...normalized,
      barcode: docId,
    };
  }

  if (collection === "offers") {
    const startsAt = normalized.startsAt as number;
    const endsAt = normalized.endsAt as number;
    if (endsAt <= startsAt) {
      throw new HttpsError(
        "invalid-argument",
        "Offer 'endsAt' must be strictly greater than 'startsAt'."
      );
    }
    const kind = normalized.kind as string;
    const discountBp = (normalized.discountBp as number) ?? 0;
    const discountAmountPiastres =
      (normalized.discountAmountPiastres as number) ?? 0;
    const buyQtyMilli = (normalized.buyQtyMilli as number) ?? 0;
    const freeQtyMilli = (normalized.freeQtyMilli as number) ?? 0;
    if (kind === "percent") {
      if (discountBp < 1 || discountBp > 10000) {
        throw new HttpsError(
          "invalid-argument",
          "Percent offer requires 'discountBp' between 1 and 10000."
        );
      }
      return {
        ...normalized,
        branchId: (normalized.branchId as string | null | undefined) ?? null,
        discountBp,
        discountAmountPiastres: 0,
        buyQtyMilli: 0,
        freeQtyMilli: 0,
      };
    }
    if (kind === "fixed_amount") {
      if (discountAmountPiastres < 1) {
        throw new HttpsError(
          "invalid-argument",
          "Fixed-amount offer requires 'discountAmountPiastres' >= 1."
        );
      }
      return {
        ...normalized,
        branchId: (normalized.branchId as string | null | undefined) ?? null,
        discountBp: 0,
        discountAmountPiastres,
        buyQtyMilli: 0,
        freeQtyMilli: 0,
      };
    }
    if (buyQtyMilli < 1 || freeQtyMilli < 1) {
      throw new HttpsError(
        "invalid-argument",
        "Buy-X-Get-Y offer requires positive 'buyQtyMilli' and 'freeQtyMilli'."
      );
    }
    return {
      ...normalized,
      branchId: (normalized.branchId as string | null | undefined) ?? null,
      discountBp: 0,
      discountAmountPiastres: 0,
      buyQtyMilli,
      freeQtyMilli,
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
    if (collection === "offers") {
      if (existingData !== undefined) {
        const existingBranchId =
          typeof existingData.branchId === "string" &&
          existingData.branchId.trim().length > 0
            ? existingData.branchId.trim()
            : null;
        if (
          existingBranchId === null ||
          !caller.branchIds.includes(existingBranchId)
        ) {
          throw new HttpsError(
            "permission-denied",
            "Branch-scoped caller cannot modify company-wide or out-of-scope offers."
          );
        }
      }
      if (!isDelete) {
        const incomingBranchId =
          typeof incomingData?.branchId === "string" &&
          incomingData.branchId.trim().length > 0
            ? incomingData.branchId.trim()
            : null;
        if (
          incomingBranchId === null ||
          !caller.branchIds.includes(incomingBranchId)
        ) {
          throw new HttpsError(
            "permission-denied",
            "Branch-scoped caller cannot create or reassign company-wide or out-of-scope offers."
          );
        }
      }
    }
  }

  if (collection === "customers") {
    enforceCashCustomerProtection({
      docId,
      isDelete,
      incomingData,
      existingData,
    });
  }

  // Changing base sellingPrice or any packaging unit sellingPrice on an
  // existing product requires `products.price_change`.
  if (
    collection === "products" &&
    !isDelete &&
    existingData !== undefined &&
    incomingData !== undefined &&
    hasProductPriceChanged(existingData, incomingData)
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

interface StoredProductUnit {
  readonly id: string;
  readonly sellingPrice?: number | null;
}

function readUnitPriceMap(
  data: Record<string, unknown> | undefined
): Map<string, number | null> {
  const map = new Map<string, number | null>();
  if (!data || !Array.isArray(data.units)) return map;
  for (const entry of data.units) {
    if (typeof entry !== "object" || entry === null) continue;
    const u = entry as StoredProductUnit;
    if (typeof u.id !== "string" || u.id.length === 0) continue;
    const price =
      typeof u.sellingPrice === "number" ? u.sellingPrice : null;
    map.set(u.id, price);
  }
  return map;
}

function hasProductPriceChanged(
  existingData: Record<string, unknown>,
  incomingData: Record<string, unknown>
): boolean {
  if (
    typeof existingData.sellingPrice === "number" &&
    typeof incomingData.sellingPrice === "number" &&
    existingData.sellingPrice !== incomingData.sellingPrice
  ) {
    return true;
  }

  const oldUnitPrices = readUnitPriceMap(existingData);
  const newUnitPrices = readUnitPriceMap(incomingData);
  const allUnitIds = new Set<string>([
    ...oldUnitPrices.keys(),
    ...newUnitPrices.keys(),
  ]);
  for (const unitId of allUnitIds) {
    const oldPrice = oldUnitPrices.get(unitId) ?? null;
    const newPrice = newUnitPrices.get(unitId) ?? null;
    if (oldPrice !== newPrice) {
      return true;
    }
  }
  return false;
}

/**
 * Enforces company-wide barcode uniqueness inside the `upsertMaster`
 * transaction (`docs/plan/steps/07-products.md` Task 1, `TAS2-8`):
 * - An active (`deletedAt == null`) barcode cannot be silently overwritten by
 *   a different product (`already-exists`, `reason: "barcode_already_exists"`).
 * - Re-creating an active barcode without `expectedRevision` is rejected even
 *   for the same product so duplicate adds fail explicitly.
 * - Previously tombstoned barcodes (`deletedAt != null`) may be reclaimed.
 */
export function enforceBarcodeUniquenessGuard(options: {
  barcode: string;
  exists: boolean;
  existingData?: Record<string, unknown>;
  incomingProductId: string;
  expectedRevision?: number;
  existingProductName?: string;
  existingSellingPrice?: number;
}): void {
  const {
    barcode,
    exists,
    existingData,
    incomingProductId,
    expectedRevision,
    existingProductName,
    existingSellingPrice,
  } = options;
  if (!exists || !existingData) return;

  const isActive =
    existingData.deletedAt === null || existingData.deletedAt === undefined;
  if (!isActive) return;

  const existingProductId =
    typeof existingData.productId === "string" ? existingData.productId : "";

  const conflictDetails: Record<string, unknown> = {
    reason: "barcode_already_exists",
    barcode,
    existingProductId,
  };
  if (existingProductName !== undefined) {
    conflictDetails.existingProductName = existingProductName;
  }
  if (existingSellingPrice !== undefined) {
    conflictDetails.existingSellingPrice = existingSellingPrice;
  }

  if (existingProductId !== incomingProductId) {
    throw new HttpsError(
      "already-exists",
      `Barcode '${barcode}' is already assigned to another active product.`,
      conflictDetails
    );
  }

  if (expectedRevision === undefined) {
    throw new HttpsError(
      "already-exists",
      `Barcode '${barcode}' already exists on this product.`,
      conflictDetails
    );
  }
}

export type PriceChangeScope =
  | "company_base"
  | "product_unit"
  | "branch_base"
  | "branch_unit";

export interface PriceChangeLogDraft {
  readonly productId: string;
  readonly branchId: string | null;
  readonly productUnitId: string | null;
  readonly scope: PriceChangeScope;
  readonly oldPrice: number | null;
  readonly newPrice: number | null;
  readonly sourceCollection: "products" | "productBranchPrices";
  readonly sourceRevision: number;
}

/**
 * Computes immutable `priceChangeLogs` audit records for price mutations in
 * `products` (base or packaging unit prices) and `productBranchPrices`
 * (`docs/plan/steps/07-products.md` Task 1, `core-schema §3`).
 */
export function buildPriceChangeLogEntries(options: {
  collection: MasterCollection;
  docId: string;
  exists: boolean;
  existingData?: Record<string, unknown>;
  incomingData?: Record<string, unknown>;
  isDelete: boolean;
  revision: number;
}): PriceChangeLogDraft[] {
  const {
    collection,
    docId,
    exists,
    existingData,
    incomingData,
    isDelete,
    revision,
  } = options;
  const entries: PriceChangeLogDraft[] = [];

  if (
    collection === "products" &&
    !isDelete &&
    exists &&
    existingData !== undefined &&
    incomingData !== undefined
  ) {
    const oldBase =
      typeof existingData.sellingPrice === "number"
        ? existingData.sellingPrice
        : null;
    const newBase =
      typeof incomingData.sellingPrice === "number"
        ? incomingData.sellingPrice
        : null;
    if (oldBase !== newBase) {
      entries.push({
        productId: docId,
        branchId: null,
        productUnitId: null,
        scope: "company_base",
        oldPrice: oldBase,
        newPrice: newBase,
        sourceCollection: "products",
        sourceRevision: revision,
      });
    }

    const oldUnits = readUnitPriceMap(existingData);
    const newUnits = readUnitPriceMap(incomingData);
    const allUnitIds = new Set<string>([...oldUnits.keys(), ...newUnits.keys()]);
    for (const unitId of allUnitIds) {
      const oldUnitPrice = oldUnits.get(unitId) ?? null;
      const newUnitPrice = newUnits.get(unitId) ?? null;
      if (oldUnitPrice !== newUnitPrice) {
        entries.push({
          productId: docId,
          branchId: null,
          productUnitId: unitId,
          scope: "product_unit",
          oldPrice: oldUnitPrice,
          newPrice: newUnitPrice,
          sourceCollection: "products",
          sourceRevision: revision,
        });
      }
    }
    return entries;
  }

  if (collection === "productBranchPrices") {
    const wasActive =
      exists &&
      existingData !== undefined &&
      (existingData.deletedAt === null || existingData.deletedAt === undefined);
    const oldPrice =
      wasActive && typeof existingData?.sellingPrice === "number"
        ? existingData.sellingPrice
        : null;
    const newPrice =
      !isDelete && typeof incomingData?.sellingPrice === "number"
        ? incomingData.sellingPrice
        : null;

    if (oldPrice === newPrice) return entries;

    const branchId =
      typeof incomingData?.branchId === "string"
        ? incomingData.branchId
        : typeof existingData?.branchId === "string"
          ? existingData.branchId
          : null;
    const productId =
      typeof incomingData?.productId === "string"
        ? incomingData.productId
        : typeof existingData?.productId === "string"
          ? existingData.productId
          : "";
    const rawUnitId =
      incomingData !== undefined && "productUnitId" in incomingData
        ? incomingData.productUnitId
        : existingData?.productUnitId;
    const productUnitId =
      typeof rawUnitId === "string" && rawUnitId.length > 0 ? rawUnitId : null;

    if (productId.length > 0) {
      entries.push({
        productId,
        branchId,
        productUnitId,
        scope: productUnitId === null ? "branch_base" : "branch_unit",
        oldPrice,
        newPrice,
        sourceCollection: "productBranchPrices",
        sourceRevision: revision,
      });
    }
  }

  return entries;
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
