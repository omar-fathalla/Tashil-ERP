import { describe, expect, it } from "vitest";
import {
  ALL_PERMISSIONS,
  hasPermission,
  isValidPermission,
  moduleForPermission,
  PERMISSIONS,
  SYSTEM_ROLES,
} from "../../src/core/permissions";
import { computeRoleMutation, UpsertRoleSchema } from "../../src/core/roleLogic";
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

  it("parses valid and invalid UpsertRoleSchema inputs (permissions optional)", () => {
    const renameOnly = UpsertRoleSchema.safeParse({
      roleId: "cashier",
      name: "كاشير مسائي",
    });
    expect(renameOnly.success).toBe(true);
    if (renameOnly.success) {
      expect(renameOnly.data.permissions).toBeUndefined();
    }

    const customUlid = UpsertRoleSchema.safeParse({
      roleId: nextUlid(),
      name: "مشرف",
      permissions: [PERMISSIONS.posCancel],
      maxDiscountBp: 1000,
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

  it("enforces owner immutability, permission escalation, and discount cap escalation", () => {
    // Owner keeps permissions=[] and maxDiscountBp=10000.
    const ownerUpdated = computeRoleMutation({
      roleId: "owner",
      input: {
        roleId: "owner",
        name: "صاحب الشركة",
        permissions: [PERMISSIONS.posSell],
        maxDiscountBp: 0,
      },
      existing: { isSystem: true, revision: 1, deletedAt: null },
      callerRoleId: "owner",
      callerPermissions: [],
      callerMaxDiscountBp: 10000,
      callerIsSuperAdmin: false,
    });
    expect(ownerUpdated.permissions).toEqual([]);
    expect(ownerUpdated.maxDiscountBp).toBe(10000);

    // Non-owner cannot modify owner role.
    expect(() =>
      computeRoleMutation({
        roleId: "owner",
        input: { roleId: "owner", name: "المالك", permissions: [] },
        existing: { isSystem: true, revision: 1, deletedAt: null },
        callerRoleId: "manager",
        callerPermissions: [PERMISSIONS.adminRoles],
        callerMaxDiscountBp: 10000,
        callerIsSuperAdmin: false,
      })
    ).toThrow(/owner/i);

    // Non-owner cannot grant a permission they don't hold.
    expect(() =>
      computeRoleMutation({
        roleId: "cashier",
        input: {
          roleId: "cashier",
          name: "كاشير",
          permissions: [PERMISSIONS.posSell, PERMISSIONS.adminSettings],
        },
        existing: {
          name: "كاشير",
          isSystem: true,
          permissions: [PERMISSIONS.posSell],
          maxDiscountBp: 0,
          revision: 1,
          deletedAt: null,
        },
        callerRoleId: "supervisor",
        callerPermissions: [PERMISSIONS.adminRoles, PERMISSIONS.posSell],
        callerMaxDiscountBp: 500,
        callerIsSuperAdmin: false,
      })
    ).toThrow(/admin\.settings/);

    // Non-owner with 5% cap (500 bp) cannot raise own role or another role above 500 bp.
    expect(() =>
      computeRoleMutation({
        roleId: "cashier",
        input: {
          roleId: "cashier",
          name: "كاشير",
          permissions: [PERMISSIONS.posSell, PERMISSIONS.posDiscount],
          maxDiscountBp: 10000,
        },
        existing: {
          name: "كاشير",
          isSystem: true,
          permissions: [PERMISSIONS.posSell],
          maxDiscountBp: 0,
          revision: 1,
          deletedAt: null,
        },
        callerRoleId: "supervisor",
        callerPermissions: [
          PERMISSIONS.adminRoles,
          PERMISSIONS.posSell,
          PERMISSIONS.posDiscount,
        ],
        callerMaxDiscountBp: 500,
        callerIsSuperAdmin: false,
      })
    ).toThrow(/maxDiscountBp/);

    // Non-owner cannot modify an existing role whose cap exceeds caller's cap.
    expect(() =>
      computeRoleMutation({
        roleId: "manager",
        input: { roleId: "manager", name: "مدير معدل" },
        existing: {
          name: "مدير",
          isSystem: true,
          permissions: [PERMISSIONS.posSell],
          maxDiscountBp: 10000,
          revision: 1,
          deletedAt: null,
        },
        callerRoleId: "supervisor",
        callerPermissions: [PERMISSIONS.adminRoles, PERMISSIONS.posSell],
        callerMaxDiscountBp: 500,
        callerIsSuperAdmin: false,
      })
    ).toThrow(/maxDiscountBp/);

    // Setting within caller's cap (<= 500 bp) succeeds and deduplicates/sorts permissions.
    const withinCap = computeRoleMutation({
      roleId: "cashier",
      input: {
        roleId: "cashier",
        name: "كاشير",
        permissions: [
          PERMISSIONS.posSell,
          PERMISSIONS.posDiscount,
          PERMISSIONS.posSell,
        ],
        maxDiscountBp: 500,
      },
      existing: {
        name: "كاشير",
        isSystem: true,
        permissions: [PERMISSIONS.posSell],
        maxDiscountBp: 0,
        revision: 1,
        deletedAt: null,
      },
      callerRoleId: "supervisor",
      callerPermissions: [
        PERMISSIONS.adminRoles,
        PERMISSIONS.posSell,
        PERMISSIONS.posDiscount,
      ],
      callerMaxDiscountBp: 500,
      callerIsSuperAdmin: false,
    });
    expect(withinCap.permissions).toEqual([
      PERMISSIONS.posDiscount,
      PERMISSIONS.posSell,
    ]);
    expect(withinCap.maxDiscountBp).toBe(500);
  });

  it("preserves existing permissions on rename-only and discount-only updates", () => {
    const renameOnly = computeRoleMutation({
      roleId: "cashier",
      input: {
        roleId: "cashier",
        name: "كاشير صباحي",
      },
      existing: {
        name: "كاشير",
        nameEn: "Cashier",
        isSystem: true,
        permissions: [PERMISSIONS.posSell, PERMISSIONS.productsView],
        maxDiscountBp: 500,
        revision: 3,
        deletedAt: null,
      },
      callerRoleId: "owner",
      callerPermissions: [],
      callerMaxDiscountBp: 10000,
      callerIsSuperAdmin: false,
    });
    expect(renameOnly.isCreate).toBe(false);
    expect(renameOnly.revision).toBe(4);
    expect(renameOnly.permissions).toEqual([
      PERMISSIONS.posSell,
      PERMISSIONS.productsView,
    ]);
    expect(renameOnly.maxDiscountBp).toBe(500);
    expect(renameOnly.nameEn).toBe("Cashier");

    const customId = nextUlid();
    const createNoPerms = computeRoleMutation({
      roleId: customId,
      input: { name: "متدرب" },
      existing: undefined,
      callerRoleId: "owner",
      callerPermissions: [],
      callerMaxDiscountBp: 10000,
      callerIsSuperAdmin: false,
    });
    expect(createNoPerms.isCreate).toBe(true);
    expect(createNoPerms.permissions).toEqual([]);
    expect(createNoPerms.maxDiscountBp).toBe(0);

    expect(() =>
      computeRoleMutation({
        roleId: "cashier",
        input: { roleId: "cashier", name: "كاشير" },
        existing: undefined,
        callerRoleId: "owner",
        callerPermissions: [],
        callerMaxDiscountBp: 10000,
        callerIsSuperAdmin: false,
      })
    ).toThrow(/does not exist/);

    expect(() =>
      computeRoleMutation({
        roleId: customId,
        input: { roleId: customId, name: "مشرف" },
        existing: { deletedAt: 1700000000000 },
        callerRoleId: "owner",
        callerPermissions: [],
        callerMaxDiscountBp: 10000,
        callerIsSuperAdmin: false,
      })
    ).toThrow(/deleted/);
  });
});
