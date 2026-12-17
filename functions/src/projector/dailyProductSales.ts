import { roundMulDiv } from "../core/money";
import { isValidUlid } from "../core/ulid";
import {
  buildDailySummaryAppliedDocId,
  buildDailySummaryId,
  formatBusinessDayIso,
  formatCairoBusinessDay,
} from "./dailySummary";
import { PermanentProjectionError } from "./errorClassification";
import type { DocumentProjectionContext } from "./registry";

/**
 * Pure per-product daily delta derived from a `sales` or `saleReturns` document
 * (`TAS2-28`, `docs/plan/steps/15-reports-bigquery.md`).
 *
 * All quantities are integer thousandths (`*Milli`) and all money fields are
 * integer piastres. Sums across all lines of a document reconcile identically
 * to `dailySummaries` (`salesTotal`, `returnsTotal`, `taxTotal`, `costTotal`,
 * `grossProfit`) even when an invoice-level discount is applied.
 */
export interface DerivedDailyProductSaleLineDelta {
  readonly docKey: string; // `${branchId}_${businessDay}_${productId}`
  readonly productId: string;
  readonly productName: string;
  readonly soldQuantityMilliDelta: number;
  readonly returnedQuantityMilliDelta: number;
  readonly salesLineCountDelta: number;
  readonly returnsLineCountDelta: number;
  readonly salesTotalDelta: number;
  readonly returnsTotalDelta: number;
  readonly salesTaxTotalDelta: number;
  readonly returnsTaxTotalDelta: number;
  readonly salesCostTotalDelta: number;
  readonly returnsCostTotalDelta: number;
}

export interface DerivedDailyProductSalesDelta {
  readonly summaryId: string;
  readonly appliedDocId: string;
  readonly branchId: string;
  readonly businessDay: string;
  readonly day: string;
  readonly collection: "sales" | "saleReturns";
  readonly docId: string;
  readonly lines: readonly DerivedDailyProductSaleLineDelta[];
}

export interface DailyProductSaleAccumulator {
  readonly id: string;
  readonly branchId: string;
  readonly businessDay: string;
  readonly day: string;
  readonly productId: string;
  productName: string;
  soldQuantityMilli: number;
  returnedQuantityMilli: number;
  netQuantityMilli: number;
  salesLineCount: number;
  returnsLineCount: number;
  salesTotal: number;
  returnsTotal: number;
  netSalesTotal: number;
  salesTaxTotal: number;
  returnsTaxTotal: number;
  taxTotal: number;
  netRevenueExVat: number;
  salesCostTotal: number;
  returnsCostTotal: number;
  costTotal: number;
  grossProfit: number;
  revision: number;
}

export function buildDailyProductSaleId(
  branchId: string,
  businessDay: string,
  productId: string
): string {
  return `${branchId}_${businessDay}_${productId}`;
}

function asNonNegInt(value: unknown, fallback = 0): number {
  if (typeof value === "number" && Number.isSafeInteger(value) && value >= 0) {
    return value;
  }
  return fallback;
}

function asAnyInt(value: unknown, fallback = 0): number {
  if (typeof value === "number" && Number.isSafeInteger(value)) {
    return value;
  }
  return fallback;
}

function extractLines(
  data: Record<string, unknown>
): Array<Record<string, unknown>> {
  const raw = data.items !== undefined ? data.items : data.lines;
  if (!Array.isArray(raw)) return [];
  const out: Array<Record<string, unknown>> = [];
  for (const entry of raw) {
    if (typeof entry === "object" && entry !== null && !Array.isArray(entry)) {
      out.push(entry as Record<string, unknown>);
    }
  }
  return out;
}

function computeLineCost(line: Record<string, unknown>): number {
  const baseQty =
    typeof line.baseQuantityMilli === "number" &&
    Number.isSafeInteger(line.baseQuantityMilli) &&
    line.baseQuantityMilli > 0
      ? line.baseQuantityMilli
      : typeof line.quantityMilli === "number" &&
          Number.isSafeInteger(line.quantityMilli) &&
          line.quantityMilli > 0
        ? line.quantityMilli
        : 0;
  if (baseQty <= 0) return 0;

  if (
    typeof line.unitCost === "number" &&
    Number.isSafeInteger(line.unitCost) &&
    line.unitCost >= 0
  ) {
    return roundMulDiv(baseQty, line.unitCost, 1000);
  }
  const saleQty =
    typeof line.quantityMilli === "number" &&
    Number.isSafeInteger(line.quantityMilli) &&
    line.quantityMilli > 0
      ? line.quantityMilli
      : baseQty;
  if (
    typeof line.costPrice === "number" &&
    Number.isSafeInteger(line.costPrice) &&
    line.costPrice >= 0
  ) {
    return roundMulDiv(saleQty, line.costPrice, 1000);
  }
  return 0;
}

