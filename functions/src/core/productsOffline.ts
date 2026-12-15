import { z } from "zod";
import { hasPermission, PERMISSIONS } from "./permissions";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().refine(isValidUlid, "Must be a valid ULID.");
const nonEmptyStr = (max = 200) => z.string().trim().min(1).max(max);
const optionalStr = (max = 200) =>
  z.string().trim().min(1).max(max).nullable().optional();

const offlineProductUnitSchema = z
  .object({
    id: ulidSchema,
    name: nonEmptyStr(80),
    factorMilli: z.number().int().positive().max(1_000_000_000),
    sellingPrice: z.number().int().min(0).nullable().optional(),
    isDefaultSale: z.boolean().default(false),
    isDefaultPurchase: z.boolean().default(false),
  })
  .strict();

const offlineProductBarcodeSchema = z
  .object({
    barcode: z.string().trim().min(1).max(128),
    productUnitId: ulidSchema.nullable().optional(),
  })
  .strict();

/**
 * Typed conflict payload returned by `syncPush` and `upsertMaster` when a
 * barcode is already assigned to another active product in the company
 * (`TAS2-116`).
 */
export interface BarcodeConflictDetails {
  readonly barcode: string;
  readonly existingProductId: string;
  readonly existingProductName: string;
  readonly existingSellingPrice: number;
}

export interface OfflineProductUnit {
  readonly id: string;
  readonly name: string;
  readonly factorMilli: number;
  readonly sellingPrice: number | null;
  readonly isDefaultSale: boolean;
  readonly isDefaultPurchase: boolean;
}

export interface OfflineProductBarcode {
  readonly barcode: string;
  readonly productUnitId: string | null;
}

export interface OfflineProductReferenceFields {
  readonly name: string;
  readonly nameEn: string | null;
  readonly categoryId: string | null;
  readonly baseUnitId: string;
  readonly sku: string | null;
  readonly sellingPrice: number;
  readonly costPrice: number;
  readonly vatRateBp: number | null;
  readonly etaItemType: string | null;
  readonly etaItemCode: string | null;
  readonly etaTaxType: string | null;
  readonly etaTaxSubtype: string | null;
  readonly minStockMilli: number;
  readonly trackStock: boolean;
  readonly allowNegativeStock: boolean;
  readonly isWeighed: boolean;
  readonly isActive: boolean;
  readonly units: readonly OfflineProductUnit[];
  readonly createdBy: string;
}

