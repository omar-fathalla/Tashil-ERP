import * as crypto from "node:crypto";

/**
 * Server-side PIN hashing format (core-schema §2.5):
 * `pbkdf2-sha256$<iterations>$<salt b64>$<hash b64>`
 */
export const PIN_REGEX = /^[0-9]{4,6}$/;
export const PIN_HASH_SCHEME = "pbkdf2-sha256";
export const PIN_ITERATIONS = 100_000;
export const PIN_MIN_ITERATIONS = 10_000;
export const PIN_MAX_ITERATIONS = 500_000;
const SALT_BYTES = 16;
const KEY_LENGTH = 32;

export interface PinApprovalSecret {
  /**
   * Public derivation parameters synced on `members/{id}.pinApprovalParams`:
   * `pbkdf2-sha256$<iterations>$<approvalSaltB64>` (contains NO secret).
   */
  readonly pinApprovalParams: string;
  /**
   * 32-byte base64 key stored ONLY in server-only
   * `companies/{cid}/memberApprovalSecrets/{memberId}` — never synced to
   * devices and never readable via Firestore rules.
   */
  readonly approvalKeyB64: string;
}

export function isValidPin(pin: string): boolean {
  return PIN_REGEX.test(pin);
}

export function hashPin(pin: string, salt?: Buffer): string {
  if (!isValidPin(pin)) {
    throw new Error("PIN must be 4 to 6 ASCII digits.");
  }
  const actualSalt = salt ?? crypto.randomBytes(SALT_BYTES);
  const derived = crypto.pbkdf2Sync(
    pin,
    actualSalt,
    PIN_ITERATIONS,
    KEY_LENGTH,
    "sha256"
  );
  return `${PIN_HASH_SCHEME}$${PIN_ITERATIONS}$${actualSalt.toString("base64")}$${derived.toString("base64")}`;
}

/**
 * Derives an independent PIN-based HMAC approval key using a separate random
 * `approvalSalt` so the offline `pinHash` synced to devices can NEVER be used
 * to forge server-verified Manager PIN Override proofs (`TAS2-44`).
 */
export function derivePinApprovalSecret(
  pin: string,
  options?: { readonly salt?: Buffer; readonly iterations?: number }
): PinApprovalSecret {
  if (!isValidPin(pin)) {
    throw new Error("PIN must be 4 to 6 ASCII digits.");
  }
  const iterations = options?.iterations ?? PIN_ITERATIONS;
  if (
    !Number.isInteger(iterations) ||
    iterations < PIN_MIN_ITERATIONS ||
    iterations > PIN_MAX_ITERATIONS
  ) {
    throw new Error("Invalid PBKDF2 iteration count.");
  }
  const actualSalt = options?.salt ?? crypto.randomBytes(SALT_BYTES);
  if (actualSalt.length === 0) {
    throw new Error("Approval salt must not be empty.");
  }
  const derived = crypto.pbkdf2Sync(
    pin,
    actualSalt,
    iterations,
    KEY_LENGTH,
    "sha256"
  );
  const pinApprovalParams = `${PIN_HASH_SCHEME}$${iterations}$${actualSalt.toString("base64")}`;
  return {
    pinApprovalParams,
    approvalKeyB64: derived.toString("base64"),
  };
}

/**
 * Re-derives the base64 32-byte approval key from a plaintext [pin] and its
 * public [pinApprovalParams] (`pbkdf2-sha256$<iterations>$<approvalSaltB64>`).
 */
export function derivePinApprovalKeyFromParams(
  pin: string,
  pinApprovalParams: string
): string | null {
  if (!isValidPin(pin)) return null;
  const parts = pinApprovalParams.split("$");
  if (parts.length !== 3) return null;
  const [scheme, iterStr, saltB64] = parts;
  if (scheme !== PIN_HASH_SCHEME) return null;
  const iterations = Number(iterStr);
  if (
    !Number.isInteger(iterations) ||
    iterations < PIN_MIN_ITERATIONS ||
    iterations > PIN_MAX_ITERATIONS
  ) {
    return null;
  }
  const salt = Buffer.from(saltB64!, "base64");
  if (salt.length === 0) return null;
  const derived = crypto.pbkdf2Sync(
    pin,
    salt,
    iterations,
    KEY_LENGTH,
    "sha256"
  );
  return derived.toString("base64");
}

export function verifyPin(pin: string, encodedHash: string): boolean {
  if (!isValidPin(pin)) return false;
  const parts = encodedHash.split("$");
  if (parts.length !== 4) return false;
  const [scheme, iterStr, saltB64, hashB64] = parts;
  if (scheme !== PIN_HASH_SCHEME) return false;

  const iterations = Number(iterStr);
  if (!Number.isInteger(iterations) || iterations < 10_000) return false;

  const salt = Buffer.from(saltB64!, "base64");
  const expected = Buffer.from(hashB64!, "base64");
  if (salt.length === 0 || expected.length === 0) return false;

  const derived = crypto.pbkdf2Sync(
    pin,
    salt,
    iterations,
    expected.length,
    "sha256"
  );
  if (derived.length !== expected.length) return false;
  return crypto.timingSafeEqual(derived, expected);
}