/**
 * Proportionally allocates an integer `delta` across `weights` using exact
 * `roundMulDiv` with deterministic remainder assignment to the largest weight
 * (tie-broken by first index). Guarantees `sum(result) === delta`.
 */
export function allocateIntegerDelta(
  delta: number,
  weights: readonly number[]
): number[] {
  const n = weights.length;
  if (n === 0) return [];
  if (delta === 0) return new Array<number>(n).fill(0);

  let totalWeight = 0;
  let maxIdx = 0;
  let maxWeight = -1;
  for (let i = 0; i < n; i++) {
    const w = Math.max(0, Math.trunc(weights[i]!));
    totalWeight += w;
    if (w > maxWeight) {
      maxWeight = w;
      maxIdx = i;
    }
  }

  const effectiveWeights =
    totalWeight > 0 ? weights.map((w) => Math.max(0, Math.trunc(w))) : new Array<number>(n).fill(1);
  const denom = totalWeight > 0 ? totalWeight : n;
  const targetMaxIdx = totalWeight > 0 ? maxIdx : 0;

  const shares = new Array<number>(n).fill(0);
  let assigned = 0;
  for (let i = 0; i < n; i++) {
    const share = roundMulDiv(delta, effectiveWeights[i]!, denom);
    shares[i] = share;
    assigned += share;
  }
  const remainder = delta - assigned;
  if (remainder !== 0) {
    shares[targetMaxIdx] = shares[targetMaxIdx]! + remainder;
  }
  return shares;
}

interface ParsedLine {
  readonly productId: string;
  readonly productName: string;
  readonly baseQtyMilli: number;
  readonly lineTotal: number;
  readonly lineTax: number;
  readonly lineCost: number;
}

/**
 * Derives per-product daily sales/return deltas for `dailyProductSales`.
 * Reconciles line totals & tax to document-level `total` & `tax` when
 * invoice-level discounts exist.
 */
