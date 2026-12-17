import { z } from "zod";
import { PERMISSIONS } from "./permissions";
import { PosActorSnapshot } from "./sales";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().refine(isValidUlid, "invalid_ulid");
const nonNegInt = z.number().int().nonnegative().safe();
const posInt = z.number().int().positive().safe();

/**
 * Single line snapshot inside an immutable `stockTransfers/{id}` document
 * (`core-schema §5.1`, `tashil-erp.dbml`, `TAS2-41`).
 */
export const StockTransferLineSchema = z.object({
  lineNo: posInt,
  productId: ulidSchema,
  productName: z.string().trim().min(1).max(200),
  quantityMilli: posInt,
  unitCost: nonNegInt,
});

/**
 * Canonical `stockTransfers/{id}` immutable outbound transfer document payload
 * pushed via `syncPush` (`TAS2-41`).
 */
export const StockTransferPayloadSchema = z.object({
  id: ulidSchema.optional(),
  transferNo: z.string().trim().min(1).max(64).optional(),
  branchId: ulidSchema.optional(),
  fromBranchId: ulidSchema,
  toBranchId: ulidSchema,
  deviceId: ulidSchema.optional(),
  deviceSeq: nonNegInt.optional(),
  deviceTime: nonNegInt.optional(),
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  notes: z.string().max(1000).nullable().optional(),
  lines: z.array(StockTransferLineSchema).min(1).max(300),
  lineCount: posInt.optional(),
  totalSentMilli: posInt.optional(),
  totalCostPiastres: nonNegInt.optional(),
});

/**
 * Single line snapshot inside an immutable `transferReceipts/{id}` document
 * (`core-schema §5.1`, `tashil-erp.dbml`, `TAS2-41`).
 *
 * `quantityMilli` is the actual received quantity in base-unit thousandths
 * (`0 <= quantityMilli <= sentQuantityMilli`); short receipts record the exact
 * shortage in `discrepancyMilli = sentQuantityMilli - quantityMilli`.
 */
export const TransferReceiptLineSchema = z.object({
  lineNo: posInt,
  productId: ulidSchema,
  productName: z.string().trim().min(1).max(200),
  sentQuantityMilli: posInt,
  quantityMilli: nonNegInt,
  discrepancyMilli: nonNegInt.optional(),
  unitCost: nonNegInt,
});

/**
 * Canonical `transferReceipts/{id}` immutable inbound receipt document payload
 * pushed via `syncPush` (`TAS2-41`).
 */
export const TransferReceiptPayloadSchema = z.object({
  id: ulidSchema.optional(),
  transferId: ulidSchema,
  branchId: ulidSchema.optional(),
  fromBranchId: ulidSchema,
  toBranchId: ulidSchema,
  deviceId: ulidSchema.optional(),
  deviceSeq: nonNegInt.optional(),
  deviceTime: nonNegInt.optional(),
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  notes: z.string().max(1000).nullable().optional(),
  lines: z.array(TransferReceiptLineSchema).min(1).max(300),
  lineCount: posInt.optional(),
  totalSentMilli: posInt.optional(),
  totalReceivedMilli: nonNegInt.optional(),
  totalDiscrepancyMilli: nonNegInt.optional(),
});

export interface ValidatedStockTransferLine {
  readonly lineNo: number;
  readonly productId: string;
  readonly productName: string;
  readonly quantityMilli: number;
  readonly unitCost: number;
}

export interface ValidatedTransferReceiptLine {
  readonly lineNo: number;
  readonly productId: string;
  readonly productName: string;
  readonly sentQuantityMilli: number;
  readonly quantityMilli: number;
  readonly discrepancyMilli: number;
  readonly unitCost: number;
}

export type StockTransferPayloadValidation =
  | {
      readonly ok: true;
      readonly fromBranchId: string;
      readonly toBranchId: string;
      readonly createdBy: string;
      readonly lines: readonly ValidatedStockTransferLine[];
    }
  | { readonly ok: false; readonly reason: string };

