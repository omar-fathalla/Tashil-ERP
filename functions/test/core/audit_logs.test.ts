import { describe, expect, it } from "vitest";
import {
  AUDIT_LOG_DOC_TYPE,
  validateAuditLogDocumentPayload,
} from "../../src/core/auditLogs";

describe("validateAuditLogDocumentPayload (TAS2-112)", () => {
  const validPayload = (): Record<string, unknown> => ({
    id: "01J0000000AVD1T00000000001",
    branchId: "01J0000000BRANCH0000000001",
    deviceId: "01J0000000DEV1CE0000000001",
    deviceSeq: 1,
    deviceTime: "2026-12-17T10:00:00.000Z",
    businessDay: "20261217",
    createdBy: "01J0000000MEMBER0000000002",
    action: "pos.discount_override",
    permission: "pos.discount",
    actorMemberId: "01J0000000MEMBER0000000002",
    actorName: "كريم الكاشير",
    approvedByMemberId: "01J0000000MEMBER0000000001",
    approvedByName: "محمد المالك",
    entityType: "sale",
    entityId: "01J0000000SA1E000000000001",
    details: { discountBp: 1500 },
    hashVersion: 1,
  });

  it("accepts valid audit_log payloads (with and without optional fields)", () => {
    const res = validateAuditLogDocumentPayload(
      validPayload(),
      AUDIT_LOG_DOC_TYPE
    );
    expect(res.ok).toBe(true);
    if (res.ok) {
      expect(res.data.action).toBe("pos.discount_override");
      expect(res.data.approvedByMemberId).toBe("01J0000000MEMBER0000000001");
      expect(res.data.entityType).toBe("sale");
    }

    const minimal = validPayload();
    minimal.approvedByMemberId = null;
    minimal.approvedByName = "";
    minimal.entityType = undefined;
    minimal.entityId = null;
    minimal.details = null;
    const resMin = validateAuditLogDocumentPayload(minimal);
    expect(resMin.ok).toBe(true);
    if (resMin.ok) {
      expect(resMin.data.approvedByMemberId).toBeNull();
      expect(resMin.data.approvedByName).toBeNull();
      expect(resMin.data.entityType).toBeNull();
      expect(resMin.data.entityId).toBeNull();
    }
  });

  it("rejects wrong docType and every invalid or missing required/optional field", () => {
    expect(validateAuditLogDocumentPayload(validPayload(), "sale")).toEqual({
      ok: false,
      reason: "invalid_audit_log_doc_type",
    });

    const cases: Array<[Record<string, unknown>, string]> = [
      [{ ...validPayload(), action: "" }, "missing_audit_action"],
      [{ ...validPayload(), action: 123 }, "missing_audit_action"],
      [{ ...validPayload(), permission: "   " }, "missing_audit_permission"],
      [
        { ...validPayload(), actorMemberId: "" },
        "missing_audit_actor_member_id",
      ],
      [{ ...validPayload(), actorName: null }, "missing_audit_actor_name"],
      [{ ...validPayload(), createdBy: "" }, "missing_audit_created_by"],
      [
        { ...validPayload(), createdBy: "other_member" },
        "audit_created_by_mismatch",
      ],
      [
        { ...validPayload(), businessDay: "2026-12-17" },
        "invalid_audit_business_day",
      ],
      [
        { ...validPayload(), approvedByMemberId: 42 },
        "invalid_audit_approved_by_member_id",
      ],
      [
        { ...validPayload(), approvedByMemberId: "x".repeat(65) },
        "invalid_audit_approved_by_member_id",
      ],
      [
        { ...validPayload(), approvedByName: 99 },
        "invalid_audit_approved_by_name",
      ],
      [{ ...validPayload(), entityType: [] }, "invalid_audit_entity_type"],
      [{ ...validPayload(), entityId: true }, "invalid_audit_entity_id"],
      [{ ...validPayload(), details: ["not-obj"] }, "invalid_audit_details"],
    ];

    for (const [payload, expectedReason] of cases) {
      expect(
        validateAuditLogDocumentPayload(payload, AUDIT_LOG_DOC_TYPE)
      ).toEqual({
        ok: false,
        reason: expectedReason,
      });
    }
  });
});