export function deriveDailyProductSalesDeltaForDocument(
  ctx: DocumentProjectionContext
): DerivedDailyProductSalesDelta | null {
  if (ctx.collection !== "sales" && ctx.collection !== "saleReturns") {
    return null;
  }

  const branchId =
    typeof ctx.data.branchId === "string" ? ctx.data.branchId.trim() : "";
  if (!isValidUlid(branchId)) {
    throw new PermanentProjectionError(
      `Document ${ctx.collection}/${ctx.docId} has invalid branchId "${branchId}" for dailyProductSales.`
    );
  }

  const rawLines = extractLines(ctx.data);
  if (rawLines.length === 0) {
    return null;
  }

  const parsed: ParsedLine[] = [];
  let skippedTotalSum = 0;
  let skippedTaxSum = 0;
  for (const line of rawLines) {
    const productId =
      typeof line.productId === "string" ? line.productId.trim() : "";
    const lineTax = asNonNegInt(line.lineTax, 0);
    const lineTotal = asNonNegInt(
      line.lineTotal,
      asNonNegInt(line.lineNet, 0) + lineTax
    );
    if (!productId) {
      skippedTotalSum += lineTotal;
      skippedTaxSum += lineTax;
      continue;
    }
    if (!isValidUlid(productId)) {
      throw new PermanentProjectionError(
        `Document ${ctx.collection}/${ctx.docId} has invalid productId "${productId}" for dailyProductSales.`
      );
    }
    const productName =
      typeof line.productName === "string" && line.productName.trim().length > 0
        ? line.productName.trim()
        : productId;
    const baseQtyMilli = asNonNegInt(
      line.baseQuantityMilli,
      asNonNegInt(line.quantityMilli, 0)
    );
    const lineCost = computeLineCost(line);
    parsed.push({
      productId,
      productName,
      baseQtyMilli,
      lineTotal,
      lineTax,
      lineCost,
    });
  }

  if (parsed.length === 0) {
    return null;
  }

  const rawTotalSum = parsed.reduce((s, l) => s + l.lineTotal, 0);
  const rawTaxSum = parsed.reduce((s, l) => s + l.lineTax, 0);
  const docTotal = asNonNegInt(ctx.data.total, rawTotalSum + skippedTotalSum);
  const docTax = asNonNegInt(ctx.data.tax, rawTaxSum + skippedTaxSum);
  const effectiveDocTotal = docTotal - skippedTotalSum;
  const effectiveDocTax = docTax - skippedTaxSum;
  const weights = parsed.map((l) => l.lineTotal);
  const totalAdjustments = allocateIntegerDelta(
    effectiveDocTotal - rawTotalSum,
    weights
  );
  const taxAdjustments = allocateIntegerDelta(
    effectiveDocTax - rawTaxSum,
    weights
  );

  const businessDay = formatCairoBusinessDay(ctx.occurredAtMs);
  const day = formatBusinessDayIso(businessDay);
  const summaryId = buildDailySummaryId(branchId, businessDay);
  const appliedDocId = buildDailySummaryAppliedDocId(ctx.collection, ctx.docId);

  const isSale = ctx.collection === "sales";
  const byProduct = new Map<
    string,
    {
      productId: string;
      productName: string;
      soldQty: number;
      returnedQty: number;
      salesLines: number;
      returnLines: number;
      salesTotal: number;
      returnsTotal: number;
      salesTax: number;
      returnsTax: number;
      salesCost: number;
      returnsCost: number;
    }
  >();

  for (let i = 0; i < parsed.length; i++) {
    const l = parsed[i]!;
    const adjTotal = l.lineTotal + totalAdjustments[i]!;
    const adjTax = l.lineTax + taxAdjustments[i]!;
    let acc = byProduct.get(l.productId);
    if (!acc) {
      acc = {
        productId: l.productId,
        productName: l.productName,
        soldQty: 0,
        returnedQty: 0,
        salesLines: 0,
        returnLines: 0,
        salesTotal: 0,
        returnsTotal: 0,
        salesTax: 0,
        returnsTax: 0,
        salesCost: 0,
        returnsCost: 0,
      };
      byProduct.set(l.productId, acc);
    } else if (l.productName && l.productName !== l.productId) {
      acc.productName = l.productName;
    }

    if (isSale) {
      acc.soldQty += l.baseQtyMilli;
      acc.salesLines += 1;
      acc.salesTotal += adjTotal;
      acc.salesTax += adjTax;
      acc.salesCost += l.lineCost;
    } else {
      acc.returnedQty += l.baseQtyMilli;
      acc.returnLines += 1;
      acc.returnsTotal += adjTotal;
      acc.returnsTax += adjTax;
      acc.returnsCost += l.lineCost;
    }
  }

  const lines: DerivedDailyProductSaleLineDelta[] = Array.from(
    byProduct.values()
  ).map((a) => ({
    docKey: buildDailyProductSaleId(branchId, businessDay, a.productId),
    productId: a.productId,
    productName: a.productName,
    soldQuantityMilliDelta: a.soldQty,
    returnedQuantityMilliDelta: a.returnedQty,
    salesLineCountDelta: a.salesLines,
    returnsLineCountDelta: a.returnLines,
    salesTotalDelta: a.salesTotal,
    returnsTotalDelta: a.returnsTotal,
    salesTaxTotalDelta: a.salesTax,
    returnsTaxTotalDelta: a.returnsTax,
    salesCostTotalDelta: a.salesCost,
    returnsCostTotalDelta: a.returnsCost,
  }));

  return {
    summaryId,
    appliedDocId,
    branchId,
    businessDay,
    day,
    collection: ctx.collection,
    docId: ctx.docId,
    lines,
  };
}