export type OfflineProductCreateValidation =
  | {
      readonly ok: true;
      readonly referenceFields: OfflineProductReferenceFields;
      readonly barcodes: readonly OfflineProductBarcode[];
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Normalizes a barcode string by trimming whitespace and converting
 * Arabic-Indic (`٠-٩`) and Extended Arabic-Indic (`۰-۹`) digits to ASCII `0-9`.
 */
export function normalizeBarcodeDigits(raw: string): string {
  const trimmed = raw.trim();
  if (!trimmed) return "";
  let out = "";
  for (let i = 0; i < trimmed.length; i++) {
    const code = trimmed.charCodeAt(i);
    if (code >= 0x0660 && code <= 0x0669) {
      out += String.fromCharCode(0x30 + (code - 0x0660));
    } else if (code >= 0x06f0 && code <= 0x06f9) {
      out += String.fromCharCode(0x30 + (code - 0x06f0));
    } else {
      out += trimmed[i];
    }
  }
  return out;
}

/**
 * Validates that a normalized barcode is safe for use as a Firestore document
 * ID under `companies/{cid}/productBarcodes/{barcode}`.
 */
export function isSafeBarcodeDocId(barcode: string): boolean {
  return (
    barcode.length > 0 &&
    barcode.length <= 128 &&
    !barcode.includes("/") &&
    !barcode.startsWith("__")
  );
}

/**
 * Builds the typed conflict payload for an existing product that already owns
 * a conflicting barcode (`TAS2-116`).
 */
export function buildBarcodeConflictDetails(options: {
  barcode: string;
  existingProductId: string;
  existingProductData?: Record<string, unknown>;
}): BarcodeConflictDetails {
  const name =
    typeof options.existingProductData?.name === "string"
      ? options.existingProductData.name
      : "";
  const rawPrice = options.existingProductData?.sellingPrice;
  const sellingPrice =
    typeof rawPrice === "number" && Number.isInteger(rawPrice) && rawPrice >= 0
      ? rawPrice
      : 0;
  return {
    barcode: options.barcode,
    existingProductId: options.existingProductId,
    existingProductName: name,
    existingSellingPrice: sellingPrice,
  };
}

const OfflineProductCreatePayloadSchema = z.object({
  id: ulidSchema.optional(),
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
  units: z.array(offlineProductUnitSchema).max(20).default([]),
  barcodes: z.array(offlineProductBarcodeSchema).max(50).default([]),
});

/**
 * Validates and normalizes an offline `product_create` outbox payload pushed
 * through `syncPush` (`TAS2-116`, Decision #23).
 */
export function validateOfflineProductCreate(
  payload: Record<string, unknown>,
  docId: string
): OfflineProductCreateValidation {
  if (payload.id !== undefined && payload.id !== docId) {
    return { ok: false, reason: "product_id_mismatch" };
  }

  // Require an explicit, valid `createdBy` member ULID before accepting any
  // offline product creation so `syncPush` can authorize `products.edit`.
  const createdBy =
    typeof payload.createdBy === "string" ? payload.createdBy.trim() : "";
  if (!isValidUlid(createdBy)) {
    return { ok: false, reason: "offline_product_create_forbidden" };
  }

  const parsed = OfflineProductCreatePayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_product_payload" };
  }

  const data = parsed.data;
  const unitIds = new Set<string>();
  const normalizedUnits: OfflineProductUnit[] = [];
  for (const unit of data.units) {
    if (unitIds.has(unit.id)) {
      return { ok: false, reason: "duplicate_unit_id" };
    }
    unitIds.add(unit.id);
    normalizedUnits.push({
      id: unit.id,
      name: unit.name,
      factorMilli: unit.factorMilli,
      sellingPrice: unit.sellingPrice ?? null,
      isDefaultSale: unit.isDefaultSale,
      isDefaultPurchase: unit.isDefaultPurchase,
    });
  }

  const seenBarcodes = new Set<string>();
  const normalizedBarcodes: OfflineProductBarcode[] = [];
  for (const entry of data.barcodes) {
    const code = normalizeBarcodeDigits(entry.barcode);
    if (!isSafeBarcodeDocId(code)) {
      return { ok: false, reason: "invalid_product_barcode" };
    }
    if (seenBarcodes.has(code)) {
      return { ok: false, reason: "duplicate_payload_barcode" };
    }
    const unitId = entry.productUnitId ?? null;
    if (unitId !== null && !unitIds.has(unitId)) {
      return { ok: false, reason: "invalid_barcode_unit_reference" };
    }
    seenBarcodes.add(code);
    normalizedBarcodes.push({ barcode: code, productUnitId: unitId });
  }

  return {
    ok: true,
    referenceFields: {
      name: data.name,
      nameEn: data.nameEn ?? null,
      categoryId: data.categoryId ?? null,
      baseUnitId: data.baseUnitId,
      sku: data.sku ?? null,
      sellingPrice: data.sellingPrice,
      // Server-computed weighted-average costPrice starts at 0 (`core-schema §3.3`).
      costPrice: 0,
      vatRateBp: data.vatRateBp ?? null,
      etaItemType: data.etaItemType ?? null,
      etaItemCode: data.etaItemCode ?? null,
      etaTaxType: data.etaTaxType ?? null,
      etaTaxSubtype: data.etaTaxSubtype ?? null,
      minStockMilli: data.minStockMilli,
      trackStock: data.trackStock,
      allowNegativeStock: data.allowNegativeStock,
      isWeighed: data.isWeighed,
      isActive: data.isActive,
      units: normalizedUnits,
      createdBy,
    },
    barcodes: normalizedBarcodes,
  };
}

export type OfflineProductActorAuthResult =
  | { readonly ok: true }
  | { readonly ok: false; readonly reason: string };

/**
 * Authorizes the `createdBy` member recorded on an offline `product_create`
 * outbox item (`TAS2-116`, Decision #23):
 * - Member must exist in the same company, not be tombstoned, and have
 *   `status === "active"`.
 * - Member's role must grant `products.edit` (`owner`, `manager`,
 *   `storekeeper`, or custom role with `products.edit`; NEVER `cashier`),
 *   gated by enabled company modules (`products`).
 */
export function authorizeOfflineProductActor(options: {
  memberExists: boolean;
  memberData?: Record<string, unknown>;
  roleExists: boolean;
  roleData?: Record<string, unknown>;
  enabledModules: readonly string[];
}): OfflineProductActorAuthResult {
  const { memberExists, memberData, roleExists, roleData, enabledModules } =
    options;
  if (!memberExists || !memberData) {
    return { ok: false, reason: "offline_product_create_forbidden" };
  }
  const deletedAt = memberData.deletedAt;
  if (deletedAt !== null && deletedAt !== undefined) {
    return { ok: false, reason: "offline_product_create_forbidden" };
  }
  if (memberData.status !== "active") {
    return { ok: false, reason: "offline_product_create_forbidden" };
  }

  const roleId =
    typeof memberData.roleId === "string" ? memberData.roleId.trim() : "";
  if (!roleId) {
    return { ok: false, reason: "offline_product_create_forbidden" };
  }

  let rolePermissions: string[] = [];
  if (roleId !== "owner") {
    if (!roleExists || !roleData) {
      return { ok: false, reason: "offline_product_create_forbidden" };
    }
    const roleDeletedAt = roleData.deletedAt;
    if (roleDeletedAt !== null && roleDeletedAt !== undefined) {
      return { ok: false, reason: "offline_product_create_forbidden" };
    }
    rolePermissions = Array.isArray(roleData.permissions)
      ? roleData.permissions.filter((p): p is string => typeof p === "string")
      : [];
  }

  const allowed = hasPermission({
    roleId,
    rolePermissions,
    permission: PERMISSIONS.productsEdit,
    enabledModules,
  });
  if (!allowed) {
    return { ok: false, reason: "offline_product_create_forbidden" };
  }
  return { ok: true };
}