export type TransferReceiptPayloadValidation =
  | {
      readonly ok: true;
      readonly transferId: string;
      readonly fromBranchId: string;
      readonly toBranchId: string;
      readonly createdBy: string;
      readonly lines: readonly ValidatedTransferReceiptLine[];
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Validates schema & invariants of a `stockTransfers/{id}` payload pushed by
 * the source branch device (`TAS2-41`).
 */
export function validateStockTransferPayload(
  payload: Record<string, unknown>,
  options?: { readonly deviceBranchId?: string }
): StockTransferPayloadValidation {
  const parsed = StockTransferPayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_stock_transfer_payload" };
  }

  const data = parsed.data;
  if (data.fromBranchId === data.toBranchId) {
    return { ok: false, reason: "transfer_same_branch" };
  }
  if (
    options?.deviceBranchId &&
    data.fromBranchId !== options.deviceBranchId
  ) {
    return { ok: false, reason: "transfer_source_branch_mismatch" };
  }

  const seenLineNos = new Set<number>();
  const seenProducts = new Set<string>();
  for (const line of data.lines) {
    if (seenLineNos.has(line.lineNo)) {
      return { ok: false, reason: "duplicate_transfer_line_no" };
    }
    if (seenProducts.has(line.productId)) {
      return { ok: false, reason: "duplicate_transfer_product" };
    }
    seenLineNos.add(line.lineNo);
    seenProducts.add(line.productId);
  }

  return {
    ok: true,
    fromBranchId: data.fromBranchId,
    toBranchId: data.toBranchId,
    createdBy: data.createdBy,
    lines: data.lines,
  };
}

/**
 * Validates schema & invariants of a `transferReceipts/{id}` payload pushed by
 * the destination branch device (`TAS2-41`).
 */
export function validateTransferReceiptPayload(
  payload: Record<string, unknown>,
  options?: { readonly deviceBranchId?: string }
): TransferReceiptPayloadValidation {
  const parsed = TransferReceiptPayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_transfer_receipt_payload" };
  }

  const data = parsed.data;
  if (data.fromBranchId === data.toBranchId) {
    return { ok: false, reason: "transfer_same_branch" };
  }
  if (options?.deviceBranchId && data.toBranchId !== options.deviceBranchId) {
    return { ok: false, reason: "transfer_destination_branch_mismatch" };
  }

  const seenLineNos = new Set<number>();
  const seenProducts = new Set<string>();
  const lines: ValidatedTransferReceiptLine[] = [];

  for (const line of data.lines) {
    if (seenLineNos.has(line.lineNo)) {
      return { ok: false, reason: "duplicate_receipt_line_no" };
    }
    if (seenProducts.has(line.productId)) {
      return { ok: false, reason: "duplicate_receipt_product" };
    }
    if (line.quantityMilli > line.sentQuantityMilli) {
      return { ok: false, reason: "received_exceeds_sent" };
    }
    const expectedDiscrepancy = line.sentQuantityMilli - line.quantityMilli;
    if (
      line.discrepancyMilli !== undefined &&
      line.discrepancyMilli !== expectedDiscrepancy
    ) {
      return { ok: false, reason: "invalid_receipt_discrepancy" };
    }

    seenLineNos.add(line.lineNo);
    seenProducts.add(line.productId);
    lines.push({
      lineNo: line.lineNo,
      productId: line.productId,
      productName: line.productName,
      sentQuantityMilli: line.sentQuantityMilli,
      quantityMilli: line.quantityMilli,
      discrepancyMilli: expectedDiscrepancy,
      unitCost: line.unitCost,
    });
  }

  return {
    ok: true,
    transferId: data.transferId,
    fromBranchId: data.fromBranchId,
    toBranchId: data.toBranchId,
    createdBy: data.createdBy,
    lines,
  };
}

/**
 * Authorizes an actor sending or receiving an inter-branch stock transfer
 * (`inventory.transfer` + `inventory` module enabled + active member in
 * [branchId]).
 */