export function parseDailyProductSaleDoc(
  docKey: string,
  branchId: string,
  businessDay: string,
  productId: string,
  fallbackName: string,
  raw?: Record<string, unknown>
): DailyProductSaleAccumulator {
  const day = formatBusinessDayIso(businessDay);
  if (!raw) {
    return {
      id: docKey,
      branchId,
      businessDay,
      day,
      productId,
      productName: fallbackName,
      soldQuantityMilli: 0,
      returnedQuantityMilli: 0,
      netQuantityMilli: 0,
      salesLineCount: 0,
      returnsLineCount: 0,
      salesTotal: 0,
      returnsTotal: 0,
      netSalesTotal: 0,
      salesTaxTotal: 0,
      returnsTaxTotal: 0,
      taxTotal: 0,
      netRevenueExVat: 0,
      salesCostTotal: 0,
      returnsCostTotal: 0,
      costTotal: 0,
      grossProfit: 0,
      revision: 0,
    };
  }

  const soldQuantityMilli = asAnyInt(raw.soldQuantityMilli, 0);
  const returnedQuantityMilli = asAnyInt(raw.returnedQuantityMilli, 0);
  const salesTotal = asAnyInt(raw.salesTotal, 0);
  const returnsTotal = asAnyInt(raw.returnsTotal, 0);
  const netSalesTotal = asAnyInt(raw.netSalesTotal, salesTotal - returnsTotal);
  const salesTaxTotal = asAnyInt(raw.salesTaxTotal, 0);
  const returnsTaxTotal = asAnyInt(raw.returnsTaxTotal, 0);
  const taxTotal = asAnyInt(raw.taxTotal, salesTaxTotal - returnsTaxTotal);
  const netRevenueExVat = asAnyInt(
    raw.netRevenueExVat,
    netSalesTotal - taxTotal
  );
  const salesCostTotal = asAnyInt(raw.salesCostTotal, 0);
  const returnsCostTotal = asAnyInt(raw.returnsCostTotal, 0);
  const costTotal = asAnyInt(raw.costTotal, salesCostTotal - returnsCostTotal);

  return {
    id: docKey,
    branchId: typeof raw.branchId === "string" ? raw.branchId : branchId,
    businessDay:
      typeof raw.businessDay === "string" ? raw.businessDay : businessDay,
    day: typeof raw.day === "string" ? raw.day : day,
    productId: typeof raw.productId === "string" ? raw.productId : productId,
    productName:
      typeof raw.productName === "string" && raw.productName.length > 0
        ? raw.productName
        : fallbackName,
    soldQuantityMilli,
    returnedQuantityMilli,
    netQuantityMilli: asAnyInt(
      raw.netQuantityMilli,
      soldQuantityMilli - returnedQuantityMilli
    ),
    salesLineCount: asAnyInt(raw.salesLineCount, 0),
    returnsLineCount: asAnyInt(raw.returnsLineCount, 0),
    salesTotal,
    returnsTotal,
    netSalesTotal,
    salesTaxTotal,
    returnsTaxTotal,
    taxTotal,
    netRevenueExVat,
    salesCostTotal,
    returnsCostTotal,
    costTotal,
    grossProfit: asAnyInt(raw.grossProfit, netRevenueExVat - costTotal),
    revision: asAnyInt(raw.revision, 0),
  };
}

export function applyDailyProductSaleLineDelta(
  acc: DailyProductSaleAccumulator,
  line: DerivedDailyProductSaleLineDelta
): void {
  if (line.productName && line.productName !== line.productId) {
    acc.productName = line.productName;
  }
  acc.soldQuantityMilli += line.soldQuantityMilliDelta;
  acc.returnedQuantityMilli += line.returnedQuantityMilliDelta;
  acc.netQuantityMilli = acc.soldQuantityMilli - acc.returnedQuantityMilli;
  acc.salesLineCount += line.salesLineCountDelta;
  acc.returnsLineCount += line.returnsLineCountDelta;

  acc.salesTotal += line.salesTotalDelta;
  acc.returnsTotal += line.returnsTotalDelta;
  acc.netSalesTotal = acc.salesTotal - acc.returnsTotal;

  acc.salesTaxTotal += line.salesTaxTotalDelta;
  acc.returnsTaxTotal += line.returnsTaxTotalDelta;
  acc.taxTotal = acc.salesTaxTotal - acc.returnsTaxTotal;

  acc.netRevenueExVat = acc.netSalesTotal - acc.taxTotal;
  acc.salesCostTotal += line.salesCostTotalDelta;
  acc.returnsCostTotal += line.returnsCostTotalDelta;
  acc.costTotal = acc.salesCostTotal - acc.returnsCostTotal;
  acc.grossProfit = acc.netRevenueExVat - acc.costTotal;
}

export function buildDailyProductSaleDocPayload(
  acc: DailyProductSaleAccumulator,
  companyId: string
): Record<string, unknown> {
  return {
    id: acc.id,
    companyId,
    branchId: acc.branchId,
    businessDay: acc.businessDay,
    day: acc.day,
    productId: acc.productId,
    productName: acc.productName,
    soldQuantityMilli: acc.soldQuantityMilli,
    returnedQuantityMilli: acc.returnedQuantityMilli,
    netQuantityMilli: acc.netQuantityMilli,
    salesLineCount: acc.salesLineCount,
    returnsLineCount: acc.returnsLineCount,
    salesTotal: acc.salesTotal,
    returnsTotal: acc.returnsTotal,
    netSalesTotal: acc.netSalesTotal,
    salesTaxTotal: acc.salesTaxTotal,
    returnsTaxTotal: acc.returnsTaxTotal,
    taxTotal: acc.taxTotal,
    netRevenueExVat: acc.netRevenueExVat,
    salesCostTotal: acc.salesCostTotal,
    returnsCostTotal: acc.returnsCostTotal,
    costTotal: acc.costTotal,
    grossProfit: acc.grossProfit,
    revision: acc.revision + 1,
  };
}
