import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import {
  isValidPermission,
  SYSTEM_ROLE_ID_SET,
} from "./permissions";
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
  permissions: z
    .array(
      z
        .string()
        .trim()
        .refine(isValidPermission, "Unknown permission identifier.")
    )
    .default([]),
  maxDiscountBp: z.number().int().min(0).max(10000).optional(),
});

export type UpsertRoleInput = z.infer<typeof UpsertRoleSchema>;

export interface RoleGrantCheckInput {
  input: UpsertRoleInput;
  callerRoleId: string;
  callerPermissions: readonly string[];
  callerIsSuperAdmin: boolean;
}

/**
 * Validates role-mutation privileges and normalizes permissions (`TAS2-36`).
 *
 * - Non-owners cannot modify the `owner` role.
 * - `owner` always keeps `permissions = []` (implicit full access).
 * - Non-owners cannot grant any permission they do not hold themselves.
 */
export function validateAndNormalizeRolePermissions(
  options: RoleGrantCheckInput
): string[] {
  const { input, callerRoleId, callerPermissions, callerIsSuperAdmin } =
    options;
  const isPrivilegedOwner = callerRoleId === "owner" || callerIsSuperAdmin;

  if (input.roleId === "owner" && !isPrivilegedOwner) {
    throw new HttpsError(
      "permission-denied",
      "Only an owner can modify the owner role."
    );
  }

  if (input.roleId === "owner") {
    return [];
  }

  const normalized = Array.from(new Set(input.permissions)).sort();
  if (!isPrivilegedOwner) {
    const held = new Set(callerPermissions);
    for (const perm of normalized) {
      if (!held.has(perm)) {
        throw new HttpsError(
          "permission-denied",
          `Caller cannot grant permission '${perm}' they do not hold.`
        );
      }
    }
  }
  return normalized;
}

export interface ComputedRoleMutation {
  isCreate: boolean;
  isSystem: boolean;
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

/**
 * Computes the next role revision, system flag, discount cap, and audit log
 * before/after snapshots from the existing Firestore document (`TAS2-36`).
 */
export function computeRoleMutation(options: {
  roleId: string;
  input: UpsertRoleInput;
  normalizedPermissions: string[];
  existing: Record<string, unknown> | undefined;
}): ComputedRoleMutation {
  const { roleId, input, normalizedPermissions, existing } = options;
  const isSystemId = SYSTEM_ROLE_ID_SET.has(roleId);

  if (existing && existing.deletedAt != null) {
    throw new HttpsError("failed-precondition", "Cannot modify a deleted role.");
  }
  if (isSystemId && !existing) {
    throw new HttpsError(
      "not-found",
      `System role '${roleId}' does not exist in company.`
    );
  }

  const isCreate = !existing;
  const revision =
    typeof existing?.revision === "number" ? existing.revision + 1 : 1;
  const isSystem =
    typeof existing?.isSystem === "boolean" ? existing.isSystem : isSystemId;
  const maxDiscountBp =
    roleId === "owner"
      ? 10000
      : (input.maxDiscountBp ??
        (typeof existing?.maxDiscountBp === "number"
          ? existing.maxDiscountBp
          : 0));
  const nameEn =
    input.nameEn !== undefined
      ? input.nameEn
      : ((existing?.nameEn as string | null | undefined) ?? null);

  return {
    isCreate,
    isSystem,
    maxDiscountBp,
    revision,
    nameEn,
    action: isCreate ? "role.create" : "role.update",
    beforeSnapshot: existing
      ? {
          name: existing.name ?? null,
          permissions: existing.permissions ?? [],
          maxDiscountBp: existing.maxDiscountBp ?? 0,
        }
      : null,
    afterSnapshot: {
      name: input.name,
      permissions: normalizedPermissions,
      maxDiscountBp,
    },
  };
}
