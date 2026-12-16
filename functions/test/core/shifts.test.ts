import { describe, expect, it } from "vitest";
import { SYSTEM_ROLES } from "../../src/core/permissions";
import {
  authorizeCashMovementActor,
  authorizeShiftActor,
  computeCashMovementApprovalSignature,
  isShiftDocumentCollection,
  MAX_MANAGER_APPROVAL_TTL_MS,
  validateCashMovementTarget,
  validateShiftCloseTarget,
  validateShiftDocumentPayload,
} from "../../src/core/shifts";

const BRANCH_ID = "01J0000000BRANCH0000000001";
const OTHER_BRANCH_ID = "01J0000000BRANCH0000000002";
const DEVICE_ID = "01J0000000DEV1CE0000000001";
const OTHER_DEVICE_ID = "01J0000000DEV1CE0000000002";
const SHIFT_ID = "01J0000000SH1FT00000000001";
const MOVEMENT_ID = "01J0000000CASHMV0000000001";
const AUDIT_LOG_ID = "01J0000000AUD1T00000000001";
const OWNER_ID = "01J0000000MEMBER0000000001";
const CASHIER_ID = "01J0000000MEMBER0000000002";
const STOREKEEPER_ID = "01J0000000MEMBER0000000003";
const MANAGER_ID = "01J0000000MEMBER0000000004";
const PIN_HASH = "pbkdf2-sha256$100000$c2FsdA==$aGFzaA==";
const NOW_MS = 1797415200000;

const cashierRole = SYSTEM_ROLES.find((r) => r.id === "cashier")!;
const managerRole = SYSTEM_ROLES.find((r) => r.id === "manager")!;
const storekeeperRole = SYSTEM_ROLES.find((r) => r.id === "storekeeper")!;

