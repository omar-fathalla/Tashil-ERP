import {
  formatBasisPointsForInput,
  formatMilli,
  formatPiastres,
  formatPiastresForInput,
  parseBasisPoints,
  parseMilli,
  parsePiastres,
} from './money';
import { isValidUlid, nextUlid } from './ulid';

describe('money & ulid utilities', () => {
  it('parses Western, Arabic-Indic, and Extended Arabic-Indic decimals into exact integer piastres', () => {
    expect(parsePiastres('')).toBeNull();
    expect(parsePiastres('   ')).toBeNull();
    expect(parsePiastres('0')).toBe(0);
    expect(parsePiastres('12.5')).toBe(1250);
    expect(parsePiastres('19.99')).toBe(1999);
    expect(parsePiastres('١٢٫٥٠')).toBe(1250);
    expect(parsePiastres('۱٬۲۵۰٫۰۵')).toBe(125005);
    expect(parsePiastres('10.123')).toBeNull();
    expect(parsePiastres('10.')).toBeNull();
    expect(parsePiastres('-5')).toBeNull();
    expect(parsePiastres('abc')).toBeNull();

    expect(formatPiastres(125050)).toBe('1,250.50 ج.م');
    expect(formatPiastres(parsePiastres('١٢٥٠٫٥')!)).toBe('1,250.50 ج.م');
    expect(formatPiastresForInput(2550)).toBe('25.50');
  });

  it('parses percentage strings (Western and Arabic digits) into integer basis points without floats', () => {
    expect(parseBasisPoints('14')).toBe(1400);
    expect(parseBasisPoints('١٤')).toBe(1400);
    expect(parseBasisPoints('١٤٫٢٥')).toBe(1425);
    expect(parseBasisPoints('0.5')).toBe(50);
    expect(parseBasisPoints('100')).toBe(10000);
    expect(parseBasisPoints('100.00')).toBe(10000);
    expect(parseBasisPoints('100.01')).toBeNull();
    expect(parseBasisPoints('14abc')).toBeNull();
    expect(parseBasisPoints('14.')).toBeNull();
    expect(parseBasisPoints('')).toBeNull();
    expect(parseBasisPoints('-5')).toBeNull();

    expect(formatBasisPointsForInput(1400)).toBe('14');
    expect(formatBasisPointsForInput(1450)).toBe('14.5');
    expect(formatBasisPointsForInput(1425)).toBe('14.25');
  });

  it('parses and formats integer quantityMilli cleanly', () => {
    expect(parseMilli('')).toBeNull();
    expect(parseMilli('2')).toBe(2000);
    expect(parseMilli('١٫٢٥')).toBe(1250);
    expect(parseMilli('0.005')).toBe(5);
    expect(parseMilli('1.2345')).toBeNull();
    expect(formatMilli(1250)).toBe('1.25');
    expect(formatMilli(2000)).toBe('2');
  });

  it('generates monotonic valid Crockford Base32 ULIDs', () => {
    const first = nextUlid(1_700_000_000_000);
    const second = nextUlid(1_700_000_000_000);
    expect(isValidUlid(first)).toBe(true);
    expect(isValidUlid(second)).toBe(true);
    expect(second > first).toBe(true);
    expect(isValidUlid('invalid-id')).toBe(false);
  });
});
