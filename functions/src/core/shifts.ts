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

/** Maximum forward clock tolerance vs server time for approval timestamps (5 minutes). */
export const MAX_SERVER_APPROVAL_FUTURE_SKEW_MS = 5 * 60 * 1000;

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
  cashVoucherReceipts: nonNegInt.default(0),
  cashVoucherPayments: nonNegInt.default(0),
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
    data.cashExpenses +
    data.cashVoucherReceipts -
    data.cashVoucherPayments;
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
 * Computes the hex HMAC-SHA256 signature for a cash-movement Manager PIN
 * Override proof using the server-only 32-byte PIN-derived approval key
 * (`approvalKeyB64`, derived from the manager's PIN + separate `approvalSalt`
 * and NEVER synced to devices).
 *
 * Replay and substitution prevention is enforced cryptographically by binding
 * `branchId`, `deviceId`, `shiftId`, `movementId`, `type`, `amount`,
 * `actorId`, `approverId`, and `auditLogId` into the signed message (paired
 * with Firestore `tx.create` immutability on `cashMovements/{movementId}`).
 */
export function computeCashMovementApprovalSignature(options: {
  readonly approvalKeyB64: string;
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
  const keyBytes = Buffer.from(options.approvalKeyB64, "base64");
  const message = buildCashMovementApprovalSigningMessage(options);
  return crypto
    .createHmac("sha256", keyBytes)
    .update(Buffer.from(message, "utf8"))
    .digest("hex");
}

/**
 * Authorizes a `cashMovements` (`cash_in` or `cash_out`) actor or verifies a
 * Manager PIN Override proof signed with the approver's server-only
 * PIN-derived `approvalKeyB64` (`companies/{cid}/memberApprovalSecrets/{id}`,
 * `shifts.cash_in` / `shifts.cash_out`, `TAS2-44`).
 *
 * Security notes:
 * - Server NEVER trusts a bare client-sent `approvedBy` and NEVER uses the
 *   device-synced `pinHash` as the HMAC key. Only someone who entered the
 *   manager's plaintext PIN on-device can derive `approvalKeyB64` from the
 *   public `pinApprovalParams` salt.
 * - Replay/substitution protection comes from binding `movementId` +
 *   `auditLogId` + `shiftId` + `amount` + `type` into the HMAC signature
 *   combined with immutable `tx.create`. The `approvedAtMs`/`expiresAtMs`
 *   comparison against `deviceTimeMs` is a client-clock sanity check only
 *   (since the offline client supplies all three timestamps).
 * - Cross-checking `companies/{cid}/auditLogs/{auditLogId}` (including
 *   `amount`, `type`, and `shiftId`) is defense-in-depth audit-trail
 *   consistency so the audit log cannot disagree with the movement.
 */
export function authorizeCashMovementActor(options: {
  readonly actor: PosActorSnapshot;
  readonly approver: PosActorSnapshot | null;
  readonly approverApprovalKeyB64: string | null;
  readonly branchId: string;
  readonly deviceId: string;
  readonly docId: string;
  readonly shiftId: string;
  readonly createdBy: string;
  readonly approvedBy: string | null;
  readonly type: "cash_in" | "cash_out";
  readonly amount: number;
  readonly deviceTimeMs: number;
  readonly serverNowMs: number;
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
    if (
      approverCheck.reason === "actor_inactive" ||
      approverCheck.reason === "actor_not_found"
    ) {
      return { ok: false, reason: "approver_inactive" };
    }
    if (approverCheck.reason === "actor_branch_forbidden") {
      return { ok: false, reason: "approver_branch_forbidden" };
    }
    return { ok: false, reason: deniedCode };
  }

  // Verify approver has a server-only PIN-derived approval key (NEVER synced
  // to devices; distinct from offline `pinHash`).
  const approvalKeyB64 =
    typeof options.approverApprovalKeyB64 === "string"
      ? options.approverApprovalKeyB64.trim()
      : "";
  if (
    approvalKeyB64.length === 0 ||
    Buffer.from(approvalKeyB64, "base64").length !== 32
  ) {
    return { ok: false, reason: "approver_pin_not_configured" };
  }

  // Server-time guard: reject approvals dated in the future relative to
  // serverNowMs (beyond 5-minute clock-skew tolerance). Offline POS queues may
  // legitimately sync hours later so we do NOT reject past offline approvals by
  // wall-clock expiry; replay & substitution are prevented cryptographically by
  // binding movementId + auditLogId + shiftId + amount + type into the
  // server-only HMAC signature + immutable Firestore tx.create.
  if (
    proof.approvedAtMs >
    options.serverNowMs + MAX_SERVER_APPROVAL_FUTURE_SKEW_MS
  ) {
    return { ok: false, reason: "approval_proof_future_dated" };
  }

  // Client-clock sanity check on approval commit window.
  const ttlMs = proof.expiresAtMs - proof.approvedAtMs;
  if (
    ttlMs <= 0 ||
    ttlMs > MAX_MANAGER_APPROVAL_TTL_MS ||
    options.deviceTimeMs > proof.expiresAtMs ||
    options.deviceTimeMs < proof.approvedAtMs - MANAGER_APPROVAL_CLOCK_SLACK_MS
  ) {
    return { ok: false, reason: "approval_proof_expired" };
  }

  // Verify constant-time HMAC-SHA256 signature using the server-only key.
  const expectedSig = computeCashMovementApprovalSignature({
    approvalKeyB64,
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

  // Defense-in-depth audit-trail consistency check so the audit log cannot
  // disagree with the movement's actor, approver, amount, or type.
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

  const auditDetails =
    audit.details && typeof audit.details === "object" && !Array.isArray(audit.details)
      ? (audit.details as Record<string, unknown>)
      : null;
  const auditAmount = auditDetails?.amount ?? audit.amount;
  const auditType = auditDetails?.type ?? audit.type;
  const auditShiftId = auditDetails?.shiftId ?? audit.shiftId;
  if (
    (auditAmount !== undefined && auditAmount !== options.amount) ||
    (auditType !== undefined && auditType !== options.type) ||
    (auditShiftId !== undefined && auditShiftId !== options.shiftId)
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
