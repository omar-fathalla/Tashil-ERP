import { describe, expect, it } from "vitest";
import {
  ALL_PERMISSIONS,
  hasPermission,
  isValidPermission,
  moduleForPermission,
  PERMISSIONS,
  SYSTEM_ROLES,
} from "../../src/core/permissions";
import {
  computeRoleMutation,
  UpsertRoleSchema,
  validateAndNormalizeRolePermissions,
} from "../../src/core/roleLogic";
import { nextUlid } from "../../src/core/ulid";

describe("Core roleLogic & permissions unit tests (TAS2-36)", () => {
  it("validates canonical permissions and system role defaults", () => {
    expect(isValidPermission(PERMISSIONS.posCancel)).toBe(true);
    expect(isValidPermission("unknown.action")).toBe(false);
    expect(moduleForPermission("unknown.action")).toBeNull();
    expect(ALL_PERMISSIONS.size).toBe(35);
    expect(SYSTEM_ROLES).toHaveLength(5);
    expect(
      hasPermission({
        roleId: "cashier",
        rolePermissions: [PERMISSIONS.posSell],
        enabledModules: ["core", "pos"],
        permission: "unknown.action" as never,
      })
    ).toBe(false);
  });

  it("parses valid and invalid UpsertRoleSchema inputs", () => {
    const valid = UpsertRoleSchema.safeParse({
      roleId: "cashier",
      name: "كاشير",
      permissions: [PERMISSIONS.posSell, PERMISSIONS.posDiscount],
      maxDiscountBp: 1000,
    });
    expect(valid.success).toBe(true);

    const customUlid = UpsertRoleSchema.safeParse({
      roleId: nextUlid(),
      name: "مشرف",
      permissions: [PERMISSIONS.posCancel],
    });
    expect(customUlid.success).toBe(true);

    expect(
      UpsertRoleSchema.safeParse({
        roleId: "not-a-ulid-or-system",
        name: "مشرف",
        permissions: [],
      }).success
    ).toBe(false);

    expect(
      UpsertRoleSchema.safeParse({
        name: "مشرف",
        permissions: ["fake.perm"],
      }).success
    ).toBe(false);
  });

  it("enforces owner immutability and blocks privilege escalation", () => {
    const ownerNormalized = validateAndNormalizeRolePermissions({
      input: {
        roleId: "owner",
        name: "المالك",
        permissions: [PERMISSIONS.posSell],
      },
      callerRoleId: "owner",
      callerPermissions: [],
      callerIsSuperAdmin: false,
    });
    expect(ownerNormalized).toEqual([]);

    expect(() =>
      validateAndNormalizeRolePermissions({
        input: { roleId: "owner", name: "المالك", permissions: [] },
        callerRoleId: "manager",
        callerPermissions: [PERMISSIONS.adminRoles],
        callerIsSuperAdmin: false,
      })
    ).toThrow(/owner/i);

    expect(() =>
      validateAndNormalizeRolePermissions({
        input: {
          roleId: "cashier",
          name: "كاشير",
          permissions: [PERMISSIONS.posSell, PERMISSIONS.adminSettings],
        },
        callerRoleId: "supervisor",
        callerPermissions: [PERMISSIONS.adminRoles, PERMISSIONS.posSell],
        callerIsSuperAdmin: false,
      })
    ).toThrow(/admin\.settings/);

    const sortedUnique = validateAndNormalizeRolePermissions({
      input: {
        roleId: "cashier",
        name: "كاشير",
        permissions: [
          PERMISSIONS.posSell,
          PERMISSIONS.posDiscount,
          PERMISSIONS.posSell,
        ],
      },
      callerRoleId: "supervisor",
      callerPermissions: [
        PERMISSIONS.adminRoles,
        PERMISSIONS.posSell,
        PERMISSIONS.posDiscount,
      ],
      callerIsSuperAdmin: false,
    });
    expect(sortedUnique).toEqual([
      PERMISSIONS.posDiscount,
      PERMISSIONS.posSell,
    ]);
  });

  it("computes create, update, owner, missing system role, and deleted role mutations", () => {
    const customId = nextUlid();
    const created = computeRoleMutation({
      roleId: customId,
      input: {
        name: "مشرف",
        nameEn: "Supervisor",
        permissions: [PERMISSIONS.posCancel],
        maxDiscountBp: 1500,
      },
      normalizedPermissions: [PERMISSIONS.posCancel],
      existing: undefined,
    });
    expect(created.isCreate).toBe(true);
    expect(created.isSystem).toBe(false);
    expect(created.revision).toBe(1);
    expect(created.maxDiscountBp).toBe(1500);
    expect(created.action).toBe("role.create");
    expect(created.beforeSnapshot).toBeNull();

    const updated = computeRoleMutation({
      roleId: "cashier",
      input: {
        roleId: "cashier",
        name: "كاشير 2",
        permissions: [PERMISSIONS.posSell],
      },
      normalizedPermissions: [PERMISSIONS.posSell],
      existing: {
        name: "كاشير",
        nameEn: "Cashier",
        isSystem: true,
        permissions: [PERMISSIONS.posSell],
        maxDiscountBp: 500,
        revision: 3,
        deletedAt: null,
      },
    });
    expect(updated.isCreate).toBe(false);
    expect(updated.isSystem).toBe(true);
    expect(updated.revision).toBe(4);
    expect(updated.maxDiscountBp).toBe(500);
    expect(updated.nameEn).toBe("Cashier");
    expect(updated.action).toBe("role.update");
    expect(updated.beforeSnapshot).toMatchObject({ name: "كاشير" });

    const ownerUpdated = computeRoleMutation({
      roleId: "owner",
      input: {
        roleId: "owner",
        name: "صاحب الشركة",
        permissions: [],
        maxDiscountBp: 0,
      },
      normalizedPermissions: [],
      existing: { isSystem: true, revision: 1, deletedAt: null },
    });
    expect(ownerUpdated.maxDiscountBp).toBe(10000);

    expect(() =>
      computeRoleMutation({
        roleId: "cashier",
        input: { roleId: "cashier", name: "كاشير", permissions: [] },
        normalizedPermissions: [],
        existing: undefined,
      })
    ).toThrow(/does not exist/);

    expect(() =>
      computeRoleMutation({
        roleId: customId,
        input: { roleId: customId, name: "مشرف", permissions: [] },
        normalizedPermissions: [],
        existing: { deletedAt: 1700000000000 },
      })
    ).toThrow(/deleted/);
  });
});