export function authorizeStockTransferActor(options: {
  readonly actor: PosActorSnapshot;
  readonly branchId: string;
  readonly enabledModules: readonly string[];
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!options.enabledModules.includes("inventory")) {
    return { ok: false, reason: "module_disabled" };
  }

  const { actor, branchId } = options;
  if (!actor.memberExists || !actor.memberData) {
    return { ok: false, reason: "actor_not_found" };
  }
  if (
    actor.memberData.status !== "active" ||
    (actor.memberData.deletedAt !== null &&
      actor.memberData.deletedAt !== undefined)
  ) {
    return { ok: false, reason: "actor_inactive" };
  }

  const branchIds = actor.memberData.branchIds;
  if (Array.isArray(branchIds) && branchIds.length > 0) {
    const allowed = branchIds.filter((b): b is string => typeof b === "string");
    if (!allowed.includes(branchId)) {
      return { ok: false, reason: "actor_branch_forbidden" };
    }
  }

  const roleId = actor.memberData.roleId;
  if (typeof roleId !== "string" || roleId.length === 0) {
    return { ok: false, reason: "actor_role_missing" };
  }
  if (roleId === "owner") {
    return { ok: true };
  }
  if (
    !actor.roleExists ||
    !actor.roleData ||
    (actor.roleData.deletedAt !== null &&
      actor.roleData.deletedAt !== undefined)
  ) {
    return { ok: false, reason: "actor_role_missing" };
  }

  const rawPerms = actor.roleData.permissions;
  const perms = Array.isArray(rawPerms)
    ? rawPerms.filter((p): p is string => typeof p === "string")
    : [];
  if (!perms.includes(PERMISSIONS.inventoryTransfer)) {
    return { ok: false, reason: "inventory_transfer_forbidden" };
  }
  return { ok: true };
}

/**
 * Validates that a `transferReceipts/{receiptDocId}` document matches its
 * source `stockTransfers/{transferId}` and is not a duplicate receipt.
 */
export function validateTransferReceiptAgainstSource(options: {
  readonly receiptDocId: string;
  readonly fromBranchId: string;
  readonly toBranchId: string;
  readonly lines: readonly ValidatedTransferReceiptLine[];
  readonly transferExists: boolean;
  readonly transferData: Record<string, unknown> | undefined;
  readonly receiptLockExists: boolean;
  readonly receiptLockData: Record<string, unknown> | undefined;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!options.transferExists || !options.transferData) {
    return { ok: false, reason: "transfer_not_found" };
  }

  if (
    options.transferData.fromBranchId !== options.fromBranchId ||
    options.transferData.toBranchId !== options.toBranchId
  ) {
    return { ok: false, reason: "transfer_branches_mismatch" };
  }

  if (
    options.receiptLockExists &&
    options.receiptLockData?.receiptId !== options.receiptDocId
  ) {
    return { ok: false, reason: "transfer_already_received" };
  }

  const rawSourceLines = Array.isArray(options.transferData.lines)
    ? options.transferData.lines
    : [];
  const sourceLineByProduct = new Map<
    string,
    {
      readonly lineNo: number;
      readonly quantityMilli: number;
      readonly unitCost: number;
    }
  >();
  for (const raw of rawSourceLines) {
    if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
      continue;
    }
    const line = raw as Record<string, unknown>;
    if (
      typeof line.productId === "string" &&
      typeof line.lineNo === "number" &&
      Number.isSafeInteger(line.lineNo) &&
      typeof line.quantityMilli === "number" &&
      Number.isSafeInteger(line.quantityMilli) &&
      typeof line.unitCost === "number" &&
      Number.isSafeInteger(line.unitCost)
    ) {
      sourceLineByProduct.set(line.productId, {
        lineNo: line.lineNo,
        quantityMilli: line.quantityMilli,
        unitCost: line.unitCost,
      });
    }
  }

  if (options.lines.length !== sourceLineByProduct.size) {
    return { ok: false, reason: "transfer_receipt_lines_mismatch" };
  }

  for (const line of options.lines) {
    const expected = sourceLineByProduct.get(line.productId);
    if (
      expected === undefined ||
      expected.quantityMilli !== line.sentQuantityMilli
    ) {
      return { ok: false, reason: "transfer_receipt_lines_mismatch" };
    }
    if (expected.lineNo !== line.lineNo) {
      return { ok: false, reason: "transfer_receipt_line_no_mismatch" };
    }
    if (expected.unitCost !== line.unitCost) {
      return { ok: false, reason: "transfer_receipt_unit_cost_mismatch" };
    }
    if (line.quantityMilli > expected.quantityMilli) {
      return { ok: false, reason: "received_exceeds_sent" };
    }
  }

  return { ok: true };
}

