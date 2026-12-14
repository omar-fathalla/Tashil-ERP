import * as crypto from "node:crypto";

/**
 * Server-side PIN hashing format (core-schema §2.5):
 * `pbkdf2-sha256$<iterations>$<salt b64>$<hash b64>`
 */
export const PIN_REGEX = /^[0-9]{4,6}$/;
export const PIN_HASH_SCHEME = "pbkdf2-sha256";
export const PIN_ITERATIONS = 100_000;
const SALT_BYTES = 16;
const KEY_LENGTH = 32;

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
