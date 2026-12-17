/**
 * Pure validation for offline device `auditLogs` documents pushed via
 * `syncPush` (`TAS2-36`, `TAS2-112`, `sensitive_audit_logs` -> `companies/{cid}/auditLogs`).
 */

export const AUDIT_LOG_DOC_TYPE = "audit_log" as const;

const BUSINESS_DAY_REGEX = /^\d{8}$/;

export interface ValidatedAuditLogPayload {
  readonly action: string;
  readonly permission: string;
  readonly actorMemberId: string;
  readonly actorName: string;
  readonly createdBy: string;
  readonly businessDay: string;
  readonly approvedByMemberId: string | null;
  readonly approvedByName: string | null;
  readonly entityType: string | null;
  readonly entityId: string | null;
}

export type AuditLogValidationResult =
  | { readonly ok: true; readonly data: ValidatedAuditLogPayload }
  | { readonly ok: false; readonly reason: string };

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function readRequiredString(
  payload: Record<string, unknown>,
  field: string,
  maxLen: number
): string | null {
  const raw = payload[field];
  if (typeof raw !== "string") return null;
  const trimmed = raw.trim();
  if (trimmed.length === 0 || trimmed.length > maxLen) return null;
  return trimmed;
}

function readOptionalNullableString(
  payload: Record<string, unknown>,
  field: string,
  maxLen: number
): { ok: true; value: string | null } | { ok: false } {
  const raw = payload[field];
  if (raw === undefined || raw === null) {
    return { ok: true, value: null };
  }
  if (typeof raw !== "string") {
    return { ok: false };
  }
  const trimmed = raw.trim();
  if (trimmed.length > maxLen) {
    return { ok: false };
  }
  return { ok: true, value: trimmed.length > 0 ? trimmed : null };
}

/**
 * Validates an incoming `auditLogs` document payload and optional `docType`
 * pushed from a POS device (`DriftSensitiveAuditRepository` / `ShiftService`).
 */
export function validateAuditLogDocumentPayload(
  payload: Record<string, unknown>,
  docType?: string
): AuditLogValidationResult {
  if (docType !== undefined && docType !== AUDIT_LOG_DOC_TYPE) {
    return { ok: false, reason: "invalid_audit_log_doc_type" };
  }

  const action = readRequiredString(payload, "action", 120);
  if (action === null) {
    return { ok: false, reason: "missing_audit_action" };
  }

  const permission = readRequiredString(payload, "permission", 120);
  if (permission === null) {
    return { ok: false, reason: "missing_audit_permission" };
  }

  const actorMemberId = readRequiredString(payload, "actorMemberId", 64);
  if (actorMemberId === null) {
    return { ok: false, reason: "missing_audit_actor_member_id" };
  }

  const actorName = readRequiredString(payload, "actorName", 120);
  if (actorName === null) {
    return { ok: false, reason: "missing_audit_actor_name" };
  }

  const createdBy = readRequiredString(payload, "createdBy", 64);
  if (createdBy === null) {
    return { ok: false, reason: "missing_audit_created_by" };
  }
  if (createdBy !== actorMemberId) {
    return { ok: false, reason: "audit_created_by_mismatch" };
  }

  const businessDay = readRequiredString(payload, "businessDay", 8);
  if (businessDay === null || !BUSINESS_DAY_REGEX.test(businessDay)) {
    return { ok: false, reason: "invalid_audit_business_day" };
  }

  const approvedByMemberId = readOptionalNullableString(
    payload,
    "approvedByMemberId",
    64
  );
  if (!approvedByMemberId.ok) {
    return { ok: false, reason: "invalid_audit_approved_by_member_id" };
  }

  const approvedByName = readOptionalNullableString(
    payload,
    "approvedByName",
    120
  );
  if (!approvedByName.ok) {
    return { ok: false, reason: "invalid_audit_approved_by_name" };
  }

  const entityType = readOptionalNullableString(payload, "entityType", 80);
  if (!entityType.ok) {
    return { ok: false, reason: "invalid_audit_entity_type" };
  }

  const entityId = readOptionalNullableString(payload, "entityId", 128);
  if (!entityId.ok) {
    return { ok: false, reason: "invalid_audit_entity_id" };
  }

  const details = payload.details;
  if (details !== undefined && details !== null && !isPlainObject(details)) {
    return { ok: false, reason: "invalid_audit_details" };
  }

  return {
    ok: true,
    data: {
      action,
      permission,
      actorMemberId,
      actorName,
      createdBy,
      businessDay,
      approvedByMemberId: approvedByMemberId.value,
      approvedByName: approvedByName.value,
      entityType: entityType.value,
      entityId: entityId.value,
    },
  };
}
