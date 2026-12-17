/**
 * Integer-only currency (piastres), quantity (milli), and basis-points utilities
 * matching `lib/core/design/money.dart`. Never parses or converts via `double`.
 */

export function normalizeNumericInput(raw: string): string {
  let out = '';
  for (let i = 0; i < raw.length; i++) {
    const code = raw.charCodeAt(i);
    if (code >= 0x0660 && code <= 0x0669) {
      out += String.fromCharCode(0x30 + (code - 0x0660));
    } else if (code >= 0x06f0 && code <= 0x06f9) {
      out += String.fromCharCode(0x30 + (code - 0x06f0));
    } else if (code === 0x066b) {
      out += '.';
    } else if (code === 0x066c) {
      out += ',';
    } else {
      out += raw[i];
    }
  }
  return out;
}

/**
 * Parses a non-negative EGP string (at most 2 decimal places) into integer piastres
 * using integer math only (never `double`). Accepts Western and Arabic-Indic digits.
 * Returns `null` for empty or invalid input.
 */
export function parsePiastres(raw: string): number | null {
  const cleaned = normalizeNumericInput(raw).trim().replaceAll(',', '');
  if (cleaned.length === 0) {
    return null;
  }
  const match = /^(\d{0,12})(?:\.(\d{0,2}))?$/.exec(cleaned);
  if (!match) {
    return null;
  }
  const wholeStr = match[1] ?? '';
  const fracStr = match[2] ?? '';
  if (wholeStr.length === 0 && fracStr.length === 0) {
    return null;
  }
  if (cleaned.includes('.') && fracStr.length === 0) {
    return null;
  }
  const whole = wholeStr.length === 0 ? 0 : Number.parseInt(wholeStr, 10);
  const frac = fracStr.length === 0 ? 0 : Number.parseInt(fracStr.padEnd(2, '0'), 10);
  if (!Number.isSafeInteger(whole) || !Number.isSafeInteger(frac)) {
    return null;
  }
  const total = whole * 100 + frac;
  return Number.isSafeInteger(total) ? total : null;
}

/**
 * Parses a percentage string (`0` to `100`, at most 2 decimal places) into integer
 * basis points (`0..10000`) using integer math only. Accepts Western and Arabic-Indic digits.
 */
export function parseBasisPoints(raw: string): number | null {
  const cleaned = normalizeNumericInput(raw).trim();
  if (cleaned.length === 0) {
    return null;
  }
  const match = /^(\d{1,3})(?:\.(\d{0,2}))?$/.exec(cleaned);
  if (!match) {
    return null;
  }
  if (cleaned.includes('.') && (match[2] ?? '').length === 0) {
    return null;
  }
  const whole = Number.parseInt(match[1]!, 10);
  const fracStr = match[2] ?? '';
  const frac = fracStr.length === 0 ? 0 : Number.parseInt(fracStr.padEnd(2, '0'), 10);
  const bp = whole * 100 + frac;
  return bp >= 0 && bp <= 10000 ? bp : null;
}

export function formatBasisPointsForInput(basisPoints: number): string {
  const safe = Math.max(0, Math.min(10000, Math.trunc(basisPoints)));
  const whole = Math.trunc(safe / 100);
  const frac = safe % 100;
  if (frac === 0) {
    return String(whole);
  }
  const fracStr = String(frac).padStart(2, '0').replace(/0+$/, '');
  return `${whole}.${fracStr}`;
}

export function formatPiastresAmount(piastres: number): string {
  const safe = Math.trunc(piastres);
  const negative = safe < 0;
  const abs = Math.abs(safe);
  const pounds = Math.trunc(abs / 100);
  const cents = String(abs % 100).padStart(2, '0');
  const grouped = String(pounds).replaceAll(/\B(?=(\d{3})+(?!\d))/g, ',');
  return `${negative ? '-' : ''}${grouped}.${cents}`;
}

export function formatPiastres(piastres: number): string {
  return `${formatPiastresAmount(piastres)} ج.م`;
}

export function formatPiastresForInput(piastres: number): string {
  const safe = Math.max(0, Math.trunc(piastres));
  const pounds = Math.trunc(safe / 100);
  const cents = String(safe % 100).padStart(2, '0');
  return `${pounds}.${cents}`;
}

/**
 * Parses a non-negative quantity string (up to 3 decimal places) into integer thousandths (`milli`).
 */
export function parseMilli(raw: string): number | null {
  const cleaned = normalizeNumericInput(raw).trim().replaceAll(',', '');
  if (cleaned.length === 0) {
    return null;
  }
  const match = /^(\d{0,9})(?:\.(\d{0,3}))?$/.exec(cleaned);
  if (!match) {
    return null;
  }
  const wholeStr = match[1] ?? '';
  const fracStr = match[2] ?? '';
  if (wholeStr.length === 0 && fracStr.length === 0) {
    return null;
  }
  if (cleaned.includes('.') && fracStr.length === 0) {
    return null;
  }
  const whole = wholeStr.length === 0 ? 0 : Number.parseInt(wholeStr, 10);
  const frac = fracStr.length === 0 ? 0 : Number.parseInt(fracStr.padEnd(3, '0'), 10);
  const total = whole * 1000 + frac;
  return Number.isSafeInteger(total) ? total : null;
}

export function formatMilli(quantityMilli: number): string {
  const safe = Math.trunc(quantityMilli);
  const negative = safe < 0;
  const abs = Math.abs(safe);
  const whole = Math.trunc(abs / 1000);
  const frac = abs % 1000;
  const sign = negative ? '-' : '';
  if (frac === 0) {
    return `${sign}${whole}`;
  }
  const fracStr = String(frac).padStart(3, '0').replace(/0+$/, '');
  return `${sign}${whole}.${fracStr}`;
}

/**
 * Exact integer `(a * b) / denom` rounded half away from zero (`core-schema §1.4`).
 * Uses `BigInt` to match Dart (`lib/core/money/money_math.dart`) and Cloud Functions
 * (`functions/src/core/money.ts`) without floating-point drift.
 */
export function roundMulDiv(a: number, b: number, denom: number): number {
  const safeDenom = Math.trunc(denom);
  if (safeDenom <= 0) {
    throw new RangeError(`roundMulDiv denom must be > 0, got ${denom}`);
  }
  const numerator = BigInt(Math.trunc(a)) * BigInt(Math.trunc(b));
  const d = BigInt(safeDenom);
  const half = d / 2n;
  const negative = numerator < 0n;
  const absNum = negative ? -numerator : numerator;
  const rounded = (absNum + half) / d;
  return Number(negative ? -rounded : rounded);
}
