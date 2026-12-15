import { z } from "zod";
import type { ModuleId } from "./modules";
import { hasPermission, type Permission } from "./permissions";
import { isValidUlid } from "./ulid";

/**
 * Canonical reasons for stock waste / shrinkage documents (`Step 09`, `TAS2-37`).
 */
export const WASTE_REASONS = [
  "damaged",
  "expired",
  "spoilage",
  "theft",
  "other",
] as const;

export type WasteReason = (typeof WASTE_REASONS)[number];

const OpeningBalanceLineSchema = z.object({
  lineNo: z.number().int().min(1),
  productId: z.string().trim().refine(isValidUlid, "Invalid productId ULID"),
  productName: z.string().trim().min(1).max(240).optional(),
  quantityMilli: z.number().int().min(1),
  unitCost: z.number().int().min(0).default(0),
});

const OpeningBalancePayloadSchema = z.object({
  branchId: z.string().trim().refine(isValidUlid, "Invalid branchId ULID"),
  createdBy: z.string().trim().refine(isValidUlid, "Invalid createdBy ULID"),
  notes: z.string().trim().max(500).nullable().optional(),
  lines: z.array(OpeningBalanceLineSchema).min(1).max(500),
});

const StockCountLineSchema = z.object({
  lineNo: z.number().int().min(1),
  productId: z.string().trim().refine(isValidUlid, "Invalid productId ULID"),
  productName: z.string().trim().min(1).max(240).optional(),
  expectedMilli: z.number().int(),
  countedMilli: z.number().int().min(0),
  diffMilli: z.number().int(),
  unitCost: z.number().int().min(0).default(0),
});

const StockCountPayloadSchema = z.object({
  branchId: z.string().trim().refine(isValidUlid, "Invalid branchId ULID"),
  createdBy: z.string().trim().refine(isValidUlid, "Invalid createdBy ULID"),
  categoryId: z
    .string()
    .trim()
    .refine(isValidUlid, "Invalid categoryId ULID")
    .nullable()
    .optional(),
  notes: z.string().trim().max(500).nullable().optional(),
  lines: z.array(StockCountLineSchema).min(1).max(1000),
});

const StockWasteLineSchema = z.object({
  lineNo: z.number().int().min(1),
  productId: z.string().trim().refine(isValidUlid, "Invalid productId ULID"),
  productName: z.string().trim().min(1).max(240).optional(),
  quantityMilli: z.number().int().min(1),
  unitCost: z.number().int().min(0).default(0),
  reason: z.enum(WASTE_REASONS).optional(),
});

const StockWastePayloadSchema = z.object({
  branchId: z.string().trim().refine(isValidUlid, "Invalid branchId ULID"),
  createdBy: z.string().trim().refine(isValidUlid, "Invalid createdBy ULID"),
  reason: z.enum(WASTE_REASONS),
  notes: z.string().trim().max(500).nullable().optional(),
  lines: z.array(StockWasteLineSchema).min(1).max(500),
});

export type InventoryDocumentCollection =
  | "openingBalances"
  | "stockCounts"
  | "stockWaste";

export const INVENTORY_COLLECTION_PERMISSIONS: Readonly<
  Record<InventoryDocumentCollection, Permission>
> = {
  openingBalances: "inventory.adjust",
  stockCounts: "inventory.count",
  stockWaste: "inventory.adjust",
};

export function isInventoryDocumentCollection(
  collection: string
): collection is InventoryDocumentCollection {
  return collection in INVENTORY_COLLECTION_PERMISSIONS;
}

export type InventoryPayloadValidation =
  | { ok: true; createdBy: string }
  | { ok: false; reason: string };

function hasUniqueLineNos(lines: ReadonlyArray<{ lineNo: number }>): boolean {
  const seen = new Set<number>();
  for (const line of lines) {
    if (seen.has(line.lineNo)) return false;
    seen.add(line.lineNo);
  }
  return true;
}