describe("Cash shifts & shiftCloses validation/authz (TAS2-35)", () => {
  it("recognizes shift collections", () => {
    expect(isShiftDocumentCollection("shifts")).toBe(true);
    expect(isShiftDocumentCollection("shiftCloses")).toBe(true);
    expect(isShiftDocumentCollection("cashMovements")).toBe(true);
    expect(isShiftDocumentCollection("sales")).toBe(false);
  });

  it("validates shifts open payload and rejects negative openingCash", () => {
    expect(
      validateShiftDocumentPayload("shifts", {
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        createdBy: CASHIER_ID,
        cashierName: "كريم الكاشير",
        openingCash: 50000,
      })
    ).toEqual({
      ok: true,
      collection: "shifts",
      createdBy: CASHIER_ID,
      openingCash: 50000,
    });

    expect(
      validateShiftDocumentPayload("shifts", {
        branchId: BRANCH_ID,
        createdBy: CASHIER_ID,
        cashierName: "كريم",
        openingCash: -100,
      })
    ).toEqual({ ok: false, reason: "invalid_shift_payload" });
  });

  it("validates shiftCloses math, id match, and banknote denominations", () => {
    const validClose = {
      shiftId: SHIFT_ID,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      createdBy: CASHIER_ID,
      openingCash: 50000,
      cashSalesNet: 35000,
      cashRefunds: 5000,
      cashIn: 0,
      cashOut: 0,
      cashExpenses: 0,
      expectedCash: 80000,
      countedCash: 75000,
      difference: -5000,
      denominations: {
        "20000": 2, // 400 EGP
        "10000": 3, // 300 EGP
        "5000": 1, // 50 EGP -> total 750 EGP (75000)
      },
    };

    expect(
      validateShiftDocumentPayload("shiftCloses", validClose, {
        docId: SHIFT_ID,
      })
    ).toEqual({
      ok: true,
      collection: "shiftCloses",
      createdBy: CASHIER_ID,
      shiftId: SHIFT_ID,
      openingCash: 50000,
    });

    expect(
      validateShiftDocumentPayload("shiftCloses", validClose, {
        docId: "01J0000000SH1FT00000000099",
      })
    ).toEqual({ ok: false, reason: "shift_close_id_mismatch" });

    expect(
      validateShiftDocumentPayload(
        "shiftCloses",
        { ...validClose, expectedCash: 99999 },
        { docId: SHIFT_ID }
      )
    ).toEqual({ ok: false, reason: "shift_expected_cash_mismatch" });

    expect(
      validateShiftDocumentPayload(
        "shiftCloses",
        { ...validClose, difference: 0 },
        { docId: SHIFT_ID }
      )
    ).toEqual({ ok: false, reason: "shift_difference_mismatch" });

    expect(
      validateShiftDocumentPayload(
        "shiftCloses",
        { ...validClose, denominations: { "20000": 1 } },
        { docId: SHIFT_ID }
      )
    ).toEqual({ ok: false, reason: "shift_denominations_total_mismatch" });

    expect(
      validateShiftDocumentPayload(
        "shiftCloses",
        { ...validClose, countedCash: 777, difference: -79223, denominations: { "777": 1 } },
        { docId: SHIFT_ID }
      )
    ).toEqual({ ok: false, reason: "invalid_shift_denominations" });
  });

  it("enforces shifts.open_close permission and target shift checks", () => {
    expect(
      authorizeShiftActor({
        branchId: BRANCH_ID,
        actor: {
          memberExists: true,
          memberData: {
            id: CASHIER_ID,
            status: "active",
            roleId: "cashier",
            branchIds: [BRANCH_ID],
          },
          roleExists: true,
          roleData: { permissions: [...cashierRole.permissions] },
        },
      })
    ).toEqual({ ok: true });

    expect(
      authorizeShiftActor({
        branchId: BRANCH_ID,
        actor: {
          memberExists: true,
          memberData: {
            id: STOREKEEPER_ID,
            status: "active",
            roleId: "storekeeper",
            branchIds: [BRANCH_ID],
          },
          roleExists: true,
          roleData: { permissions: [...storekeeperRole.permissions] },
        },
      })
    ).toEqual({ ok: false, reason: "shifts_open_close_forbidden" });

    const shiftDoc = {
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      openingCash: 50000,
    };
    expect(
      validateShiftCloseTarget({
        shiftExists: true,
        shiftData: shiftDoc,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        openingCash: 50000,
      })
    ).toEqual({ ok: true });

    expect(
      validateShiftCloseTarget({
        shiftExists: false,
        shiftData: undefined,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        openingCash: 50000,
      })
    ).toEqual({ ok: false, reason: "target_shift_not_found" });

    expect(
      validateShiftCloseTarget({
        shiftExists: true,
        shiftData: shiftDoc,
        branchId: OTHER_BRANCH_ID,
        deviceId: DEVICE_ID,
        openingCash: 50000,
      })
    ).toEqual({ ok: false, reason: "target_shift_branch_mismatch" });

    expect(
      validateShiftCloseTarget({
        shiftExists: true,
        shiftData: shiftDoc,
        branchId: BRANCH_ID,
        deviceId: OTHER_DEVICE_ID,
        openingCash: 50000,
      })
    ).toEqual({ ok: false, reason: "target_shift_device_mismatch" });

    expect(
      validateShiftCloseTarget({
        shiftExists: true,
        shiftData: shiftDoc,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        openingCash: 10000,
      })
    ).toEqual({ ok: false, reason: "shift_opening_cash_mismatch" });
  });

  it("validates cashMovements payload, enforces signed PIN approval proof + audit log, aligns owner role, and checks open shift target (TAS2-44)", () => {
    expect(
      validateShiftDocumentPayload("cashMovements", {
        shiftId: SHIFT_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        createdBy: CASHIER_ID,
        type: "cash_in",
        amount: 20000,
        reason: "فكة للدرج",
      })
    ).toEqual({
      ok: true,
      collection: "cashMovements",
      createdBy: CASHIER_ID,
      approvedBy: null,
      approvalProof: null,
      shiftId: SHIFT_ID,
      type: "cash_in",
      amount: 20000,
    });

    expect(
      validateShiftDocumentPayload("cashMovements", {
        shiftId: SHIFT_ID,
        branchId: BRANCH_ID,
        createdBy: CASHIER_ID,
        type: "cash_out",
        amount: 0,
        reason: "توريد",
      })
    ).toEqual({ ok: false, reason: "invalid_cash_movement_payload" });

    const cashierSnap = {
      memberExists: true,
      memberData: {
        id: CASHIER_ID,
        status: "active",
        roleId: "cashier",
        branchIds: [BRANCH_ID],
      },
      roleExists: true,
      roleData: { permissions: [...cashierRole.permissions] },
    };
    // Owner with missing role doc still passes via aligned `roleId === "owner"` shortcut.
    const ownerSnap = {
      memberExists: true,
      memberData: {
        id: OWNER_ID,
        status: "active",
        roleId: "owner",
        branchIds: [BRANCH_ID],
        pinHash: PIN_HASH,
      },
      roleExists: false,
      roleData: undefined,
    };
    const managerSnap = {
      memberExists: true,
      memberData: {
        id: MANAGER_ID,
        status: "active",
        roleId: "manager",
        branchIds: [BRANCH_ID],
        pinHash: PIN_HASH,
      },
      roleExists: true,
      roleData: { permissions: [...managerRole.permissions] },
    };

    const validSignature = computeCashMovementApprovalSignature({
      approverPinHash: PIN_HASH,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      shiftId: SHIFT_ID,
      movementId: MOVEMENT_ID,
      type: "cash_out",
      amount: 15000,
      actorId: CASHIER_ID,
      approverId: OWNER_ID,
      auditLogId: AUDIT_LOG_ID,
      approvedAtMs: NOW_MS,
      expiresAtMs: NOW_MS + MAX_MANAGER_APPROVAL_TTL_MS,
    });
    expect(validSignature).toBe(
      "a81fcdcf8cdde65d7f45c2a5eba8608a0cc9677fba6756d1832a01ec9faaa54d"
    );
    const validProof = {
      version: 1 as const,
      approverId: OWNER_ID,
      auditLogId: AUDIT_LOG_ID,
      approvedAtMs: NOW_MS,
      expiresAtMs: NOW_MS + MAX_MANAGER_APPROVAL_TTL_MS,
      signature: validSignature,
    };
    const validAuditLog = {
      action: "shift.cash_out",
      permission: "shifts.cash_out",
      actorMemberId: CASHIER_ID,
      approvedByMemberId: OWNER_ID,
      entityId: MOVEMENT_ID,
      deviceId: DEVICE_ID,
      branchId: BRANCH_ID,
    };

    const baseCashOut = {
      actor: cashierSnap,
      approver: ownerSnap,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      docId: MOVEMENT_ID,
      shiftId: SHIFT_ID,
      createdBy: CASHIER_ID,
      approvedBy: OWNER_ID,
      type: "cash_out" as const,
      amount: 15000,
      deviceTimeMs: NOW_MS,
      approvalProof: validProof,
      auditLogExists: true,
      auditLogData: validAuditLog,
    };

    // Cashier allowed cash_in directly, blocked cash_out without approver.
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        approver: null,
        approvedBy: null,
        approvalProof: null,
        auditLogExists: false,
        auditLogData: undefined,
        type: "cash_in",
      })
    ).toEqual({ ok: true });
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        approver: null,
        approvedBy: null,
        approvalProof: null,
        auditLogExists: false,
        auditLogData: undefined,
      })
    ).toEqual({ ok: false, reason: "shifts_cash_out_forbidden" });

    // Bare client-sent approvedBy without proof MUST be rejected.
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        approvalProof: null,
      })
    ).toEqual({ ok: false, reason: "manager_approval_proof_required" });

    // Tampered amount/signature MUST be rejected.
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        amount: 99000,
      })
    ).toEqual({ ok: false, reason: "approval_proof_invalid" });

    // Expired proof MUST be rejected.
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        deviceTimeMs: NOW_MS + MAX_MANAGER_APPROVAL_TTL_MS + 1,
      })
    ).toEqual({ ok: false, reason: "approval_proof_expired" });

    // Approver without stored pinHash MUST be rejected.
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        approver: {
          ...ownerSnap,
          memberData: { ...ownerSnap.memberData, pinHash: null },
        },
      })
    ).toEqual({ ok: false, reason: "approver_pin_not_configured" });

    // Inactive approver (even owner) MUST be rejected.
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        approver: {
          ...ownerSnap,
          memberData: { ...ownerSnap.memberData, status: "disabled" },
        },
      })
    ).toEqual({ ok: false, reason: "approver_inactive" });

    // Missing or mismatched server auditLogs record MUST be rejected.
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        auditLogExists: false,
        auditLogData: undefined,
      })
    ).toEqual({ ok: false, reason: "approval_audit_record_missing" });
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        auditLogData: { ...validAuditLog, entityId: "01J0000000CASHMV0000000099" },
      })
    ).toEqual({ ok: false, reason: "approval_audit_record_mismatch" });

    // Valid owner override (even without owner role doc) succeeds.
    expect(authorizeCashMovementActor(baseCashOut)).toEqual({ ok: true });

    // Valid manager override also succeeds.
    const managerSig = computeCashMovementApprovalSignature({
      approverPinHash: PIN_HASH,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      shiftId: SHIFT_ID,
      movementId: MOVEMENT_ID,
      type: "cash_out",
      amount: 15000,
      actorId: CASHIER_ID,
      approverId: MANAGER_ID,
      auditLogId: AUDIT_LOG_ID,
      approvedAtMs: NOW_MS,
      expiresAtMs: NOW_MS + MAX_MANAGER_APPROVAL_TTL_MS,
    });
    expect(
      authorizeCashMovementActor({
        ...baseCashOut,
        approver: managerSnap,
        approvedBy: MANAGER_ID,
        approvalProof: {
          ...validProof,
          approverId: MANAGER_ID,
          signature: managerSig,
        },
        auditLogData: { ...validAuditLog, approvedByMemberId: MANAGER_ID },
      })
    ).toEqual({ ok: true });

    // Target shift must exist and not be closed.
    const shiftDoc = { branchId: BRANCH_ID, deviceId: DEVICE_ID };
    expect(
      validateCashMovementTarget({
        shiftExists: true,
        shiftData: shiftDoc,
        shiftCloseExists: false,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: true });
    expect(
      validateCashMovementTarget({
        shiftExists: true,
        shiftData: shiftDoc,
        shiftCloseExists: true,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: false, reason: "target_shift_closed" });
  });
});
