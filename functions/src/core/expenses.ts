import { z } from "zod";
import { PERMISSIONS } from "./permissions";
import { PosActorSnapshot } from "./sales";
import { validateCashMovementTarget } from "./shifts";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().refine(isValidUlid, "invalid_ulid");
const nonNegInt = z.number().int().nonnegative().safe();
const signedInt = z.number().int().safe();

/**
 * Canonical `expenses/{id}` immutable expense / void document payload
 * (`TAS2-40`, `docs/database/tashil-erp.dbml`).
 *
 * Sign convention (`tashil-erp.dbml`):
 * - Regular expense (`voidOfId == null`): `amount > 0` integer piastres.
 * - Immutable void (`voidOfId != null`): `amount < 0` integer piastres
 *   (`amount === -original.amount`).
 */
export const ExpensePayloadSchema = z.object({
  id: ulidSchema.optional(),
  expenseNo: z.string().trim().min(1).max(64).optional(),
  branchId: ulidSchema,
  deviceId: ulidSchema.optional(),
  deviceSeq: nonNegInt.optional(),
  deviceTime: signedInt.optional(),
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  cashierName: z.string().trim().min(1).max(160).optional(),
  categoryId: ulidSchema,
  categoryName: z.string().trim().min(1).max(160).optional(),
  source: z.enum(["drawer", "safe"]),
  shiftId: ulidSchema.nullable().optional(),
  amount: signedInt,
  note: z.string().max(1000).nullable().optional(),
  voidOfId: ulidSchema.nullable().optional(),
});

export type ExpenseSource = "drawer" | "safe";

export type ExpensePayloadValidation =
  | {
      readonly ok: true;
      readonly createdBy: string;
      readonly branchId: string;
      readonly categoryId: string;
      readonly source: ExpenseSource;
      readonly shiftId: string | null;
      readonly amount: number;
      readonly voidOfId: string | null;
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Validates schema & domain invariants of an `expenses/{id}` document pushed
 * via `syncPush` (`TAS2-40`).
 */
export function validateExpensePayload(
  payload: Record<string, unknown>,
  options?: { readonly docId?: string }
): ExpensePayloadValidation {
  const parsed = ExpensePayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_expense_payload" };
  }

  const data = parsed.data;
  const shiftId = data.shiftId ?? null;
  const voidOfId = data.voidOfId ?? null;

  if (voidOfId === null) {
    if (data.amount <= 0) {
      return { ok: false, reason: "invalid_expense_amount" };
    }
  } else {
    if (options?.docId && voidOfId === options.docId) {
      return { ok: false, reason: "expense_self_void" };
    }
    if (data.amount >= 0) {
      return { ok: false, reason: "invalid_expense_void_amount" };
    }
  }

  if (data.source === "drawer" && shiftId === null) {
    return { ok: false, reason: "expense_shift_required" };
  }
  if (data.source === "safe" && shiftId !== null) {
    return { ok: false, reason: "expense_shift_not_allowed" };
  }

  return {
    ok: true,
    createdBy: data.createdBy,
    branchId: data.branchId,
    categoryId: data.categoryId,
    source: data.source,
    shiftId,
    amount: data.amount,
    voidOfId,
  };
}

/**
 * Authorizes an actor recording or voiding an expense (`expenses.create` +
 * `expenses` module enabled + active member in branch).
 */
export function authorizeExpenseActor(options: {
  readonly actor: PosActorSnapshot;
  readonly branchId: string;
  readonly enabledModules: readonly string[];
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!options.enabledModules.includes("expenses")) {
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
  if (!perms.includes(PERMISSIONS.expensesCreate)) {
    return { ok: false, reason: "expenses_create_forbidden" };
  }
  return { ok: true };
}

/**
 * Validates that a drawer expense targets an existing, still-open shift on the
 * same `branchId` and `deviceId`.
 */
export function validateExpenseDrawerShiftTarget(options: {
  readonly shiftExists: boolean;
  readonly shiftData: Record<string, unknown> | undefined;
  readonly shiftCloseExists: boolean;
  readonly branchId: string;
  readonly deviceId: string;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  return validateCashMovementTarget(options);
}

/**
 * Verifies an immutable reversal expense (`voidOfId != null`) against the
 * target `expenses/{voidOfId}` document and its atomic uniqueness lock
 * `expenseVoidLocks/{voidOfId}` inside the `syncPush` transaction (`TAS2-40`).
 */
export function validateExpenseVoidTarget(options: {
  readonly targetExists: boolean;
  readonly targetData: Record<string, unknown> | undefined;
  readonly voidLockExists: boolean;
  readonly voidLockData: Record<string, unknown> | undefined;
  readonly voidDocId: string;
  readonly branchId: string;
  readonly deviceId: string;
  readonly categoryId: string;
  readonly amount: number;
  readonly source: ExpenseSource;
  readonly shiftId: string | null;
  readonly targetShiftCloseExists: boolean;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!options.targetExists || !options.targetData) {
    return { ok: false, reason: "expense_not_found" };
  }

  const target = options.targetData;
  if (target.branchId !== options.branchId) {
    return { ok: false, reason: "expense_branch_mismatch" };
  }

  if (typeof target.voidOfId === "string" && target.voidOfId.trim().length > 0) {
    return { ok: false, reason: "cannot_void_reversal" };
  }

  if (
    options.voidLockExists &&
    options.voidLockData?.voidId !== options.voidDocId
  ) {
    return { ok: false, reason: "expense_already_voided" };
  }

  if (target.categoryId !== options.categoryId) {
    return { ok: false, reason: "expense_void_category_mismatch" };
  }

  if (
    typeof target.amount !== "number" ||
    !Number.isSafeInteger(target.amount) ||
    target.amount <= 0 ||
    options.amount !== -target.amount
  ) {
    return { ok: false, reason: "expense_void_amount_mismatch" };
  }

  const targetSource = target.source === "drawer" ? "drawer" : "safe";
  const targetShiftId =
    typeof target.shiftId === "string" && target.shiftId.length > 0
      ? target.shiftId
      : null;

  if (targetSource === "safe") {
    if (options.source !== "safe" || options.shiftId !== null) {
      return { ok: false, reason: "expense_void_source_mismatch" };
    }
    return { ok: true };
  }

  // Target was a drawer expense:
  // - If reversed from drawer, it must reference the exact same still-open shift
  //   (open-shift check runs via `validateExpenseDrawerShiftTarget`).
  // - If reversed from safe, allowed only when the original shift is closed or
  //   belonged to a different device (so an active drawer on this device stays
  //   reconciled and a new shift never goes negative).
  if (options.source === "drawer") {
    if (options.shiftId !== targetShiftId) {
      return { ok: false, reason: "expense_void_shift_mismatch" };
    }
    return { ok: true };
  }

  const sameDevice =
    typeof target.deviceId === "string" && target.deviceId === options.deviceId;
  if (sameDevice && !options.targetShiftCloseExists) {
    return { ok: false, reason: "expense_void_drawer_shift_still_open" };
  }

  return { ok: true };
}
