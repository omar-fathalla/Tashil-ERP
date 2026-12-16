/**
 * Money, quantity, and VAT rounding math (core-schema §1.2–1.4).
 *
 * - Money: integer piastres (12.50 EGP = 1250). Never float.
 * - Quantities: integer thousandths (`quantityMilli`, 1.5 kg = 1500).
 * - Rates: basis points (14% = 1400).
 * - Rounding: half away from zero so returns are exact negatives of sales.
 */

export interface LinePriceInput {
  unitPrice: number;
  quantityMilli: number;
  lineDiscount?: number;
  vatRateBp: number;
  /**
   * Optional exact integer piastres gross for price-embedded scale barcode
   * lines (`core-schema §3.5`), keeping `unitPrice` as per-kg catalog price
   * and `quantityMilli` as derived weight for accurate stock deduction.
   */
  lineGrossOverride?: number;
}

export interface LinePriceResult {
  lineGross: number;
  lineNet: number;
  lineTax: number;
  lineTotal: number;
}

export interface InvoicePriceResult {
  lines: LinePriceResult[];
  allocatedInvoiceDiscounts: number[];
  subTotal: number;
  discount: number;
  tax: number;
  total: number;
}

function assertSafeInt(value: number, name: string): void {
  if (!Number.isSafeInteger(value)) {
    throw new RangeError(`${name} must be a safe integer, got ${value}`);
  }
}

/**
 * Exact integer multiplication + division (`(a * b) / denominator`) rounded to
 * nearest integer, half away from zero. Multiplies in BigInt before dividing
 * so large intermediate products never exceed IEEE-754 safe integer precision.
 */
export function roundMulDiv(a: number, b: number, denominator: number): number {
  assertSafeInt(a, "a");
  assertSafeInt(b, "b");
  assertSafeInt(denominator, "denominator");
  if (denominator <= 0) {
    throw new RangeError(`denominator must be > 0, got ${denominator}`);
  }
  const product = BigInt(a) * BigInt(b);
  if (product === 0n) return 0;

  const negative = product < 0n;
  const absNum = negative ? -product : product;
  const den = BigInt(denominator);
  const quotient = (absNum * 2n + den) / (den * 2n);
  const result = Number(negative ? -quotient : quotient);
  if (!Number.isSafeInteger(result)) {
    throw new RangeError(`roundMulDiv result overflows safe integer: ${result}`);
  }
  return result;
}

export function roundDiv(numerator: number, denominator: number): number {
  return roundMulDiv(numerator, 1, denominator);
}

export function computeLine(
  input: LinePriceInput,
  pricesIncludeVat: boolean
): LinePriceResult {
  const lineDiscount = input.lineDiscount ?? 0;
  assertSafeInt(input.unitPrice, "unitPrice");
  assertSafeInt(input.quantityMilli, "quantityMilli");
  assertSafeInt(lineDiscount, "lineDiscount");
  assertSafeInt(input.vatRateBp, "vatRateBp");
  if (input.vatRateBp < 0) {
    throw new RangeError(`vatRateBp must be >= 0, got ${input.vatRateBp}`);
  }

  if (input.lineGrossOverride !== undefined) {
    assertSafeInt(input.lineGrossOverride, "lineGrossOverride");
  }
  const lineGross =
    input.lineGrossOverride ??
    roundMulDiv(input.unitPrice, input.quantityMilli, 1000);
  const lineNet = lineGross - lineDiscount;
  const lineTax = pricesIncludeVat
    ? roundMulDiv(lineNet, input.vatRateBp, 10000 + input.vatRateBp)
    : roundMulDiv(lineNet, input.vatRateBp, 10000);
  const lineTotal = pricesIncludeVat ? lineNet : lineNet + lineTax;

  return { lineGross, lineNet, lineTax, lineTotal };
}

/**
 * Allocates an invoice-level discount proportionally across lines using
 * `roundDiv`, assigning any rounding remainder (1–2 piastres) to the line
 * with the largest `|preNet|` (first tie wins deterministically).
 */
export function allocateInvoiceDiscount(
  linePreNets: readonly number[],
  invoiceDiscount: number
): number[] {
  assertSafeInt(invoiceDiscount, "invoiceDiscount");
  if (linePreNets.length === 0) return [];
  if (invoiceDiscount === 0) return linePreNets.map(() => 0);

  let totalPreNet = 0;
  for (const net of linePreNets) {
    assertSafeInt(net, "linePreNet");
    totalPreNet += net;
  }
  if (totalPreNet === 0) {
    throw new RangeError("Cannot allocate invoiceDiscount across zero total");
  }

  const effectiveDiscount = totalPreNet < 0 ? -invoiceDiscount : invoiceDiscount;
  const effectiveTotal = totalPreNet < 0 ? -totalPreNet : totalPreNet;
  const allocated = linePreNets.map((net) =>
    roundMulDiv(effectiveDiscount, net, effectiveTotal)
  );
  const allocatedSum = allocated.reduce((acc, v) => acc + v, 0);
  const remainder = invoiceDiscount - allocatedSum;

  if (remainder !== 0) {
    let largestIdx = 0;
    let largestAbs = Math.abs(linePreNets[0]!);
    for (let i = 1; i < linePreNets.length; i++) {
      const candidateAbs = Math.abs(linePreNets[i]!);
      if (candidateAbs > largestAbs) {
        largestAbs = candidateAbs;
        largestIdx = i;
      }
    }
    allocated[largestIdx] = allocated[largestIdx]! + remainder;
  }

  return allocated;
}

export function computeInvoice(options: {
  lines: readonly LinePriceInput[];
  invoiceDiscount?: number;
  pricesIncludeVat: boolean;
}): InvoicePriceResult {
  const invoiceDiscount = options.invoiceDiscount ?? 0;
  assertSafeInt(invoiceDiscount, "invoiceDiscount");

  const lineGrosses = options.lines.map((line) => {
    assertSafeInt(line.unitPrice, "unitPrice");
    assertSafeInt(line.quantityMilli, "quantityMilli");
    if (line.lineGrossOverride !== undefined) {
      assertSafeInt(line.lineGrossOverride, "lineGrossOverride");
      return line.lineGrossOverride;
    }
    return roundMulDiv(line.unitPrice, line.quantityMilli, 1000);
  });

  const preNets = options.lines.map(
    (line, idx) => lineGrosses[idx]! - (line.lineDiscount ?? 0)
  );
  const allocatedInvoiceDiscounts = allocateInvoiceDiscount(
    preNets,
    invoiceDiscount
  );

  const computedLines: LinePriceResult[] = [];
  let subTotal = 0;
  let totalLineDiscounts = 0;
  let tax = 0;
  let total = 0;

  for (let i = 0; i < options.lines.length; i++) {
    const line = options.lines[i]!;
    const lineDiscount = line.lineDiscount ?? 0;
    const combinedDiscount = lineDiscount + allocatedInvoiceDiscounts[i]!;
    const computed = computeLine(
      {
        unitPrice: line.unitPrice,
        quantityMilli: line.quantityMilli,
        lineDiscount: combinedDiscount,
        vatRateBp: line.vatRateBp,
        lineGrossOverride: line.lineGrossOverride,
      },
      options.pricesIncludeVat
    );
    computedLines.push(computed);
    subTotal += computed.lineGross;
    totalLineDiscounts += lineDiscount;
    tax += computed.lineTax;
    total += computed.lineTotal;
  }

  return {
    lines: computedLines,
    allocatedInvoiceDiscounts,
    subTotal,
    discount: totalLineDiscounts + invoiceDiscount,
    tax,
    total,
  };
}
