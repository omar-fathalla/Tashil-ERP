import { describe, expect, it } from "vitest";
import { SYSTEM_ROLES } from "../../src/core/permissions";
import {
  authorizeVoucherActor,
  CASH_CUSTOMER_ID,
  validateVoucherCashShiftTarget,
  validateVoucherPayload,
  validateVoucherVoidTarget,
} from "../../src/core/vouchers";

const BRANCH_ID = "01J0000000BRANCH0000000001";
const OTHER_BRANCH_ID = "01J0000000BRANCH0000000002";
const DEVICE_ID = "01J0000000DEV1CE0000000001";
const OTHER_DEVICE_ID = "01J0000000DEV1CE0000000002";
const SHIFT_ID = "01J0000000SH1FT00000000001";
const CUSTOMER_ID = "01J0000000CVST0M0000000001";
const OTHER_CUSTOMER_ID = "01J0000000CVST0M0000000002";
const SUPPLIER_ID = "01J0000000SVPP71ER00000001";
const VOUCHER_ID = "01J0000000V0VCH00000000001";
const VOID_DOC_ID = "01J0000000V0VCH00000000002";
const OTHER_VOID_DOC_ID = "01J0000000V0VCH00000000003";
const ACCOUNTANT_ID = "01J0000000MEMBER0000000002";

const accountantRole = SYSTEM_ROLES.find((r) => r.id === "accountant")!;
const cashierRole = SYSTEM_ROLES.find((r) => r.id === "cashier")!;

