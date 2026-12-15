import { z } from "zod";
import type { ModuleId } from "./modules";
import { roundMulDiv } from "./money";
import { hasPermission, PERMISSIONS, type Permission } from "./permissions";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().trim().refine(isValidUlid, "Invalid ULID");

export const PURCHASE_PAYMENT_METHODS = ["cash", "credit"] as const;
export type PurchasePaymentMethod = (typeof PURCHASE_PAYMENT_METHODS)[number];

const PurchaseLineSchema = z.object({
  lineNo: z.number().int().min(1),
  productId: ulidSchema,
  productName: z.string().trim().min(1).max(240),
  productUnitId: ulidSchema.nullable().optional(),
  unitName: z.string().trim().min(1).max(80),
  unitFactorMilli: z.number().int().positive().max(1_000_000_000),
  quantityMilli: z.number().int().positive(),
  baseQuantityMilli: z.number().int().positive(),
  purchaseUnitCost: z.number().int().min(0),
  /** Integer piastres per BASE unit used by the projector for weighted cost. */
  unitCost: z.number().int().min(0),
  lineDiscount: z.number().int().min(0).default(0),
  vatRateBp: z.number().int().min(0).max(10000).default(0),
  lineGross: z.number().int().min(0),
  lineNet: z.number().int().min(0),
  lineTax: z.number().int().min(0),
  lineTotal: z.number().int().min(0),
  trackStock: z.boolean().default(true),
});

const PurchasePayloadSchema = z.object({
  branchId: ulidSchema,
  createdBy: ulidSchema,
  purchaseNo: z.string().trim().min(1).max(64),
  supplierId: ulidSchema.nullable().optional(),
  supplierName: z.string().trim().min(1).max(200),
  supplierInvoiceNo: z.string().trim().max(80).nullable().optional(),
  paymentMethod: z.enum(PURCHASE_PAYMENT_METHODS).default("cash"),
  pricesIncludeVat: z.boolean().optional(),
  subTotal: z.number().int().min(0),
  discount: z.number().int().min(0).default(0),
  tax: z.number().int().min(0).default(0),
  total: z.number().int().min(0),
  notes: z.string().trim().max(500).nullable().optional(),
  lines: z.array(PurchaseLineSchema).min(1).max(500),
});

const PurchaseVoidLineSchema = z.object({
  lineNo: z.number().int().min(1),
  productId: ulidSchema,
  productName: z.string().trim().min(1).max(240),
  productUnitId: ulidSchema.nullable().optional(),
  unitName: z.string().trim().min(1).max(80),
  unitFactorMilli: z.number().int().positive().max(1_000_000_000),
  quantityMilli: z.number().int().positive(),
  baseQuantityMilli: z.number().int().positive(),
  unitCost: z.number().int().min(0),
  lineTotal: z.number().int().min(0),
  trackStock: z.boolean().default(true),
});

const PurchaseVoidPayloadSchema = z.object({
  purchaseId: ulidSchema,
  purchaseNo: z.string().trim().min(1).max(64),
  branchId: ulidSchema,
  createdBy: ulidSchema,
  supplierId: ulidSchema.nullable().optional(),
  supplierName: z.string().trim().min(1).max(200),
  reason: z.string().trim().min(1).max(500),
  total: z.number().int().min(0),
  lines: z.array(PurchaseVoidLineSchema).min(1).max(500),
});

export type ReceivingDocumentCollection = "purchases" | "purchaseVoids";

export const RECEIVING_COLLECTION_PERMISSIONS: Readonly<
  Record<ReceivingDocumentCollection, Permission>
> = {
  purchases: PERMISSIONS.receivingCreate,
  purchaseVoids: PERMISSIONS.receivingVoid,
};

export function isReceivingDocumentCollection(
  collection: string
): collection is ReceivingDocumentCollection {
  return collection in RECEIVING_COLLECTION_PERMISSIONS;
}

