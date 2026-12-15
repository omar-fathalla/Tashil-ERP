import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import type { ModuleId } from "./modules";
import { hasPermission } from "./permissions";
import { isValidUlid } from "./ulid";

/**
 * Deterministic Crockford-Base32 Nil ULID reserved for every company's
 * system default Cash Customer (`عميل نقدي`, `Step 08 Task 2`).
 *
 * Valid under `isValidUlid()` in both Dart and TypeScript, guaranteed unique
 * per company (`companies/{cid}/customers/00000000000000000000000000`), and
 * protected from deletion or deactivation.
 */
export const CASH_CUSTOMER_ID = "00000000000000000000000000" as const;
export const CASH_CUSTOMER_NAME = "عميل نقدي" as const;

const EGYPT_MOBILE_REGEX = /^01[0125]\d{8}$/;
const EGYPT_LANDLINE_REGEX = /^0[2-9]\d{7,8}$/;
const TAX_ID_REGEX = /^\d{9}$/;
const NATIONAL_ID_REGEX = /^\d{14}$/;

/**
 * Converts Arabic-Indic (`٠-٩`) and Extended Arabic-Indic (`۰-۹`) digits to
 * ASCII `0-9`.
 */
export function normalizeDigitsToAscii(raw: string): string {
  let out = "";
  for (let i = 0; i < raw.length; i++) {
    const code = raw.charCodeAt(i);
    if (code >= 0x0660 && code <= 0x0669) {
      out += String.fromCharCode(0x30 + (code - 0x0660));
    } else if (code >= 0x06f0 && code <= 0x06f9) {
      out += String.fromCharCode(0x30 + (code - 0x06f0));
    } else {
      out += raw[i];
    }
  }
  return out;
}

/**
 * Normalizes Egyptian mobile/landline phone numbers to `01xxxxxxxxx` format
 * (`core-schema §4.1`, `Step 08 Task 1`):
 * - Converts Arabic-Indic digits to ASCII.
 * - Strips spaces, dashes, dots, parentheses, and leading `+`.
 * - Converts `+201xxxxxxxxx`, `00201xxxxxxxxx`, `201xxxxxxxxx`, and 10-digit
 *   `1xxxxxxxxx` mobile numbers to `01xxxxxxxxx`.
 * - Preserves empty string `""` for optional phones (e.g. Cash Customer).
 */
export function normalizeEgyptianPhone(raw: string): string {
  const trimmed = normalizeDigitsToAscii(raw).trim();
  if (trimmed.length === 0) return "";

  const stripped = trimmed.replace(/[\s\-().+]/g, "");
  if (stripped.length === 0) return "";

  if (!/^\d+$/.test(stripped)) {
    return stripped;
  }

  // 0020 + 1xxxxxxxxx (14 digits) -> 01xxxxxxxxx
  if (stripped.startsWith("00201") && stripped.length === 14) {
    return `0${stripped.slice(4)}`;
  }
  // 0020 + 01xxxxxxxxx (15 digits) -> 01xxxxxxxxx
  if (stripped.startsWith("002001") && stripped.length === 15) {
    return stripped.slice(4);
  }
  // 20 + 1xxxxxxxxx (12 digits) -> 01xxxxxxxxx
  if (stripped.startsWith("201") && stripped.length === 12) {
    return `0${stripped.slice(2)}`;
  }
  // 20 + 01xxxxxxxxx (13 digits) -> 01xxxxxxxxx
  if (stripped.startsWith("2001") && stripped.length === 13) {
    return stripped.slice(2);
  }
  // 10-digit mobile missing leading 0: 1[0125]xxxxxxxx -> 01xxxxxxxxx
  if (/^1[0125]\d{8}$/.test(stripped)) {
    return `0${stripped}`;
  }
  // 0020 + landline (e.g. 0020223456789) -> 0223456789
  if (stripped.startsWith("0020") && stripped.length >= 12 && stripped.length <= 13) {
    return `0${stripped.slice(4)}`;
  }
  // 20 + landline (10-11 digits) -> 0 + landline
  if (
    stripped.startsWith("20") &&
    !stripped.startsWith("201") &&
    stripped.length >= 10 &&
    stripped.length <= 11
  ) {
    return `0${stripped.slice(2)}`;
  }

  return stripped;
}

/**
 * Returns `true` when [normalizedPhone] is empty or a valid Egyptian mobile
 * (`01[0125]xxxxxxxx`) or Egyptian landline (`0[2-9]xxxxxxx[x]`).
 */
