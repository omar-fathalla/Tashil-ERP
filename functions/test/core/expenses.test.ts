import { describe, expect, it } from "vitest";
import {
  authorizeExpenseActor,
  validateExpenseDrawerShiftTarget,
  validateExpensePayload,
  validateExpenseVoidTarget,
} from "../../src/core/expenses";
import { SYSTEM_ROLES } from "../../src/core/permissions";
import {
  applyDailySummaryDelta,
  deriveDailySummaryDeltaForDocument,
  parseDailySummaryDoc,
} from "../../src/projector/dailySummary";

const BRANCH_ID = "01J0000000BRANCH0000000001";
const OTHER_BRANCH_ID = "01J0000000BRANCH0000000002";
const DEVICE_ID = "01J0000000DEV1CE0000000001";
const OTHER_DEVICE_ID = "01J0000000DEV1CE0000000002";
const SHIFT_ID = "01J0000000SH1FT00000000001";
const OTHER_SHIFT_ID = "01J0000000SH1FT00000000002";
const CATEGORY_ID = "01J0000000EXPCAT0000000001";
const OTHER_CATEGORY_ID = "01J0000000EXPCAT0000000002";
const EXPENSE_ID = "01J0000000EXP0000000000001";
const VOID_DOC_ID = "01J0000000EXP0000000000002";
const OTHER_VOID_ID = "01J0000000EXP0000000000003";
const MANAGER_ID = "01J0000000MEMBER0000000001";

const managerRole = SYSTEM_ROLES.find((r) => r.id === "manager")!;
const cashierRole = SYSTEM_ROLES.find((r) => r.id === "cashier")!;