export type ReceivingPayloadValidation =
  | {
      readonly ok: true;
      readonly createdBy: string;
      readonly purchaseId?: string;
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Computes base-unit quantity in thousandths (`*Milli`) from purchase-unit
 * quantity and conversion factor (`core-schema §1.4 & §5.1`, `TAS2-18`).
 */
export function computeBaseQuantityMilli(
  quantityMilli: number,
  unitFactorMilli: number
): number {
  return roundMulDiv(quantityMilli, unitFactorMilli, 1000);
}

/**
 * Computes base-unit cost in integer piastres from purchase-unit cost and
 * conversion factor (`core-schema §1.4 & §5.3`, `TAS2-18`).
 */
export function computeBaseUnitCost(
  purchaseUnitCost: number,
  unitFactorMilli: number
): number {
  return roundMulDiv(purchaseUnitCost, 1000, unitFactorMilli);
}

/**
 * Computes the effective base-unit cost in integer piastres from the line's
 * net amount (`lineNet`, after line discount + allocated invoice discount and
 * excluding recoverable exclusive VAT) divided by `baseQuantityMilli`
 * (`core-schema §1.4 & §5.3`, `TAS2-18`).
 */
export function computeNetBaseUnitCost(
  lineNet: number,
  baseQuantityMilli: number
): number {
  return roundMulDiv(lineNet, 1000, baseQuantityMilli);
}

/**
 * Validates an immutable `purchases` receiving document pushed via `syncPush`
 * (`docs/plan/steps/10-receiving.md`, `TAS2-18`, `core-schema §1.4 & §5.1`).
 */
export function validatePurchasePayload(
  payload: Record<string, unknown>
): ReceivingPayloadValidation {
  const rawCreatedBy =
    typeof payload.createdBy === "string" ? payload.createdBy.trim() : "";
  if (!rawCreatedBy || !isValidUlid(rawCreatedBy)) {
    return { ok: false, reason: "receiving_document_forbidden" };
  }

  const parsed = PurchasePayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_purchase_payload" };
  }

  const data = parsed.data;
  const seenLineNos = new Set<number>();
  let sumLineGross = 0;
  let sumLineDiscounts = 0;
  let sumLineTax = 0;
  let sumLineTotals = 0;
  let inferredVatMode: boolean | undefined = data.pricesIncludeVat;

  for (const line of data.lines) {
    if (seenLineNos.has(line.lineNo)) {
      return { ok: false, reason: "duplicate_purchase_line_no" };
    }
    seenLineNos.add(line.lineNo);

    const expectedBaseQty = computeBaseQuantityMilli(
      line.quantityMilli,
      line.unitFactorMilli
    );
    if (line.baseQuantityMilli !== expectedBaseQty) {
      return { ok: false, reason: "invalid_purchase_base_quantity" };
    }

    const expectedLineGross = roundMulDiv(
      line.purchaseUnitCost,
      line.quantityMilli,
      1000
    );
    if (line.lineGross !== expectedLineGross) {
      return { ok: false, reason: "invalid_purchase_line_gross" };
    }

    if (
      line.lineDiscount > line.lineGross ||
      line.lineNet !== line.lineGross - line.lineDiscount
    ) {
      return { ok: false, reason: "invalid_purchase_line_net" };
    }

    const exclusiveTax = roundMulDiv(line.lineNet, line.vatRateBp, 10000);
    const inclusiveTax = roundMulDiv(
      line.lineNet,
      line.vatRateBp,
      10000 + line.vatRateBp
    );

    if (inferredVatMode === true) {
      if (line.lineTax !== inclusiveTax) {
        return { ok: false, reason: "invalid_purchase_line_tax" };
      }
      if (line.lineTotal !== line.lineNet) {
        return { ok: false, reason: "invalid_purchase_line_total" };
      }
    } else if (inferredVatMode === false) {
      if (line.lineTax !== exclusiveTax) {
        return { ok: false, reason: "invalid_purchase_line_tax" };
      }
      if (line.lineTotal !== line.lineNet + line.lineTax) {
        return { ok: false, reason: "invalid_purchase_line_total" };
      }
    } else {
      const matchesExclusive =
        line.lineTax === exclusiveTax &&
        line.lineTotal === line.lineNet + line.lineTax;
      const matchesInclusive =
        line.lineTax === inclusiveTax && line.lineTotal === line.lineNet;
      if (!matchesExclusive && !matchesInclusive) {
        const taxMatchesEither =
          line.lineTax === exclusiveTax || line.lineTax === inclusiveTax;
        return {
          ok: false,
          reason: taxMatchesEither
            ? "invalid_purchase_line_total"
            : "invalid_purchase_line_tax",
        };
      }
      if (matchesExclusive !== matchesInclusive) {
        inferredVatMode = matchesInclusive;
      }
    }

    const expectedNetBaseUnitCost = computeNetBaseUnitCost(
      line.lineNet,
      line.baseQuantityMilli
    );
    if (line.unitCost !== expectedNetBaseUnitCost) {
      return { ok: false, reason: "invalid_purchase_unit_cost" };
    }

    sumLineGross += line.lineGross;
    sumLineDiscounts += line.lineDiscount;
    sumLineTax += line.lineTax;
    sumLineTotals += line.lineTotal;
  }

  if (data.subTotal !== sumLineGross) {
    return { ok: false, reason: "invalid_purchase_subtotal" };
  }
  if (data.discount !== sumLineDiscounts) {
    return { ok: false, reason: "invalid_purchase_discount" };
  }
  if (data.tax !== sumLineTax) {
    return { ok: false, reason: "invalid_purchase_tax" };
  }
  if (data.total !== sumLineTotals) {
    return { ok: false, reason: "invalid_purchase_total" };
  }

  return { ok: true, createdBy: data.createdBy };
}

