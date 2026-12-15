import * as crypto from "node:crypto";
import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import { sha256Hex } from "./hash";
import { isValidUlid } from "./ulid";

export const ACTIVATION_CODE_REGEX = /^[A-Za-z0-9_-]{16,128}$/;

export const ActivateDeviceSchema = z.object({
  branchId: z.string().refine(isValidUlid, "branchId must be a valid ULID."),
  label: z.string().trim().min(1).max(80),
  serialNo: z.string().trim().min(1).max(80).optional(),
  /**
   * Optional single-use activation code/token. When supplied, it is hashed
   * with SHA-256 and atomically consumed inside the activation transaction so
   * any replay is rejected with `already-exists` (`TAS2-111`). When omitted,
   * the server mints a fresh single-use code and records it as consumed.
   */
  activationCode: z
    .string()
    .trim()
    .regex(
      ACTIVATION_CODE_REGEX,
      "activationCode must be 16–128 alphanumeric, '-', or '_' characters."
    )
    .optional(),
});

export type ActivateDeviceInput = z.infer<typeof ActivateDeviceSchema>;

/** Mints a 256-bit cryptographically random URL-safe activation code. */
export function mintActivationCode(): string {
  return crypto.randomBytes(24).toString("base64url");
}

/** Computes the deterministic Firestore document ID (`sha256` hex) for a code. */
export function hashActivationCode(rawCode: string): string {
  return sha256Hex(rawCode.trim());
}

export interface ActivationConsumptionCheck {
  existing: Record<string, unknown> | undefined;
  branchId: string;
  nowMs: number;
}

/**
 * Validates an existing `companies/{cid}/deviceActivations/{codeHash}` doc
 * inside the activation transaction (`TAS2-111`).
 *
 * Returns `"create"` if no activation doc exists yet (first use of a caller-
 * supplied or auto-minted code), or `"consume_existing"` if a pre-issued
 * unused activation doc is being redeemed.
 *
 * Throws:
 * - `already-exists` when the code was already consumed (`usedAt != null` or
 *   `status === "used"` or `status === "failed"`).
 * - `failed-precondition` when the code is expired, revoked, or bound to a
 *   different branch.
 */
export function validateActivationForConsume(
  options: ActivationConsumptionCheck
): "create" | "consume_existing" {
  const { existing, branchId, nowMs } = options;
  if (!existing) {
    return "create";
  }

  if (
    existing.usedAt != null ||
    existing.status === "used" ||
    existing.status === "failed"
  ) {
    throw new HttpsError(
      "already-exists",
      "Activation code has already been used."
    );
  }

  if (existing.status === "revoked") {
    throw new HttpsError(
      "failed-precondition",
      "Activation code has been revoked."
    );
  }

  const rawBranch = existing.branchId;
  if (typeof rawBranch === "string" && rawBranch.length > 0 && rawBranch !== branchId) {
    throw new HttpsError(
      "failed-precondition",
      "Activation code is bound to a different branch."
    );
  }

  const expiresAtMs = extractTimestampMs(existing.expiresAt);
  if (expiresAtMs !== null && expiresAtMs <= nowMs) {
    throw new HttpsError(
      "failed-precondition",
      "Activation code has expired."
    );
  }

  return "consume_existing";
}

function extractTimestampMs(value: unknown): number | null {
  if (typeof value === "number" && Number.isFinite(value)) {
    return value;
  }
  if (value instanceof Date) {
    return value.getTime();
  }
  if (
    typeof value === "object" &&
    value !== null &&
    "toMillis" in value &&
    typeof (value as { toMillis: unknown }).toMillis === "function"
  ) {
    return (value as { toMillis: () => number }).toMillis();
  }
  return null;
}