describe("Expenses validation, RBAC, shift target, void locks & dailySummary projection (TAS2-40)", () => {
  it("validates drawer, safe, and immutable void expense payloads", () => {
    expect(
      validateExpensePayload(
        {
          id: EXPENSE_ID,
          expenseNo: "EXP-D1-00001",
          branchId: BRANCH_ID,
          createdBy: MANAGER_ID,
          categoryId: CATEGORY_ID,
          categoryName: "نظافة",
          source: "drawer",
          shiftId: SHIFT_ID,
          amount: 5000,
          note: "منظفات",
          voidOfId: null,
        },
        { docId: EXPENSE_ID }
      )
    ).toEqual({
      ok: true,
      createdBy: MANAGER_ID,
      branchId: BRANCH_ID,
      categoryId: CATEGORY_ID,
      source: "drawer",
      shiftId: SHIFT_ID,
      amount: 5000,
      voidOfId: null,
    });

    expect(
      validateExpensePayload(
        {
          id: VOID_DOC_ID,
          branchId: BRANCH_ID,
          createdBy: MANAGER_ID,
          categoryId: CATEGORY_ID,
          source: "safe",
          shiftId: null,
          amount: -5000,
          voidOfId: EXPENSE_ID,
        },
        { docId: VOID_DOC_ID }
      )
    ).toEqual({
      ok: true,
      createdBy: MANAGER_ID,
      branchId: BRANCH_ID,
      categoryId: CATEGORY_ID,
      source: "safe",
      shiftId: null,
      amount: -5000,
      voidOfId: EXPENSE_ID,
    });
  });

  it("rejects invalid amounts, missing/spurious shiftId, and self-void", () => {
    expect(
      validateExpensePayload({
        branchId: BRANCH_ID,
        createdBy: MANAGER_ID,
        categoryId: CATEGORY_ID,
        source: "safe",
        amount: 0,
      })
    ).toEqual({ ok: false, reason: "invalid_expense_amount" });

    expect(
      validateExpensePayload({
        branchId: BRANCH_ID,
        createdBy: MANAGER_ID,
        categoryId: CATEGORY_ID,
        source: "safe",
        amount: -100,
      })
    ).toEqual({ ok: false, reason: "invalid_expense_amount" });

    expect(
      validateExpensePayload(
        {
          branchId: BRANCH_ID,
          createdBy: MANAGER_ID,
          categoryId: CATEGORY_ID,
          source: "safe",
          amount: 5000,
          voidOfId: EXPENSE_ID,
        },
        { docId: VOID_DOC_ID }
      )
    ).toEqual({ ok: false, reason: "invalid_expense_void_amount" });

    expect(
      validateExpensePayload(
        {
          branchId: BRANCH_ID,
          createdBy: MANAGER_ID,
          categoryId: CATEGORY_ID,
          source: "safe",
          amount: -5000,
          voidOfId: EXPENSE_ID,
        },
        { docId: EXPENSE_ID }
      )
    ).toEqual({ ok: false, reason: "expense_self_void" });

    expect(
      validateExpensePayload({
        branchId: BRANCH_ID,
        createdBy: MANAGER_ID,
        categoryId: CATEGORY_ID,
        source: "drawer",
        shiftId: null,
        amount: 5000,
      })
    ).toEqual({ ok: false, reason: "expense_shift_required" });

    expect(
      validateExpensePayload({
        branchId: BRANCH_ID,
        createdBy: MANAGER_ID,
        categoryId: CATEGORY_ID,
        source: "safe",
        shiftId: SHIFT_ID,
        amount: 5000,
      })
    ).toEqual({ ok: false, reason: "expense_shift_not_allowed" });
  });

  it("enforces expenses.create RBAC and module gating", () => {
    expect(
      authorizeExpenseActor({
        branchId: BRANCH_ID,
        enabledModules: ["core", "expenses"],
        actor: {
          memberExists: true,
          memberData: { status: "active", roleId: "owner", branchIds: [] },
          roleExists: false,
          roleData: undefined,
        },
      })
    ).toEqual({ ok: true });

    expect(
      authorizeExpenseActor({
        branchId: BRANCH_ID,
        enabledModules: ["core", "expenses"],
        actor: {
          memberExists: true,
          memberData: {
            status: "active",
            roleId: "manager",
            branchIds: [BRANCH_ID],
          },
          roleExists: true,
          roleData: { permissions: [...managerRole.permissions] },
        },
      })
    ).toEqual({ ok: true });

    expect(
      authorizeExpenseActor({
        branchId: BRANCH_ID,
        enabledModules: ["core", "expenses"],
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
    ).toEqual({ ok: false, reason: "expenses_create_forbidden" });

    expect(
      authorizeExpenseActor({
        branchId: BRANCH_ID,
        enabledModules: ["core"],
        actor: {
          memberExists: true,
          memberData: { status: "active", roleId: "owner", branchIds: [] },
          roleExists: false,
          roleData: undefined,
        },
      })
    ).toEqual({ ok: false, reason: "module_disabled" });
  });

  it("validates drawer shift target and atomic expenseVoidLocks rules", () => {
    expect(
      validateExpenseDrawerShiftTarget({
        shiftExists: true,
        shiftData: { branchId: BRANCH_ID, deviceId: DEVICE_ID },
        shiftCloseExists: false,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: true });

    expect(
      validateExpenseDrawerShiftTarget({
        shiftExists: true,
        shiftData: { branchId: BRANCH_ID, deviceId: DEVICE_ID },
        shiftCloseExists: true,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
      })
    ).toEqual({ ok: false, reason: "target_shift_closed" });

    const origDrawer = {
      id: EXPENSE_ID,
      branchId: BRANCH_ID,
      deviceId: DEVICE_ID,
      categoryId: CATEGORY_ID,
      source: "drawer",
      shiftId: SHIFT_ID,
      amount: 5000,
      voidOfId: null,
    };

    // Valid drawer void on same still-open shift
    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -5000,
        source: "drawer",
        shiftId: SHIFT_ID,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: true });

    // Rejects safe void while original drawer shift is still open on same device
    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -5000,
        source: "safe",
        shiftId: null,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: false, reason: "expense_void_drawer_shift_still_open" });

    // Allows safe void once original drawer shift is closed (or from another device)
    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -5000,
        source: "safe",
        shiftId: null,
        targetShiftCloseExists: true,
      })
    ).toEqual({ ok: true });

    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        deviceId: OTHER_DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -5000,
        source: "safe",
        shiftId: null,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: true });

    // Rejects duplicate void, wrong shift, wrong amount, wrong category, wrong branch
    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: true,
        voidLockData: { voidId: VOID_DOC_ID },
        voidDocId: OTHER_VOID_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -5000,
        source: "drawer",
        shiftId: SHIFT_ID,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: false, reason: "expense_already_voided" });

    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -5000,
        source: "drawer",
        shiftId: OTHER_SHIFT_ID,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: false, reason: "expense_void_shift_mismatch" });

    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -4000,
        source: "drawer",
        shiftId: SHIFT_ID,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: false, reason: "expense_void_amount_mismatch" });

    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: OTHER_CATEGORY_ID,
        amount: -5000,
        source: "drawer",
        shiftId: SHIFT_ID,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: false, reason: "expense_void_category_mismatch" });

    expect(
      validateExpenseVoidTarget({
        targetExists: true,
        targetData: origDrawer,
        voidLockExists: false,
        voidLockData: undefined,
        voidDocId: VOID_DOC_ID,
        branchId: OTHER_BRANCH_ID,
        deviceId: DEVICE_ID,
        categoryId: CATEGORY_ID,
        amount: -5000,
        source: "drawer",
        shiftId: SHIFT_ID,
        targetShiftCloseExists: false,
      })
    ).toEqual({ ok: false, reason: "expense_branch_mismatch" });
  });

  it("projects expenses and expense voids into dailySummaries.expensesTotal without touching byCashier", () => {
    const occurredAtMs = Date.UTC(2026, 11, 16, 10, 0, 0);
    const expDelta = deriveDailySummaryDeltaForDocument({
      companyId: "01J0000000C0MP000000000001",
      collection: "expenses",
      docId: EXPENSE_ID,
      deviceId: DEVICE_ID,
      deviceSeq: 1,
      occurredAtMs,
      businessDay: "20261216",
      data: {
        branchId: BRANCH_ID,
        categoryId: CATEGORY_ID,
        source: "drawer",
        shiftId: SHIFT_ID,
        amount: 7500,
        createdBy: MANAGER_ID,
      },
    });
    expect(expDelta).not.toBeNull();
    expect(expDelta!.expensesTotalDelta).toBe(7500);

    const acc = parseDailySummaryDoc(`${BRANCH_ID}_20261216`, BRANCH_ID, "20261216");
    applyDailySummaryDelta(acc, expDelta!);
    expect(acc.expensesTotal).toBe(7500);
    expect(Object.keys(acc.byCashier)).toHaveLength(0);

    const voidDelta = deriveDailySummaryDeltaForDocument({
      companyId: "01J0000000C0MP000000000001",
      collection: "expenses",
      docId: VOID_DOC_ID,
      deviceId: DEVICE_ID,
      deviceSeq: 2,
      occurredAtMs: occurredAtMs + 60_000,
      businessDay: "20261216",
      data: {
        branchId: BRANCH_ID,
        categoryId: CATEGORY_ID,
        source: "drawer",
        shiftId: SHIFT_ID,
        amount: -7500,
        voidOfId: EXPENSE_ID,
        createdBy: MANAGER_ID,
      },
    });
    expect(voidDelta).not.toBeNull();
    applyDailySummaryDelta(acc, voidDelta!);
    expect(acc.expensesTotal).toBe(0);
    expect(Object.keys(acc.byCashier)).toHaveLength(0);
  });
});