/**
 * Validates an immutable `purchaseVoids` document pushed via `syncPush`
 * (`docs/plan/steps/10-receiving.md` Task 4, `TAS2-20`).
 */
export function validatePurchaseVoidPayload(
  payload: Record<string, unknown>
): ReceivingPayloadValidation {
  const rawCreatedBy =
    typeof payload.createdBy === "string" ? payload.createdBy.trim() : "";
  if (!rawCreatedBy || !isValidUlid(rawCreatedBy)) {
    return { ok: false, reason: "receiving_document_forbidden" };
  }

  const parsed = PurchaseVoidPayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_purchase_void_payload" };
  }

  const data = parsed.data;
  const seenLineNos = new Set<number>();
  let sumLineTotals = 0;

  for (const line of data.lines) {
    if (seenLineNos.has(line.lineNo)) {
      return { ok: false, reason: "duplicate_purchase_void_line_no" };
    }
    seenLineNos.add(line.lineNo);

    const expectedBaseQty = computeBaseQuantityMilli(
      line.quantityMilli,
      line.unitFactorMilli
    );
    if (line.baseQuantityMilli !== expectedBaseQty) {
      return { ok: false, reason: "invalid_purchase_void_base_quantity" };
    }
    sumLineTotals += line.lineTotal;
  }

  if (data.total !== sumLineTotals) {
    return { ok: false, reason: "invalid_purchase_void_total" };
  }

  return {
    ok: true,
    createdBy: data.createdBy,
    purchaseId: data.purchaseId,
  };
}

/**
 * Dispatches payload validation for any Step 10 receiving collection.
 */
export function validateReceivingDocumentPayload(
  collection: ReceivingDocumentCollection,
  payload: Record<string, unknown>
): ReceivingPayloadValidation {
  if (collection === "purchases") {
    return validatePurchasePayload(payload);
  }
  return validatePurchaseVoidPayload(payload);
}

export type PurchaseVoidTargetValidation =
  | { readonly ok: true }
  | { readonly ok: false; readonly reason: string };

/**
 * Verifies a `purchaseVoids/{id}` push against the target `purchases/{purchaseId}`
 * and its uniqueness lock `purchaseVoidLocks/{purchaseId}` inside the `syncPush`
 * transaction (`docs/plan/steps/10-receiving.md` AC #2, `TAS2-20`).
 */