export function isValidEgyptianPhone(normalizedPhone: string): boolean {
  if (normalizedPhone === "") return true;
  return (
    EGYPT_MOBILE_REGEX.test(normalizedPhone) ||
    EGYPT_LANDLINE_REGEX.test(normalizedPhone)
  );
}

/**
 * Normalizes and validates a party phone number, throwing `invalid-argument`
 * if non-empty and malformed.
 */
export function parseAndNormalizePartyPhone(raw: string): string {
  const normalized = normalizeEgyptianPhone(raw);
  if (!isValidEgyptianPhone(normalized)) {
    throw new HttpsError(
      "invalid-argument",
      `Invalid Egyptian phone number '${raw}'. Expected 01xxxxxxxxx or Egyptian landline.`
    );
  }
  return normalized;
}

/**
 * Normalizes an optional ETA Tax Registration Number (9 digits) or National ID
 * (14 digits) by converting Arabic digits and stripping separators.
 */
export function normalizeOptionalIdDigits(
  raw: string | null | undefined,
  kind: "taxId" | "nationalId"
): string | null {
  if (raw === undefined || raw === null) return null;
  const cleaned = normalizeDigitsToAscii(raw).trim().replace(/[\s-]/g, "");
  if (cleaned.length === 0) return null;
  if (kind === "taxId" && !TAX_ID_REGEX.test(cleaned)) {
    throw new HttpsError(
      "invalid-argument",
      "Tax registration number (taxId) must contain exactly 9 digits."
    );
  }
  if (kind === "nationalId" && !NATIONAL_ID_REGEX.test(cleaned)) {
    throw new HttpsError(
      "invalid-argument",
      "National ID (nationalId) must contain exactly 14 digits."
    );
  }
  return cleaned;
}

/**
 * Builds the canonical Firestore reference document for a company's default
 * Cash Customer (`عميل نقدي`, `Step 08 Task 2`).
 */
export function buildCashCustomerDoc(options: {
  companyId: string;
  actorId: string;
  now: unknown;
}): Record<string, unknown> {
  return {
    id: CASH_CUSTOMER_ID,
    companyId: options.companyId,
    name: CASH_CUSTOMER_NAME,
    phone: "",
    buyerType: "P",
    taxId: null,
    nationalId: null,
    address: null,
    creditLimit: 0,
    isActive: true,
    isSystem: true,
    revision: 1,
    createdAt: options.now,
    updatedAt: options.now,
    deletedAt: null,
    updatedBy: options.actorId,
  };
}

/**
 * Guards the system default Cash Customer (`عميل نقدي`) against deletion,
 * deactivation, or credit-limit assignment (`Step 08 AC #2`).
 */
export function enforceCashCustomerProtection(options: {
  docId: string;
  isDelete: boolean;
  incomingData?: Record<string, unknown>;
  existingData?: Record<string, unknown>;
}): void {
  const isCash =
    options.docId === CASH_CUSTOMER_ID ||
    options.existingData?.isSystem === true;
  if (!isCash) return;

  if (options.isDelete) {
    throw new HttpsError(
      "failed-precondition",
      "The default cash customer cannot be deleted."
    );
  }
  if (options.incomingData?.isActive === false) {
    throw new HttpsError(
      "failed-precondition",
      "The default cash customer cannot be deactivated."
    );
  }
  if (
    typeof options.incomingData?.creditLimit === "number" &&
    options.incomingData.creditLimit > 0
  ) {
    throw new HttpsError(
      "failed-precondition",
      "The default cash customer cannot have a credit limit."
    );
  }
}

const OfflineCustomerAddressSchema = z
  .object({
    country: z.string().trim().max(4).optional(),
    governorate: z.string().trim().max(100).optional(),
    regionCity: z.string().trim().max(100).optional(),
    street: z.string().trim().max(200).optional(),
    buildingNumber: z.string().trim().max(50).optional(),
  })
  .strict()
  .nullable()
  .optional();

const OfflineCustomerCreateSchema = z.object({
  name: z.string().trim().min(1).max(200),
  phone: z.string().trim().max(32).default(""),
  buyerType: z.enum(["P", "B", "F"]).default("P"),
  taxId: z.string().trim().max(50).nullable().optional(),
  nationalId: z.string().trim().max(50).nullable().optional(),
  address: OfflineCustomerAddressSchema,
  creditLimit: z.number().int().min(0).default(0),
  isActive: z.boolean().default(true),
  createdBy: z.string().trim().min(1).max(128),
});

