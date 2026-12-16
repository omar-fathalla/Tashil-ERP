import { z } from "zod";
import { PERMISSIONS } from "./permissions";
import { PosActorSnapshot } from "./sales";
import { validateCashMovementTarget } from "./shifts";
import { isValidUlid } from "./ulid";

/**
 * Reserved cash customer ULID (`core-schema §4.1`, `party_models.dart`).
 * Credit vouchers cannot target the anonymous cash customer.
 */
export const CASH_CUSTOMER_ID = "00000000000000000000000000";

const ulidSchema = z.string().refine(isValidUlid, "invalid_ulid");
const nonNegInt = z.number().int().nonnegative().safe();
const signedInt = z.number().int().safe();

/**
 * Canonical `vouchers/{id}` customer receipt / supplier payment payload
 * (`TAS2-46`, `tashil-erp.dbml`).
 */
export const VoucherPayloadSchema = z.object({
  id: ulidSchema.optional(),
  voucherNo: z.string().trim().min(1).max(64).optional(),
  branchId: ulidSchema.nullable().optional(),
  deviceId: ulidSchema.optional(),
  deviceSeq: nonNegInt.optional(),
  deviceTime: signedInt.optional(),
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  cashierName: z.string().trim().min(1).max(160).optional(),
  kind: z.enum(["receipt", "payment"]),
  customerId: ulidSchema.nullable().optional(),
  supplierId: ulidSchema.nullable().optional(),
  partyName: z.string().trim().min(1).max(200).optional(),
  amount: z.number().int().positive().safe(),
  method: z.enum(["cash", "card", "wallet", "bank"]),
  shiftId: ulidSchema.nullable().optional(),
  voidOfId: ulidSchema.nullable().optional(),
  reference: z.string().max(160).nullable().optional(),
  note: z.string().max(1000).nullable().optional(),
  balanceBefore: signedInt.nullable().optional(),
  balanceAfter: signedInt.nullable().optional(),
});

export type VoucherKind = "receipt" | "payment";
export type VoucherPaymentMethod = "cash" | "card" | "wallet" | "bank";

export type VoucherPayloadValidation =
  | {
      readonly ok: true;
      readonly createdBy: string;
      readonly kind: VoucherKind;
      readonly customerId: string | null;
      readonly supplierId: string | null;
      readonly amount: number;
      readonly method: VoucherPaymentMethod;
      readonly shiftId: string | null;
      readonly voidOfId: string | null;
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Validates the schema and domain invariants of a `vouchers/{id}` document
 * pushed via `syncPush` (`TAS2-46`).
 */
export function validateVoucherPayload(
  payload: Record<string, unknown>,
  options?: { readonly docId?: string }
): VoucherPayloadValidation {
  const parsed = VoucherPayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_voucher_payload" };
  }

  const data = parsed.data;
  const customerId = data.customerId ?? null;
  const supplierId = data.supplierId ?? null;
  const shiftId = data.shiftId ?? null;
  const voidOfId = data.voidOfId ?? null;

  if (data.kind === "receipt") {
    if (
      customerId === null ||
      customerId === CASH_CUSTOMER_ID ||
      supplierId !== null
    ) {
      return { ok: false, reason: "invalid_voucher_party" };
    }
  } else {
    if (supplierId === null || customerId !== null) {
      return { ok: false, reason: "invalid_voucher_party" };
    }
  }

  if (data.method === "cash" && shiftId === null) {
    return { ok: false, reason: "voucher_shift_required" };
  }

  if (voidOfId !== null && options?.docId && voidOfId === options.docId) {
    return { ok: false, reason: "voucher_self_void" };
  }

  return {
    ok: true,
    createdBy: data.createdBy,
    kind: data.kind,
    customerId,
    supplierId,
    amount: data.amount,
    method: data.method,
    shiftId,
    voidOfId,
  };
}

/**
 * Authorizes an actor committing or voiding a voucher (`credit.collect` +
 * `credit` module enabled + active member in branch).
 */
export function authorizeVoucherActor(options: {
  readonly actor: PosActorSnapshot;
  readonly branchId: string;
  readonly enabledModules: readonly string[];
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!options.enabledModules.includes("credit")) {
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
  if (!perms.includes(PERMISSIONS.creditCollect)) {
    return { ok: false, reason: "credit_collect_forbidden" };
  }
  return { ok: true };
}

/**
 * Validates that a cash voucher targets an existing, still-open shift on the
 * same `branchId` and `deviceId` (same invariants as `cashMovements`).
 */
export function validateVoucherCashShiftTarget(options: {
  readonly shiftExists: boolean;
  readonly shiftData: Record<string, unknown> | undefined;
  readonly shiftCloseExists: boolean;
  readonly branchId: string;
  readonly deviceId: string;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  return validateCashMovementTarget(options);
}

/**
 * Verifies a reversal voucher (`voidOfId != null`) against the target
 * `vouchers/{voidOfId}` document and its atomic uniqueness lock
 * `voucherVoidLocks/{voidOfId}` inside the `syncPush` transaction (`TAS2-46`).
 */
export function validateVoucherVoidTarget(options: {
  readonly targetExists: boolean;
  readonly targetData: Record<string, unknown> | undefined;
  readonly voidLockExists: boolean;
  readonly voidLockData: Record<string, unknown> | undefined;
  readonly voidDocId: string;
  readonly branchId: string;
  readonly kind: VoucherKind;
  readonly customerId: string | null;
  readonly supplierId: string | null;
  readonly amount: number;
  readonly method: VoucherPaymentMethod;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!options.targetExists || !options.targetData) {
    return { ok: false, reason: "voucher_not_found" };
  }

  const target = options.targetData;
  if (
    typeof target.branchId === "string" &&
    target.branchId.length > 0 &&
    target.branchId !== options.branchId
  ) {
    return { ok: false, reason: "voucher_branch_mismatch" };
  }

  if (typeof target.voidOfId === "string" && target.voidOfId.trim().length > 0) {
    return { ok: false, reason: "cannot_void_reversal" };
  }

  if (
    options.voidLockExists &&
    options.voidLockData?.voidId !== options.voidDocId
  ) {
    return { ok: false, reason: "voucher_already_voided" };
  }

  if (target.kind !== options.kind) {
    return { ok: false, reason: "voucher_void_kind_mismatch" };
  }

  const targetCustomerId =
    typeof target.customerId === "string" && target.customerId.length > 0
      ? target.customerId
      : null;
  const targetSupplierId =
    typeof target.supplierId === "string" && target.supplierId.length > 0
      ? target.supplierId
      : null;
  if (
    targetCustomerId !== options.customerId ||
    targetSupplierId !== options.supplierId
  ) {
    return { ok: false, reason: "voucher_void_party_mismatch" };
  }

  if (target.amount !== options.amount) {
    return { ok: false, reason: "voucher_void_amount_mismatch" };
  }

  if (target.method !== options.method) {
    return { ok: false, reason: "voucher_void_method_mismatch" };
  }

  return { ok: true };
}