describe("Vouchers validation, RBAC, shift target & void lock (TAS2-46)", () => {
  it("validates customer receipt & supplier payment payloads", () => {
    expect(
      validateVoucherPayload(
        {
          id: VOUCHER_ID,
          voucherNo: "RCV-D1-00001",
          branchId: BRANCH_ID,
          createdBy: ACCOUNTANT_ID,
          kind: "receipt",
          customerId: CUSTOMER_ID,
          supplierId: null,
          partyName: "عميل السندات",
          amount: 15000,
          method: "cash",
          shiftId: SHIFT_ID,
          voidOfId: null,
        },
        { docId: VOUCHER_ID }
      )
    ).toEqual({
      ok: true,
      createdBy: ACCOUNTANT_ID,
      kind: "receipt",
      customerId: CUSTOMER_ID,
      supplierId: null,
      amount: 15000,
      method: "cash",
      shiftId: SHIFT_ID,
      voidOfId: null,
    });

    expect(
      validateVoucherPayload(
        {
          id: VOUCHER_ID,
          branchId: BRANCH_ID,
          createdBy: ACCOUNTANT_ID,
          kind: "payment",
          customerId: null,
          supplierId: SUPPLIER_ID,
          amount: 4500,
          method: "bank",
          shiftId: null,
        },
        { docId: VOUCHER_ID }
      )
    ).toEqual({
      ok: true,
      createdBy: ACCOUNTANT_ID,
      kind: "payment",
      customerId: null,
      supplierId: SUPPLIER_ID,
      amount: 4500,
      method: "bank",
      shiftId: null,
      voidOfId: null,
    });
  });

  it("rejects invalid party, cash customer, missing shift, non-positive amount, and self-void", () => {
    // Cash customer rejected for receipt
    expect(
      validateVoucherPayload({
        createdBy: ACCOUNTANT_ID,
        kind: "receipt",
        customerId: CASH_CUSTOMER_ID,
        amount: 1000,
        method: "card",
      })
    ).toEqual({ ok: false, reason: "invalid_voucher_party" });

    // Both customerId and supplierId rejected
    expect(
      validateVoucherPayload({
        createdBy: ACCOUNTANT_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: SUPPLIER_ID,
        amount: 1000,
        method: "card",
      })
    ).toEqual({ ok: false, reason: "invalid_voucher_party" });

    // Payment missing supplierId rejected
    expect(
      validateVoucherPayload({
        createdBy: ACCOUNTANT_ID,
        kind: "payment",
        customerId: CUSTOMER_ID,
        amount: 1000,
        method: "bank",
      })
    ).toEqual({ ok: false, reason: "invalid_voucher_party" });

    // Cash voucher without shiftId rejected
    expect(
      validateVoucherPayload({
        createdBy: ACCOUNTANT_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        amount: 1000,
        method: "cash",
        shiftId: null,
      })
    ).toEqual({ ok: false, reason: "voucher_shift_required" });

    // Zero or float amount rejected
    expect(
      validateVoucherPayload({
        createdBy: ACCOUNTANT_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        amount: 0,
        method: "card",
      })
    ).toEqual({ ok: false, reason: "invalid_voucher_payload" });

    expect(
      validateVoucherPayload({
        createdBy: ACCOUNTANT_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        amount: 10.5,
        method: "card",
      })
    ).toEqual({ ok: false, reason: "invalid_voucher_payload" });

    // Self-void rejected
    expect(
      validateVoucherPayload(
        {
          createdBy: ACCOUNTANT_ID,
          kind: "receipt",
          customerId: CUSTOMER_ID,
          amount: 1000,
          method: "card",
          voidOfId: VOUCHER_ID,
        },
        { docId: VOUCHER_ID }
      )
    ).toEqual({ ok: false, reason: "voucher_self_void" });
  });

  it("authorizes credit.collect actors and blocks cashier or disabled credit module", () => {
    expect(
      authorizeVoucherActor({
        branchId: BRANCH_ID,
        enabledModules: ["core", "parties", "credit"],
        actor: {
          memberExists: true,
          memberData: { status: "active", roleId: "owner", branchIds: [] },
          roleExists: false,
          roleData: undefined,
        },
      })
    ).toEqual({ ok: true });

    expect(
      authorizeVoucherActor({
        branchId: BRANCH_ID,
        enabledModules: ["core", "parties", "credit"],
        actor: {
          memberExists: true,
          memberData: {
            status: "active",
            roleId: "accountant",
            branchIds: [BRANCH_ID],
          },
          roleExists: true,
          roleData: { permissions: [...accountantRole.permissions] },
        },
      })
    ).toEqual({ ok: true });

    expect(
      authorizeVoucherActor({
        branchId: BRANCH_ID,
        enabledModules: ["core", "parties", "credit"],
        actor: {
          memberExists: true,
          memberData: {
            status: "active",
            roleId: "cashier",
            branchIds: [BRANCH_ID],
          },
          roleExists: true,
          roleData: { permissions: [...cashierRole.permissions] },
        },
      })
    ).toEqual({ ok: false, reason: "credit_collect_forbidden" });

    expect(
      authorizeVoucherActor({
        branchId: BRANCH_ID,
        enabledModules: ["core", "parties"],
        actor: {
          memberExists: true,
          memberData: { status: "active", roleId: "owner", branchIds: [] },
          roleExists: false,
          roleData: undefined,
        },
      })
    ).toEqual({ ok: false, reason: "module_disabled" });

    expect(
      authorizeVoucherActor({
        branchId: OTHER_BRANCH_ID,
        enabledModules: ["core", "parties", "credit"],
        actor: {
          memberExists: true,
          memberData: {
            status: "active",
            roleId: "accountant",
            branchIds: [BRANCH_ID],
          },
          roleExists: true,
          roleData: { permissions: [...accountantRole.permissions] },
        },
      })
    ).toEqual({ ok: false, reason: "actor_branch_forbidden" });
  });

  it("validates cash voucher target shift (open, same branch, same device)", () => {
    expect(
      validateVoucherCashShiftTarget({
        shiftExists: true,
        shiftData: { branchId: BRANCH_ID, deviceId: DEVICE_ID },
        shiftCloseExists: false,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: true });

    expect(
      validateVoucherCashShiftTarget({
        shiftExists: false,
        shiftData: undefined,
        shiftCloseExists: false,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: false, reason: "target_shift_not_found" });

    expect(
      validateVoucherCashShiftTarget({
        shiftExists: true,
        shiftData: { branchId: BRANCH_ID, deviceId: DEVICE_ID },
        shiftCloseExists: true,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: false, reason: "target_shift_closed" });

    expect(
      validateVoucherCashShiftTarget({
        shiftExists: true,
        shiftData: { branchId: BRANCH_ID, deviceId: OTHER_DEVICE_ID },
        shiftCloseExists: false,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: false, reason: "target_shift_device_mismatch" });
  });

  it("validates voucher void target and blocks duplicate voids or mismatched fields", () => {
    const baseTarget = {
      id: VOUCHER_ID,
      branchId: BRANCH_ID,
      kind: "receipt",
      customerId: CUSTOMER_ID,
      supplierId: null,
      amount: 15000,
      method: "cash",
      voidOfId: null,
    };

    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: baseTarget,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: null,
        amount: 15000,
        method: "cash",
      })
    ).toEqual({ ok: true });

    // Duplicate void from another device rejected
    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: baseTarget,
        voidLockExists: true,
        voidLockData: { voidId: VOID_DOC_ID },
        voidDocId: OTHER_VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: null,
        amount: 15000,
        method: "cash",
      })
    ).toEqual({ ok: false, reason: "voucher_already_voided" });

    // Voiding a reversal voucher rejected
    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: { ...baseTarget, voidOfId: "01J0000000V0VCH00000000000" },
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: null,
        amount: 15000,
        method: "cash",
      })
    ).toEqual({ ok: false, reason: "cannot_void_reversal" });

    // Amount, party, kind, method, branch mismatches rejected
    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: baseTarget,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: null,
        amount: 14000,
        method: "cash",
      })
    ).toEqual({ ok: false, reason: "voucher_void_amount_mismatch" });

    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: baseTarget,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "receipt",
        customerId: OTHER_CUSTOMER_ID,
        supplierId: null,
        amount: 15000,
        method: "cash",
      })
    ).toEqual({ ok: false, reason: "voucher_void_party_mismatch" });

    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: baseTarget,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "payment",
        customerId: null,
        supplierId: SUPPLIER_ID,
        amount: 15000,
        method: "cash",
      })
    ).toEqual({ ok: false, reason: "voucher_void_kind_mismatch" });

    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: baseTarget,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: null,
        amount: 15000,
        method: "card",
      })
    ).toEqual({ ok: false, reason: "voucher_void_method_mismatch" });

    expect(
      validateVoucherVoidTarget({
        targetExists: true,
        targetData: baseTarget,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: OTHER_BRANCH_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: null,
        amount: 15000,
        method: "cash",
      })
    ).toEqual({ ok: false, reason: "voucher_branch_mismatch" });

    expect(
      validateVoucherVoidTarget({
        targetExists: false,
        targetData: undefined,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        kind: "receipt",
        customerId: CUSTOMER_ID,
        supplierId: null,
        amount: 15000,
        method: "cash",
      })
    ).toEqual({ ok: false, reason: "voucher_not_found" });
  });
});
