const CROCKFORD_ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
const ULID_REGEX = /^[0-9A-HJKMNP-TV-Z]{26}$/;
const MAX_TIMESTAMP_MS = 0xffffffffffff;

const DECODE_MAP: Readonly<Record<string, number>> = Object.fromEntries(
  CROCKFORD_ALPHABET.split('').map((ch, idx) => [ch, idx]),
);

let lastTime = -1;
let lastRandom = '';

export function isValidUlid(value: string): boolean {
  if (!ULID_REGEX.test(value)) {
    return false;
  }
  const first = DECODE_MAP[value[0] ?? ''];
  return first !== undefined && first <= 7;
}

function encodeTimestamp(timestampMs: number): string {
  if (!Number.isInteger(timestampMs) || timestampMs < 0 || timestampMs > MAX_TIMESTAMP_MS) {
    throw new RangeError(`ULID timestamp out of range: ${timestampMs}`);
  }
  const chars = new Array<string>(10);
  let value = timestampMs;
  for (let i = 9; i >= 0; i--) {
    chars[i] = CROCKFORD_ALPHABET[value % 32]!;
    value = Math.floor(value / 32);
  }
  return chars.join('');
}

function encodeRandom16(bytes: Uint8Array): string {
  let bits = 0n;
  for (const b of bytes) {
    bits = (bits << 8n) | BigInt(b);
  }
  const chars = new Array<string>(16);
  for (let i = 15; i >= 0; i--) {
    chars[i] = CROCKFORD_ALPHABET[Number(bits & 31n)]!;
    bits >>= 5n;
  }
  return chars.join('');
}

function incrementCrockford16(encoded: string): string {
  const digits = encoded.split('').map((ch) => DECODE_MAP[ch]!);
  for (let i = digits.length - 1; i >= 0; i--) {
    if (digits[i]! < 31) {
      digits[i] = digits[i]! + 1;
      return digits.map((d) => CROCKFORD_ALPHABET[d]!).join('');
    }
    digits[i] = 0;
  }
  throw new Error('ULID random component overflow within the same millisecond');
}

/**
 * Monotonic ULID generator matching `functions/src/core/ulid.ts`.
 */
export function nextUlid(nowMs: number = Date.now()): string {
  const effectiveMs = Math.max(nowMs, lastTime);
  if (effectiveMs === lastTime && lastRandom.length === 16) {
    lastRandom = incrementCrockford16(lastRandom);
  } else {
    lastTime = effectiveMs;
    const bytes = new Uint8Array(10);
    globalThis.crypto.getRandomValues(bytes);
    lastRandom = encodeRandom16(bytes);
  }
  return `${encodeTimestamp(effectiveMs)}${lastRandom}`;
}
