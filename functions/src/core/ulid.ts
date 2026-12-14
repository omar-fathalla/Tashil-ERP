import * as crypto from "node:crypto";

/** Crockford Base32 alphabet (excludes I, L, O, U). */
export const CROCKFORD_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
export const ULID_REGEX = /^[0-9A-HJKMNP-TV-Z]{26}$/;
const MAX_TIMESTAMP_MS = 0xffffffffffff; // 2^48 - 1 (281474976710655)

const DECODE_MAP: Readonly<Record<string, number>> = Object.fromEntries(
  CROCKFORD_ALPHABET.split("").map((ch, idx) => [ch, idx])
);

export function isValidUlid(value: string): boolean {
  if (!ULID_REGEX.test(value)) return false;
  // First Crockford char encodes the top 3 bits of the 48-bit timestamp (0..7).
  const first = DECODE_MAP[value[0] ?? ""];
  return first !== undefined && first <= 7;
}

export function extractUlidTimestampMs(ulid: string): number {
  if (!isValidUlid(ulid)) {
    throw new Error(`Invalid ULID: ${ulid}`);
  }
  let ms = 0;
  for (let i = 0; i < 10; i++) {
    const ch = ulid[i]!;
    const digit = DECODE_MAP[ch]!;
    ms = ms * 32 + digit;
  }
  return ms;
}

export function encodeTimestamp(timestampMs: number): string {
  if (
    !Number.isInteger(timestampMs) ||
    timestampMs < 0 ||
    timestampMs > MAX_TIMESTAMP_MS
  ) {
    throw new RangeError(`ULID timestamp out of range: ${timestampMs}`);
  }
  const chars = new Array<string>(10);
  let value = timestampMs;
  for (let i = 9; i >= 0; i--) {
    chars[i] = CROCKFORD_ALPHABET[value % 32]!;
    value = Math.floor(value / 32);
  }
  return chars.join("");
}

function encodeRandom16(bytes: Uint8Array): string {
  // 10 random bytes = 80 bits -> 16 Crockford Base32 characters (5 bits each).
  if (bytes.length !== 10) {
    throw new RangeError(`Expected 10 random bytes, got ${bytes.length}`);
  }
  let bits = 0n;
  for (const b of bytes) {
    bits = (bits << 8n) | BigInt(b);
  }
  const chars = new Array<string>(16);
  for (let i = 15; i >= 0; i--) {
    chars[i] = CROCKFORD_ALPHABET[Number(bits & 31n)]!;
    bits >>= 5n;
  }
  return chars.join("");
}

function incrementCrockford16(encoded: string): string {
  const digits = encoded.split("").map((ch) => DECODE_MAP[ch]!);
  for (let i = digits.length - 1; i >= 0; i--) {
    if (digits[i]! < 31) {
      digits[i] = digits[i]! + 1;
      return digits.map((d) => CROCKFORD_ALPHABET[d]!).join("");
    }
    digits[i] = 0;
  }
  throw new Error("ULID random component overflow within the same millisecond");
}

/**
 * Monotonic ULID generator (core-schema §1.1, sync-strategy §10).
 * Guarantees strictly increasing ULIDs even when the wall clock moves backwards.
 */
export class UlidFactory {
  private lastMs: number;
  private lastRandom: string | null = null;
  private readonly now: () => number;
  private readonly randomBytes: (size: number) => Uint8Array;

  constructor(options?: {
    initialLastMs?: number;
    now?: () => number;
    randomBytes?: (size: number) => Uint8Array;
  }) {
    this.lastMs = options?.initialLastMs ?? -1;
    this.now = options?.now ?? (() => Date.now());
    this.randomBytes =
      options?.randomBytes ?? ((size) => crypto.randomBytes(size));
  }

  next(explicitMs?: number): string {
    const currentMs = explicitMs ?? this.now();
    if (currentMs > this.lastMs) {
      this.lastMs = currentMs;
      this.lastRandom = encodeRandom16(this.randomBytes(10));
    } else if (this.lastRandom === null) {
      this.lastRandom = encodeRandom16(this.randomBytes(10));
    } else {
      this.lastRandom = incrementCrockford16(this.lastRandom);
    }
    return `${encodeTimestamp(this.lastMs)}${this.lastRandom}`;
  }
}

const defaultFactory = new UlidFactory();

export function nextUlid(): string {
  return defaultFactory.next();
}
