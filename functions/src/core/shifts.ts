import { z } from "zod";
import { PERMISSIONS } from "./permissions";
import { PosActorSnapshot } from "./sales";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().refine(isValidUlid, "invalid_ulid");
const nonNegInt = z.number().int().nonnegative().safe();
const signedInt = z.number().int().safe();

/** Standard Egyptian banknotes in piastres (matches `kEgyptianBanknotesPiastres`). */
const ALLOWED_EGYPTIAN_BANKNOTE_KEYS = new Set<string>([
  "20000",
  "10000",
  "5000",
  "2000",
  "1000",
  "500",
  "100",
]);

/**
 * Canonical `shifts/{shiftId}` open document payload (`TAS2-35`,
 * `core-schema §1.7`).
 */
export const ShiftPayloadSchema = z.object({
  id: ulidSchema.optional(),
  branchId: ulidSchema,
  deviceId: ulidSchema.optional(),
  deviceSeq: nonNegInt.optional(),
  deviceTime: signedInt.optional(),
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  cashierName: z.string().trim().min(1).max(160),
  openingCash: nonNegInt,
  notes: z.string().max(1000).nullable().optional(),
});

/**
 * Canonical `shiftCloses/{shiftId}` close & drawer-count document payload
 * (`TAS2-35`, `core-schema §1.7`).
 */
export const ShiftClosePayloadSchema = z.object({
  id: ulidSchema.optional(),
  shiftId: ulidSchema,
  branchId: ulidSchema,
  deviceId: ulidSchema.optional(),
  deviceSeq: nonNegInt.optional(),
  deviceTime: signedInt.optional(),
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  openingCash: nonNegInt,
  cashSalesNet: nonNegInt,
  cashRefunds: nonNegInt,
  cashIn: nonNegInt,
  cashOut: nonNegInt,
  cashExpenses: nonNegInt,
  expectedCash: signedInt,
  countedCash: nonNegInt,
  difference: signedInt,
  denominations: z.record(z.string(), nonNegInt).nullable().optional(),
  notes: z.string().max(1000).nullable().optional(),
});

export type ShiftDocumentCollection = "shifts" | "shiftCloses";

export function isShiftDocumentCollection(
  collection: string
): collection is ShiftDocumentCollection {
  return collection === "shifts" || collection === "shiftCloses";
}

export type ShiftPayloadValidation =
  | {
      readonly ok: true;
      readonly collection: "shifts";
      readonly createdBy: string;
      readonly openingCash: number;
    }
  | {
      readonly ok: true;
      readonly collection: "shiftCloses";
      readonly createdBy: string;
      readonly shiftId: string;
      readonly openingCash: number;
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Validates the integer math and structure of a `shifts` or `shiftCloses`
 * document inside `syncPush` (`TAS2-35`).
 */
export function validateShiftDocumentPayload(
  collection: ShiftDocumentCollection,
  payload: Record<string, unknown>,
  options?: { readonly docId?: string }
): ShiftPayloadValidation {
  if (collection === "shifts") {
    const parsed = ShiftPayloadSchema.safeParse(payload);
    if (!parsed.success) {
      return { ok: false, reason: "invalid_shift_payload" };
    }
    return {
      ok: true,
      collection: "shifts",
      createdBy: parsed.data.createdBy,
      openingCash: parsed.data.openingCash,
    };
  }

  const parsed = ShiftClosePayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_shift_close_payload" };
  }
  const data = parsed.data;
  if (options?.docId && data.shiftId !== options.docId) {
    return { ok: false, reason: "shift_close_id_mismatch" };
  }

  const computedExpected =
    data.openingCash +
    data.cashSalesNet -
    data.cashRefunds +
    data.cashIn -
    data.cashOut -
    data.cashExpenses;
  if (data.expectedCash !== computedExpected) {
    return { ok: false, reason: "shift_expected_cash_mismatch" };
  }
  if (data.difference !== data.countedCash - data.expectedCash) {
    return { ok: false, reason: "shift_difference_mismatch" };
  }

  if (data.denominations && Object.keys(data.denominations).length > 0) {
    let denomSum = 0;
    for (const [key, count] of Object.entries(data.denominations)) {
      if (!ALLOWED_EGYPTIAN_BANKNOTE_KEYS.has(key)) {
        return { ok: false, reason: "invalid_shift_denominations" };
      }
      const denom = Number(key);
      denomSum += denom * count;
    }
    if (denomSum !== data.countedCash) {
      return { ok: false, reason: "shift_denominations_total_mismatch" };
    }
  }

  return {
    ok: true,
    collection: "shiftCloses",
    createdBy: data.createdBy,
    shiftId: data.shiftId,
    openingCash: data.openingCash,
  };
}

/**
 * Authorizes an actor opening or closing a cash-drawer shift (`shifts.open_close`).
 */
export function authorizeShiftActor(options: {
  readonly actor: PosActorSnapshot;
  readonly branchId: string;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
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
  if (!actor.roleExists || !actor.roleData) {
    return { ok: false, reason: "actor_role_missing" };
  }
  if (
    actor.roleData.deletedAt !== null &&
    actor.roleData.deletedAt !== undefined
  ) {
    return { ok: false, reason: "actor_role_missing" };
  }
  const rawPerms = actor.roleData.permissions;
  const perms = Array.isArray(rawPerms)
    ? rawPerms.filter((p): p is string => typeof p === "string")
    : [];
  if (!perms.includes(PERMISSIONS.shiftsOpenClose)) {
    return { ok: false, reason: "shifts_open_close_forbidden" };
  }
  return { ok: true };
}

/**
 * Validates that a `shiftCloses/{shiftId}` document matches its parent
 * `shifts/{shiftId}` document in `branchId`, `deviceId`, and `openingCash`.
 */
export function validateShiftCloseTarget(options: {
  readonly shiftExists: boolean;
  readonly shiftData: Record<string, unknown> | undefined;
  readonly branchId: string;
  readonly deviceId: string;
  readonly openingCash: number;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!options.shiftExists || !options.shiftData) {
    return { ok: false, reason: "target_shift_not_found" };
  }
  if (options.shiftData.branchId !== options.branchId) {
    return { ok: false, reason: "target_shift_branch_mismatch" };
  }
  if (
    typeof options.shiftData.deviceId === "string" &&
    options.shiftData.deviceId !== options.deviceId
  ) {
    return { ok: false, reason: "target_shift_device_mismatch" };
  }
  if (
    typeof options.shiftData.openingCash === "number" &&
    options.shiftData.openingCash !== options.openingCash
  ) {
    return { ok: false, reason: "shift_opening_cash_mismatch" };
  }
  return { ok: true };
}
