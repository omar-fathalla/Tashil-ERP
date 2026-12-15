import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import { isValidPermission, SYSTEM_ROLE_ID_SET } from "./permissions";
import { isValidUlid } from "./ulid";

export const UpsertRoleSchema = z.object({
  roleId: z
    .string()
    .trim()
    .refine(
      (v) => SYSTEM_ROLE_ID_SET.has(v) || isValidUlid(v),
      "roleId must be a system role id or a valid ULID."
    )
    .optional(),
  name: z.string().trim().min(1).max(80),
  nameEn: z.string().trim().min(1).max(80).nullable().optional(),
  // Optional with NO default so rename-only or discount-only updates preserve
  // `existing.permissions` instead of wiping them (`TAS2-36`).
  permissions: z
    .array(
      z
        .string()
        .trim()
        .refine(isValidPermission, "Unknown permission identifier.")
    )
    .optional(),
  maxDiscountBp: z.number().int().min(0).max(10000).optional(),
});

export type UpsertRoleInput = z.infer<typeof UpsertRoleSchema>;

export interface ComputedRoleMutation {
  isCreate: boolean;
  isSystem: boolean;
  permissions: string[];
  maxDiscountBp: number;
  revision: number;
  nameEn: string | null;
  action: "role.create" | "role.update";
  beforeSnapshot: {
    name: unknown;
    permissions: unknown;
    maxDiscountBp: unknown;
  } | null;
  afterSnapshot: {
    name: string;
    permissions: string[];
    maxDiscountBp: number;
  };
}

function readExistingPermissions(
  existing: Record<string, unknown> | undefined
): string[] {
  const raw = existing?.permissions;
  if (!Array.isArray(raw)) return [];
  return Array.from(
    new Set(raw.filter((p): p is string => typeof p === "string"))
  ).sort();
}

/**
 * Validates role-mutation privileges (permissions + discount cap) and computes
 * the next role document state and audit snapshots (`core-schema §2.4`,
 * `TAS2-36`).
 *
 * Security invariants:
 * - Non-owners cannot modify the `owner` role.
 * - `owner` always retains implicit full access (`permissions = []`,
 *   `maxDiscountBp = 10000`).
 * - When `input.permissions` is omitted on an update, `existing.permissions`
 *   are preserved verbatim (never wiped).
 * - Non-owner callers cannot grant any permission they do not hold, cannot set
 *   `maxDiscountBp` above `callerMaxDiscountBp`, and cannot modify an existing
 *   role whose current permissions or discount cap exceed their own.
 */
export function computeRoleMutation(options: {
  roleId: string;
  input: UpsertRoleInput;
  existing: Record<string, unknown> | undefined;
  callerRoleId: string;
  callerPermissions: readonly string[];
  callerMaxDiscountBp: number;
  callerIsSuperAdmin: boolean;
}): ComputedRoleMutation {
  const {
    roleId,
    input,
    existing,
    callerRoleId,
    callerPermissions,
    callerMaxDiscountBp,
    callerIsSuperAdmin,
  } = options;
  const isSystemId = SYSTEM_ROLE_ID_SET.has(roleId);
  const isPrivilegedOwner = callerRoleId === "owner" || callerIsSuperAdmin;

  if (roleId === "owner" && !isPrivilegedOwner) {
    throw new HttpsError(
      "permission-denied",
      "Only an owner can modify the owner role."
    );
  }

  if (existing && existing.deletedAt != null) {
    throw new HttpsError("failed-precondition", "Cannot modify a deleted role.");
  }
  if (isSystemId && !existing) {
    throw new HttpsError(
      "not-found",
      `System role '${roleId}' does not exist in company.`
    );
  }

  const existingPermissions = readExistingPermissions(existing);
  const existingMaxDiscountBp =
    typeof existing?.maxDiscountBp === "number" ? existing.maxDiscountBp : 0;

  const permissions =
    roleId === "owner"
      ? []
      : input.permissions !== undefined
        ? Array.from(new Set(input.permissions)).sort()
        : existing
          ? existingPermissions
          : [];

  const maxDiscountBp =
    roleId === "owner"
      ? 10000
      : (input.maxDiscountBp ?? (existing ? existingMaxDiscountBp : 0));

  if (!isPrivilegedOwner) {
    const held = new Set(callerPermissions);
    for (const perm of permissions) {
      if (!held.has(perm)) {
        throw new HttpsError(
          "permission-denied",
          `Caller cannot grant permission '${perm}' they do not hold.`
        );
      }
    }
    if (existing) {
      for (const perm of existingPermissions) {
        if (!held.has(perm)) {
          throw new HttpsError(
            "permission-denied",
            `Caller cannot modify a role holding permission '${perm}' they do not hold.`
          );
        }
      }
      if (existingMaxDiscountBp > callerMaxDiscountBp) {
        throw new HttpsError(
          "permission-denied",
          `Caller cannot modify a role whose maxDiscountBp (${existingMaxDiscountBp}) exceeds caller cap (${callerMaxDiscountBp}).`
        );
      }
    }
    if (maxDiscountBp > callerMaxDiscountBp) {
      throw new HttpsError(
        "permission-denied",
        `Caller cannot set maxDiscountBp (${maxDiscountBp}) above their own cap (${callerMaxDiscountBp}).`
      );
    }
  }

  const isCreate = !existing;
  const revision =
    typeof existing?.revision === "number" ? existing.revision + 1 : 1;
  const isSystem =
    typeof existing?.isSystem === "boolean" ? existing.isSystem : isSystemId;
  const nameEn =
    input.nameEn !== undefined
      ? input.nameEn
      : ((existing?.nameEn as string | null | undefined) ?? null);

  return {
    isCreate,
    isSystem,
    permissions,
    maxDiscountBp,
    revision,
    nameEn,
    action: isCreate ? "role.create" : "role.update",
    beforeSnapshot: existing
      ? {
          name: existing.name ?? null,
          permissions: existingPermissions,
          maxDiscountBp: existingMaxDiscountBp,
        }
      : null,
    afterSnapshot: {
      name: input.name,
      permissions,
      maxDiscountBp,
    },
  };
}
