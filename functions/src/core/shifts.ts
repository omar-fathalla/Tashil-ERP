import * as crypto from "node:crypto";
import { z } from "zod";
import { PERMISSIONS } from "./permissions";
import { PosActorSnapshot } from "./sales";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().refine(isValidUlid, "invalid_ulid");
const nonNegInt = z.number().int().nonnegative().safe();
const signedInt = z.number().int().safe();
const sha256HexSchema = z.string().regex(/^[0-9a-f]{64}$/);

/** Maximum lifetime of a manager PIN override proof (5 minutes, matches Dart). */
export const MAX_MANAGER_APPROVAL_TTL_MS = 5 * 60 * 1000;

/** Backward clock tolerance between PIN check and commit (1 minute, matches Dart). */
export const MANAGER_APPROVAL_CLOCK_SLACK_MS = 60 * 1000;

/**
 * Cryptographic Manager PIN Override proof attached to `cashMovements/{id}`
 * (`TAS2-44` hardening).
 */
export const ManagerApprovalProofSchema = z.object({
  version: z.literal(1),
  approverId: ulidSchema,
  auditLogId: ulidSchema,
  approvedAtMs: z.number().int().positive().safe(),
  expiresAtMs: z.number().int().positive().safe(),
  signature: sha256HexSchema,
});

export type ManagerApprovalProof = z.infer<typeof ManagerApprovalProofSchema>;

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

/**
 * Canonical `cashMovements/{id}` manual drawer deposit/withdrawal payload
 * (`TAS2-44`, `tashil-erp.dbml`).
 */
export const CashMovementPayloadSchema = z.object({
  id: ulidSchema.optional(),
  shiftId: ulidSchema,
  branchId: ulidSchema,
  deviceId: ulidSchema.optional(),
  deviceSeq: nonNegInt.optional(),
  deviceTime: signedInt.optional(),
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  type: z.enum(["cash_in", "cash_out"]),
  amount: z.number().int().positive().safe(),
  reason: z.string().trim().min(1).max(500),
  approvedBy: ulidSchema.nullable().optional(),
  auditLogId: ulidSchema.nullable().optional(),
  approvalProof: ManagerApprovalProofSchema.nullable().optional(),
});

export type ShiftDocumentCollection = "shifts" | "shiftCloses" | "cashMovements";