/**
 * Validates an immutable Step 09 inventory document (`openingBalances`,
 * `stockCounts`, `stockWaste`) pushed via `syncPush` (`core-schema §5.1`,
 * `docs/plan/steps/09-inventory.md`, `TAS2-15`).
 *
 * Requires a valid ULID `createdBy` actor; callers MUST also authorize that
 * member inside the Firestore transaction via `authorizeInventoryDocumentActor`.
 */
export function validateInventoryDocumentPayload(
  collection: InventoryDocumentCollection,
  payload: Record<string, unknown>
): InventoryPayloadValidation {
  const rawCreatedBy =
    typeof payload.createdBy === "string" ? payload.createdBy.trim() : "";
  if (!rawCreatedBy || !isValidUlid(rawCreatedBy)) {
    return { ok: false, reason: "inventory_document_forbidden" };
  }

  if (collection === "openingBalances") {
    const parsed = OpeningBalancePayloadSchema.safeParse(payload);
    if (!parsed.success || !hasUniqueLineNos(parsed.data.lines)) {
      return { ok: false, reason: "invalid_opening_balance_payload" };
    }
    return { ok: true, createdBy: parsed.data.createdBy };
  }

  if (collection === "stockCounts") {
    const parsed = StockCountPayloadSchema.safeParse(payload);
    if (!parsed.success || !hasUniqueLineNos(parsed.data.lines)) {
      return { ok: false, reason: "invalid_stock_count_payload" };
    }
    for (const line of parsed.data.lines) {
      if (line.diffMilli !== line.countedMilli - line.expectedMilli) {
        return { ok: false, reason: "invalid_stock_count_diff" };
      }
    }
    return { ok: true, createdBy: parsed.data.createdBy };
  }

  const parsed = StockWastePayloadSchema.safeParse(payload);
  if (!parsed.success || !hasUniqueLineNos(parsed.data.lines)) {
    return { ok: false, reason: "invalid_stock_waste_payload" };
  }
  return { ok: true, createdBy: parsed.data.createdBy };
}

export type InventoryActorAuthResult =
  | { ok: true; roleId: string }
  | { ok: false; reason: "inventory_document_forbidden" };

/**
 * Authorizes the `createdBy` member on an offline inventory document push
 * (`openingBalances` -> `inventory.adjust`, `stockCounts` -> `inventory.count`,
 * `stockWaste` -> `inventory.adjust`) using the same `hasPermission` helper as
 * `upsertMaster`.
 */
export function authorizeInventoryDocumentActor(options: {
  collection: InventoryDocumentCollection;
  memberExists: boolean;
  memberData?: Record<string, unknown>;
  roleExists: boolean;
  roleData?: Record<string, unknown>;
  enabledModules: readonly ModuleId[];
}): InventoryActorAuthResult {
  if (!options.memberExists || !options.memberData) {
    return { ok: false, reason: "inventory_document_forbidden" };
  }
  if (
    options.memberData.status !== "active" ||
    options.memberData.deletedAt != null
  ) {
    return { ok: false, reason: "inventory_document_forbidden" };
  }

  const roleId =
    typeof options.memberData.roleId === "string"
      ? options.memberData.roleId.trim()
      : "";
  if (!roleId) {
    return { ok: false, reason: "inventory_document_forbidden" };
  }

  let rolePermissions: string[] = [];
  if (roleId !== "owner") {
    if (
      !options.roleExists ||
      !options.roleData ||
      options.roleData.deletedAt != null
    ) {
      return { ok: false, reason: "inventory_document_forbidden" };
    }
    const rawPerms = options.roleData.permissions;
    rolePermissions = Array.isArray(rawPerms)
      ? rawPerms.filter((p): p is string => typeof p === "string")
      : [];
  }

  const requiredPermission = INVENTORY_COLLECTION_PERMISSIONS[options.collection];
  const allowed = hasPermission({
    roleId,
    rolePermissions,
    enabledModules: options.enabledModules,
    permission: requiredPermission,
  });
  if (!allowed) {
    return { ok: false, reason: "inventory_document_forbidden" };
  }

  return { ok: true, roleId };
}
