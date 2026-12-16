/// Money, quantity, and VAT rounding math (core-schema §1.2–1.4).
///
/// - Money: integer piastres (12.50 EGP = `1250`). Never `double`.
/// - Quantities: integer thousandths (`quantityMilli`, 1.5 kg = `1500`).
/// - Rates: basis points (`14%` = `1400`).
/// - Rounding: half away from zero so returns are exact negatives of sales.
///
/// Tested against `shared/test-vectors/money.json` alongside
/// `functions/src/core/money.ts`.
library;

class LinePriceInput {
  const new({
    required this.unitPrice,
    required this.quantityMilli,
    required this.vatRateBp,
    this.lineDiscount = 0,
    this.lineGrossOverride,
  });

  final int unitPrice;
  final int quantityMilli;
  final int lineDiscount;
  final int vatRateBp;

  /// Optional exact integer piastres gross for price-embedded scale barcode
  /// lines (`core-schema §3.5`), keeping `unitPrice` as the per-kg catalog
  /// price and `quantityMilli` as derived weight for accurate stock deduction.
  final int? lineGrossOverride;
}

class LinePriceResult {
  const new({
    required this.lineGross,
    required this.lineNet,
    required this.lineTax,
    required this.lineTotal,
  });

  final int lineGross;
  final int lineNet;
  final int lineTax;
  final int lineTotal;
}

class InvoicePriceResult {
  const new({
    required this.lines,
    required this.allocatedInvoiceDiscounts,
    required this.subTotal,
    required this.discount,
    required this.tax,
    required this.total,
  });

  final List<LinePriceResult> lines;
  final List<int> allocatedInvoiceDiscounts;
  final int subTotal;
  final int discount;
  final int tax;
  final int total;
}

/// Exact integer multiplication + division (`(a * b) / denominator`) rounded
/// to nearest integer, half away from zero.
///
/// Multiplies in [BigInt] BEFORE dividing so large intermediate products
/// (`unitPrice * quantityMilli`, `lineNet * vatRateBp`,
/// `invoiceDiscount * net`)
/// never overflow 64-bit signed `int`.
int roundMulDiv(int a, int b, int denominator) {
  if (denominator <= 0) {
    throw RangeError.value(denominator, 'denominator', 'must be > 0');
  }
  final product = BigInt.from(a) * BigInt.from(b);
  if (product == BigInt.zero) return 0;

  final negative = product.isNegative;
  final absNum = product.abs();
  final den = BigInt.from(denominator);
  final two = BigInt.two;
  final quotient = (absNum * two + den) ~/ (den * two);
  return (negative ? -quotient : quotient).toInt();
}

/// Exact integer division rounded to nearest integer, half away from zero.
int roundDiv(int numerator, int denominator) =>
    roundMulDiv(numerator, 1, denominator);

/// Computes single-line gross, net, VAT, and total in integer piastres.
LinePriceResult computeLine(
  LinePriceInput input, {
  required bool pricesIncludeVat,
}) {
  if (input.vatRateBp < 0) {
    throw RangeError.value(input.vatRateBp, 'vatRateBp', 'must be >= 0');
  }

  final lineGross =
      input.lineGrossOverride ??
      roundMulDiv(input.unitPrice, input.quantityMilli, 1000);
  final lineNet = lineGross - input.lineDiscount;
  final lineTax = pricesIncludeVat
      ? roundMulDiv(lineNet, input.vatRateBp, 10000 + input.vatRateBp)
      : roundMulDiv(lineNet, input.vatRateBp, 10000);
  final lineTotal = pricesIncludeVat ? lineNet : lineNet + lineTax;

  return LinePriceResult(
    lineGross: lineGross,
    lineNet: lineNet,
    lineTax: lineTax,
    lineTotal: lineTotal,
  );
}

/// Allocates an invoice-level discount proportionally across [linePreNets]
/// using [roundDiv], assigning any rounding remainder (1–2 piastres) to the
/// line with the largest `abs(preNet)` (first tie wins deterministically).
List<int> allocateInvoiceDiscount(List<int> linePreNets, int invoiceDiscount) {
  if (linePreNets.isEmpty) return const [];
  if (invoiceDiscount == 0) return List<int>.filled(linePreNets.length, 0);

  var totalPreNet = 0;
  for (final net in linePreNets) {
    totalPreNet += net;
  }
  if (totalPreNet == 0) {
    throw RangeError('Cannot allocate invoiceDiscount across zero total');
  }

  final effectiveDiscount = totalPreNet < 0
      ? -invoiceDiscount
      : invoiceDiscount;
  final effectiveTotal = totalPreNet < 0 ? -totalPreNet : totalPreNet;
  final allocated = [
    for (final net in linePreNets)
      roundMulDiv(effectiveDiscount, net, effectiveTotal),
  ];
  var allocatedSum = 0;
  for (final a in allocated) {
    allocatedSum += a;
  }
  final remainder = invoiceDiscount - allocatedSum;

  if (remainder != 0) {
    var largestIdx = 0;
    var largestAbs = linePreNets[0].abs();
    for (var i = 1; i < linePreNets.length; i++) {
      final candidateAbs = linePreNets[i].abs();
      if (candidateAbs > largestAbs) {
        largestAbs = candidateAbs;
        largestIdx = i;
      }
    }
    allocated[largestIdx] = allocated[largestIdx] + remainder;
  }

  return allocated;
}

/// Computes all invoice lines and totals per core-schema §1.4 (`totals` = sum
/// of lines).
InvoicePriceResult computeInvoice({
  required List<LinePriceInput> lines,
  required bool pricesIncludeVat,
  int invoiceDiscount = 0,
}) {
  final lineGrosses = [
    for (final line in lines)
      line.lineGrossOverride ??
          roundMulDiv(line.unitPrice, line.quantityMilli, 1000),
  ];
  final preNets = [
    for (var i = 0; i < lines.length; i++)
      lineGrosses[i] - lines[i].lineDiscount,
  ];
  final allocatedDiscounts = allocateInvoiceDiscount(preNets, invoiceDiscount);

  final computedLines = <LinePriceResult>[];
  var subTotal = 0;
  var totalLineDiscounts = 0;
  var tax = 0;
  var total = 0;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final computed = computeLine(
      LinePriceInput(
        unitPrice: line.unitPrice,
        quantityMilli: line.quantityMilli,
        lineDiscount: line.lineDiscount + allocatedDiscounts[i],
        vatRateBp: line.vatRateBp,
        lineGrossOverride: line.lineGrossOverride,
      ),
      pricesIncludeVat: pricesIncludeVat,
    );
    computedLines.add(computed);
    subTotal += computed.lineGross;
    totalLineDiscounts += line.lineDiscount;
    tax += computed.lineTax;
    total += computed.lineTotal;
  }

  return InvoicePriceResult(
    lines: computedLines,
    allocatedInvoiceDiscounts: allocatedDiscounts,
    subTotal: subTotal,
    discount: totalLineDiscounts + invoiceDiscount,
    tax: tax,
    total: total,
  );
}
