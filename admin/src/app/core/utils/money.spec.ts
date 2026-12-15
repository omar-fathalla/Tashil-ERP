import {
  formatMilli,
  formatPiastres,
  formatPiastresForInput,
  parseMilli,
  parsePiastres,
} from './money';
import { isValidUlid, nextUlid } from './ulid';

describe('money & ulid utilities', () => {
  it('parses Western, Arabic-Indic, and Extended Arabic-Indic decimals into exact integer piastres', () => {
    expect(parsePiastres('')).toBe(0);
    expect(parsePiastres('12.5')).toBe(1250);
    expect(parsePiastres('19.99')).toBe(1999);
    expect(parsePiastres('١٢٫٥٠')).toBe(1250);
    expect(parsePiastres('۱٬۲۵۰٫۰۵')).toBe(125005);
    expect(parsePiastres('10.123')).toBeNull();
    expect(parsePiastres('-5')).toBeNull();
    expect(parsePiastres('abc')).toBeNull();

    expect(formatPiastres(125050)).toBe('1,250.50 ج.م');
    expect(formatPiastresForInput(2550)).toBe('25.50');
  });

  it('parses and formats integer quantityMilli cleanly', () => {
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