export function validatePurchaseVoidTarget(options: {
  purchaseExists: boolean;
  purchaseData?: Record<string, unknown>;
  voidLockExists: boolean;
  voidLockData?: Record<string, unknown>;
  voidDocId: string;
  branchId: string;
  voidPayload: Record<string, unknown>;
}): PurchaseVoidTargetValidation {
  if (!options.purchaseExists || !options.purchaseData) {
    return { ok: false, reason: "purchase_not_found" };
  }
  if (options.purchaseData.branchId !== options.branchId) {
    return { ok: false, reason: "purchase_branch_mismatch" };
  }
  if (
    options.voidLockExists &&
    options.voidLockData?.voidId !== options.voidDocId
  ) {
    return { ok: false, reason: "purchase_already_voided" };
  }

  const origLines = Array.isArray(options.purchaseData.lines)
    ? (options.purchaseData.lines as Array<Record<string, unknown>>)
    : [];
  const voidLines = Array.isArray(options.voidPayload.lines)
    ? (options.voidPayload.lines as Array<Record<string, unknown>>)
    : [];

  if (
    options.purchaseData.total !== options.voidPayload.total ||
    origLines.length !== voidLines.length
  ) {
    return { ok: false, reason: "purchase_void_lines_mismatch" };
  }

  const origByLineNo = new Map<number, Record<string, unknown>>();
  for (const line of origLines) {
    if (typeof line.lineNo === "number") {
      origByLineNo.set(line.lineNo, line);
    }
  }

  for (const vLine of voidLines) {
    const lineNo = typeof vLine.lineNo === "number" ? vLine.lineNo : -1;
    const oLine = origByLineNo.get(lineNo);
    if (!oLine) {
      return { ok: false, reason: "purchase_void_lines_mismatch" };
    }
    const origTrackStock = oLine.trackStock !== false;
    const voidTrackStock = vLine.trackStock !== false;
    if (
      oLine.productId !== vLine.productId ||
      oLine.baseQuantityMilli !== vLine.baseQuantityMilli ||
      oLine.unitCost !== vLine.unitCost ||
      oLine.lineTotal !== vLine.lineTotal ||
      origTrackStock !== voidTrackStock
    ) {
      return { ok: false, reason: "purchase_void_lines_mismatch" };
    }
  }

  return { ok: true };
}

export type ReceivingActorAuthResult =
  | { readonly ok: true; readonly roleId: string }
  | { readonly ok: false; readonly reason: "receiving_document_forbidden" };

/**
 * Authorizes the `createdBy` member on an offline receiving document push
 * (`purchases` -> `receiving.create`, module `receiving`) inside the
 * `syncPush` Firestore transaction (`TAS2-18`).
 */
export function authorizeReceivingActor(options: {
  collection: ReceivingDocumentCollection;
  memberExists: boolean;
  memberData?: Record<string, unknown>;
  roleExists: boolean;
  roleData?: Record<string, unknown>;
  enabledModules: readonly ModuleId[];
}): ReceivingActorAuthResult {
  if (!options.memberExists || !options.memberData) {
    return { ok: false, reason: "receiving_document_forbidden" };
  }
  if (
    options.memberData.status !== "active" ||
    options.memberData.deletedAt != null
  ) {
    return { ok: false, reason: "receiving_document_forbidden" };
  }

  const roleId =
    typeof options.memberData.roleId === "string"
      ? options.memberData.roleId.trim()
      : "";
  if (!roleId) {
    return { ok: false, reason: "receiving_document_forbidden" };
  }

  let rolePermissions: string[] = [];
  if (roleId !== "owner") {
    if (
      !options.roleExists ||
      !options.roleData ||
      options.roleData.deletedAt != null
    ) {
      return { ok: false, reason: "receiving_document_forbidden" };
    }
    const rawPerms = options.roleData.permissions;
    rolePermissions = Array.isArray(rawPerms)
      ? rawPerms.filter((p): p is string => typeof p === "string")
      : [];
  }

  const requiredPermission =
    RECEIVING_COLLECTION_PERMISSIONS[options.collection];
  const allowed = hasPermission({
    roleId,
    rolePermissions,
    enabledModules: options.enabledModules,
    permission: requiredPermission,
  });
  if (!allowed) {
    return { ok: false, reason: "receiving_document_forbidden" };
  }

  return { ok: true, roleId };
}