export function isShiftDocumentCollection(
  collection: string
): collection is ShiftDocumentCollection {
  return (
    collection === "shifts" ||
    collection === "shiftCloses" ||
    collection === "cashMovements"
  );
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
  | {
      readonly ok: true;
      readonly collection: "cashMovements";
      readonly createdBy: string;
      readonly approvedBy: string | null;
      readonly approvalProof: ManagerApprovalProof | null;
      readonly shiftId: string;
      readonly type: "cash_in" | "cash_out";
      readonly amount: number;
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

  if (collection === "cashMovements") {
    const parsed = CashMovementPayloadSchema.safeParse(payload);
    if (!parsed.success) {
      return { ok: false, reason: "invalid_cash_movement_payload" };
    }
    return {
      ok: true,
      collection: "cashMovements",
      createdBy: parsed.data.createdBy,
      approvedBy: parsed.data.approvedBy ?? null,
      approvalProof: parsed.data.approvalProof ?? null,
      shiftId: parsed.data.shiftId,
      type: parsed.data.type,
      amount: parsed.data.amount,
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

function memberHasPermissionInBranch(
  member: PosActorSnapshot,
  branchId: string,
  permission: string
): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  if (!member.memberExists || !member.memberData) {
    return { ok: false, reason: "actor_not_found" };
  }
  if (
    member.memberData.status !== "active" ||
    (member.memberData.deletedAt !== null &&
      member.memberData.deletedAt !== undefined)
  ) {
    return { ok: false, reason: "actor_inactive" };
  }
  const branchIds = member.memberData.branchIds;
  if (Array.isArray(branchIds) && branchIds.length > 0) {
    const allowed = branchIds.filter((b): b is string => typeof b === "string");
    if (!allowed.includes(branchId)) {
      return { ok: false, reason: "actor_branch_forbidden" };
    }
  }
  const roleId = member.memberData.roleId;
  if (typeof roleId !== "string" || roleId.length === 0) {
    return { ok: false, reason: "actor_role_missing" };
  }
  if (roleId === "owner") return { ok: true };
  if (
    !member.roleExists ||
    !member.roleData ||
    (member.roleData.deletedAt !== null &&
      member.roleData.deletedAt !== undefined)
  ) {
    return { ok: false, reason: "actor_role_missing" };
  }
  const rawPerms = member.roleData.permissions;
  const perms = Array.isArray(rawPerms)
    ? rawPerms.filter((p): p is string => typeof p === "string")
    : [];
  if (!perms.includes(permission)) {
    return { ok: false, reason: "permission_denied" };
  }
  return { ok: true };
}

/**
 * Builds the domain-separated canonical signing string shared byte-for-byte
 * with Dart (`lib/core/auth/manager_approval_proof.dart`).
 */
export function buildCashMovementApprovalSigningMessage(options: {
  readonly branchId: string;
  readonly deviceId: string;
  readonly shiftId: string;
  readonly movementId: string;
  readonly type: "cash_in" | "cash_out";
  readonly amount: number;
  readonly actorId: string;
  readonly approverId: string;
  readonly auditLogId: string;
  readonly approvedAtMs: number;
  readonly expiresAtMs: number;
}): string {
  return [
    "tashil-approval-v1",
    options.branchId,
    options.deviceId,
    options.shiftId,
    options.movementId,
    options.type,
    String(options.amount),
    options.actorId,
    options.approverId,
    options.auditLogId,
    String(options.approvedAtMs),
    String(options.expiresAtMs),
  ].join("|");
}

/**
 * Computes the hex HMAC-SHA256 signature for a cash-movement manager PIN
 * override proof (`TAS2-44`).
 */
export function computeCashMovementApprovalSignature(options: {
  readonly approverPinHash: string;
  readonly branchId: string;
  readonly deviceId: string;
  readonly shiftId: string;
  readonly movementId: string;
  readonly type: "cash_in" | "cash_out";
  readonly amount: number;
  readonly actorId: string;
  readonly approverId: string;
  readonly auditLogId: string;
  readonly approvedAtMs: number;
  readonly expiresAtMs: number;
}): string {
  const message = buildCashMovementApprovalSigningMessage(options);
  return crypto
    .createHmac("sha256", Buffer.from(options.approverPinHash, "utf8"))
    .update(Buffer.from(message, "utf8"))
    .digest("hex");
}

/**
 * Authorizes a `cashMovements` (`cash_in` or `cash_out`) actor or verifies
 * cryptographic Manager PIN Override proof + accompanying server `auditLogs`
 * record (`shifts.cash_in` / `shifts.cash_out`, `TAS2-44`).
 *
 * Server NEVER trusts a bare client-sent `approvedBy`: when the actor lacks
 * direct permission, the movement MUST carry a valid short-lived
 * `approvalProof` signed with the approver's stored `pinHash` AND a matching
 * `companies/{cid}/auditLogs/{auditLogId}` record.
 */
export function authorizeCashMovementActor(options: {
  readonly actor: PosActorSnapshot;
  readonly approver: PosActorSnapshot | null;
  readonly branchId: string;
  readonly deviceId: string;
  readonly docId: string;
  readonly shiftId: string;
  readonly createdBy: string;
  readonly approvedBy: string | null;
  readonly type: "cash_in" | "cash_out";
  readonly amount: number;
  readonly deviceTimeMs: number;
  readonly approvalProof: ManagerApprovalProof | null;
  readonly auditLogExists: boolean;
  readonly auditLogData: Record<string, unknown> | undefined;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  const permission =
    options.type === "cash_out"
      ? PERMISSIONS.shiftsCashOut
      : PERMISSIONS.shiftsCashIn;
  const expectedAction =
    options.type === "cash_out" ? "shift.cash_out" : "shift.cash_in";
  const deniedCode =
    options.type === "cash_out"
      ? "shifts_cash_out_forbidden"
      : "shifts_cash_in_forbidden";

  // Actor must always be active in branch.
  const actorCheck = memberHasPermissionInBranch(
    options.actor,
    options.branchId,
    permission
  );
  if (actorCheck.ok) return { ok: true };
  if (actorCheck.reason !== "permission_denied") {
    return actorCheck;
  }

  // Actor lacks direct permission -> require verified Manager PIN Override
  // proof (never trust a bare client-sent `approvedBy`).
  if (!options.approvedBy || !options.approver) {
    return { ok: false, reason: deniedCode };
  }
  if (!options.approvalProof) {
    return { ok: false, reason: "manager_approval_proof_required" };
  }
  const proof = options.approvalProof;
  if (proof.approverId !== options.approvedBy) {
    return { ok: false, reason: "approval_proof_approver_mismatch" };
  }

  // Verify approver is active, allowed in branch, and holds permission
  // (`roleId === "owner"` shortcut matches app-side rule identically).
  const approverCheck = memberHasPermissionInBranch(
    options.approver,
    options.branchId,
    permission
  );
  if (!approverCheck.ok) {
    if (approverCheck.reason === "actor_inactive" || approverCheck.reason === "actor_not_found") {
      return { ok: false, reason: "approver_inactive" };
    }
    if (approverCheck.reason === "actor_branch_forbidden") {
      return { ok: false, reason: "approver_branch_forbidden" };
    }
    return { ok: false, reason: deniedCode };
  }

  // Verify approver has a configured PBKDF2 PIN hash on the server.
  const storedPinHash =
    typeof options.approver.memberData?.pinHash === "string"
      ? options.approver.memberData.pinHash.trim()
      : "";
  if (storedPinHash.length === 0) {
    return { ok: false, reason: "approver_pin_not_configured" };
  }

  // Verify short-lived approval timing window against movement `deviceTimeMs`.
  const ttlMs = proof.expiresAtMs - proof.approvedAtMs;
  if (
    ttlMs <= 0 ||
    ttlMs > MAX_MANAGER_APPROVAL_TTL_MS ||
    options.deviceTimeMs > proof.expiresAtMs ||
    options.deviceTimeMs < proof.approvedAtMs - MANAGER_APPROVAL_CLOCK_SLACK_MS
  ) {
    return { ok: false, reason: "approval_proof_expired" };
  }

  // Verify constant-time HMAC-SHA256 signature bound to every movement field.
  const expectedSig = computeCashMovementApprovalSignature({
    approverPinHash: storedPinHash,
    branchId: options.branchId,
    deviceId: options.deviceId,
    shiftId: options.shiftId,
    movementId: options.docId,
    type: options.type,
    amount: options.amount,
    actorId: options.createdBy,
    approverId: options.approvedBy,
    auditLogId: proof.auditLogId,
    approvedAtMs: proof.approvedAtMs,
    expiresAtMs: proof.expiresAtMs,
  });
  const actualBuf = Buffer.from(proof.signature, "hex");
  const expectedBuf = Buffer.from(expectedSig, "hex");
  if (
    actualBuf.length !== expectedBuf.length ||
    !crypto.timingSafeEqual(actualBuf, expectedBuf)
  ) {
    return { ok: false, reason: "approval_proof_invalid" };
  }

  // Cross-check the synced PIN-verification audit record server-side.
  if (!options.auditLogExists || !options.auditLogData) {
    return { ok: false, reason: "approval_audit_record_missing" };
  }
  const audit = options.auditLogData;
  if (
    audit.action !== expectedAction ||
    audit.permission !== permission ||
    audit.actorMemberId !== options.createdBy ||
    audit.approvedByMemberId !== options.approvedBy ||
    audit.entityId !== options.docId ||
    audit.deviceId !== options.deviceId ||
    audit.branchId !== options.branchId
  ) {
    return { ok: false, reason: "approval_audit_record_mismatch" };
  }

  return { ok: true };
}

/**
 * Validates that a `cashMovements` doc targets an existing, still-open shift
 * on the same `branchId` and `deviceId` (`TAS2-44`).
 */
export function validateCashMovementTarget(options: {
  readonly shiftExists: boolean;
  readonly shiftData: Record<string, unknown> | undefined;
  readonly shiftCloseExists: boolean;
  readonly branchId: string;
  readonly deviceId: string;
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
  if (options.shiftCloseExists) {
    return { ok: false, reason: "target_shift_closed" };
  }
  return { ok: true };
}