export type OfflineCustomerCreateValidation =
  | {
      ok: true;
      referenceFields: {
        name: string;
        phone: string;
        buyerType: "P" | "B" | "F";
        taxId: string | null;
        nationalId: string | null;
        address: Record<string, string> | null;
        creditLimit: number;
        isActive: boolean;
        createdBy: string;
      };
    }
  | { ok: false; reason: string };

/**
 * Validates and normalizes an offline `customer_create` outbox document pushed
 * via `syncPush` so the server can convert it into a canonical `customers/{id}`
 * reference document with `revision = 1` (`core-schema §4.1`, `Step 08 Task 3`).
 *
 * Requires a valid ULID `createdBy` actor; callers MUST also authorize that
 * member inside the Firestore transaction via `authorizeOfflineCustomerActor`.
 */
export function validateOfflineCustomerCreate(
  payload: Record<string, unknown>,
  docId: string
): OfflineCustomerCreateValidation {
  if (docId === CASH_CUSTOMER_ID) {
    return { ok: false, reason: "cannot_overwrite_cash_customer" };
  }

  const rawCreatedBy =
    typeof payload.createdBy === "string" ? payload.createdBy.trim() : "";
  if (!rawCreatedBy || !isValidUlid(rawCreatedBy)) {
    return { ok: false, reason: "customer_create_forbidden" };
  }

  const parsed = OfflineCustomerCreateSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_customer_create_payload" };
  }

  const data = parsed.data;
  const normalizedPhone = normalizeEgyptianPhone(data.phone);
  if (!isValidEgyptianPhone(normalizedPhone)) {
    return { ok: false, reason: "invalid_customer_phone" };
  }

  let taxId: string | null = null;
  let nationalId: string | null = null;
  try {
    taxId = normalizeOptionalIdDigits(data.taxId, "taxId");
    nationalId = normalizeOptionalIdDigits(data.nationalId, "nationalId");
  } catch {
    return { ok: false, reason: "invalid_customer_eta_id" };
  }

  return {
    ok: true,
    referenceFields: {
      name: data.name,
      phone: normalizedPhone,
      buyerType: data.buyerType,
      taxId,
      nationalId,
      address: data.address ? { ...data.address } : null,
      creditLimit: data.creditLimit,
      isActive: data.isActive,
      createdBy: data.createdBy,
    },
  };
}

export type OfflineCustomerActorAuthResult =
  | { ok: true; roleId: string }
  | { ok: false; reason: "customer_create_forbidden" };

/**
 * Authorizes the `createdBy` member on an offline `customer_create` push using
 * the exact same `hasPermission` check as `upsertMaster` (`parties.edit` +
 * `parties` module enabled + active member of this company).
 */
export function authorizeOfflineCustomerActor(options: {
  memberExists: boolean;
  memberData?: Record<string, unknown>;
  roleExists: boolean;
  roleData?: Record<string, unknown>;
  enabledModules: readonly ModuleId[];
}): OfflineCustomerActorAuthResult {
  if (!options.memberExists || !options.memberData) {
    return { ok: false, reason: "customer_create_forbidden" };
  }
  if (
    options.memberData.status !== "active" ||
    options.memberData.deletedAt != null
  ) {
    return { ok: false, reason: "customer_create_forbidden" };
  }

  const roleId =
    typeof options.memberData.roleId === "string"
      ? options.memberData.roleId.trim()
      : "";
  if (!roleId) {
    return { ok: false, reason: "customer_create_forbidden" };
  }

  let rolePermissions: string[] = [];
  if (roleId !== "owner") {
    if (
      !options.roleExists ||
      !options.roleData ||
      options.roleData.deletedAt != null
    ) {
      return { ok: false, reason: "customer_create_forbidden" };
    }
    const rawPerms = options.roleData.permissions;
    rolePermissions = Array.isArray(rawPerms)
      ? rawPerms.filter((p): p is string => typeof p === "string")
      : [];
  }

  const allowed = hasPermission({
    roleId,
    rolePermissions,
    enabledModules: options.enabledModules,
    permission: "parties.edit",
  });
  if (!allowed) {
    return { ok: false, reason: "customer_create_forbidden" };
  }

  return { ok: true, roleId };
}