export interface CompanyBranchDirectoryEntry {
  readonly id: string;
  readonly name: string;
  readonly code: string;
  readonly kind: string;
  readonly isActive: boolean;
  readonly revision: number;
  readonly createdAtMs: number;
  readonly updatedAtMs: number;
}

export type BranchDirectoryCallerValidation =
  | { readonly ok: true }
  | {
      readonly ok: false;
      readonly code: "unauthenticated" | "not-found" | "permission-denied";
      readonly message: string;
    };

/**
 * Pure authorization check for `listCompanyBranches` callable (`TAS2-41`).
 */
export function validateBranchDirectoryCaller(options: {
  readonly companyExists: boolean;
  readonly companyData?: Record<string, unknown>;
  readonly role: string;
  readonly deviceExists?: boolean;
  readonly deviceData?: Record<string, unknown>;
  readonly memberExists?: boolean;
  readonly memberData?: Record<string, unknown>;
}): BranchDirectoryCallerValidation {
  if (!options.companyExists || !options.companyData) {
    return {
      ok: false,
      code: "not-found",
      message: "Company does not exist.",
    };
  }
  if (options.companyData.status !== "active") {
    return {
      ok: false,
      code: "permission-denied",
      message: "Company is not active.",
    };
  }
  if (options.role === "device") {
    if (!options.deviceExists || !options.deviceData) {
      return {
        ok: false,
        code: "permission-denied",
        message: "Device not registered.",
      };
    }
    if (
      options.deviceData.status !== "active" ||
      options.deviceData.immediateLockout === true
    ) {
      return {
        ok: false,
        code: "permission-denied",
        message: "Device is not active.",
      };
    }
    return { ok: true };
  }
  if (!options.memberExists || !options.memberData) {
    return {
      ok: false,
      code: "permission-denied",
      message: "Member not found.",
    };
  }
  if (
    options.memberData.status !== "active" ||
    (options.memberData.deletedAt !== null &&
      options.memberData.deletedAt !== undefined)
  ) {
    return {
      ok: false,
      code: "permission-denied",
      message: "Member is not active.",
    };
  }
  return { ok: true };
}

/**
 * Normalizes and sorts non-deleted Firestore branch documents into a clean
 * directory list returned by `listCompanyBranches` (`TAS2-41`).
 */
export function buildCompanyBranchDirectory(
  docs: ReadonlyArray<{
    readonly id: string;
    readonly data: Record<string, unknown>;
  }>,
  toMillis: (raw: unknown) => number
): CompanyBranchDirectoryEntry[] {
  const branches: CompanyBranchDirectoryEntry[] = [];
  for (const doc of docs) {
    const d = doc.data;
    if (d.deletedAt !== null && d.deletedAt !== undefined) continue;
    branches.push({
      id: doc.id,
      name: typeof d.name === "string" ? d.name : doc.id,
      code: typeof d.code === "string" ? d.code : "",
      kind: typeof d.kind === "string" ? d.kind : "store",
      isActive: d.isActive !== false,
      revision:
        typeof d.revision === "number" && Number.isSafeInteger(d.revision)
          ? d.revision
          : 1,
      createdAtMs: toMillis(d.createdAt),
      updatedAtMs: toMillis(d.updatedAt),
    });
  }
  branches.sort((a, b) => a.name.localeCompare(b.name));
  return branches;
}
