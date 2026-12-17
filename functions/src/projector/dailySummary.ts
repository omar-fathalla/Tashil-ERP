import { roundMulDiv } from "../core/money";
import { SALE_PAYMENT_METHODS, type SalePaymentMethod } from "../core/sales";
import { isValidUlid } from "../core/ulid";
import { PermanentProjectionError } from "./errorClassification";
import type { DocumentProjectionContext } from "./registry";

/**
 * Payment-method totals in integer piastres (`cash`, `card`, `wallet`, `credit`).
 */
export interface PaymentBreakdown {
  cash: number;
  card: number;
  wallet: number;
  credit: number;
}

/**
 * Per-cashier daily totals in integer piastres.
 */
export interface CashierSummaryTotals {
  salesCount: number;
  salesTotal: number;
  discountsTotal: number;
  returnsCount: number;
  returnsTotal: number;
  netSalesTotal: number;
}

/**
 * Pure daily-summary delta derived from a single immutable `sales` or
 * `saleReturns` document (`TAS2-33`, `docs/plan/steps/12-daily-report.md`).
 */
export interface DerivedDailySummaryDelta {
  readonly summaryId: string;
  readonly appliedDocId: string;
  readonly branchId: string;
  readonly businessDay: string;
  readonly day: string;
  readonly collection: "sales" | "saleReturns" | "expenses";
  readonly docId: string;
  readonly deviceId: string;
  readonly deviceSeq: number;
  readonly occurredAtMs: number;
  readonly salesCountDelta: number;
  readonly returnsCountDelta: number;
  readonly voidsCountDelta: number;
  readonly partialReturnsCountDelta: number;
  readonly grossTotalDelta: number;
  readonly discountsTotalDelta: number;
  readonly salesTaxTotalDelta: number;
  readonly returnsTaxTotalDelta: number;
  readonly salesTotalDelta: number;
  readonly returnsTotalDelta: number;
  readonly voidsTotalDelta: number;
  readonly partialReturnsTotalDelta: number;
  readonly salesCostTotalDelta: number;
  readonly returnsCostTotalDelta: number;
  readonly expensesTotalDelta: number;
  readonly salesByPaymentDelta: Readonly<PaymentBreakdown>;
  readonly refundsByPaymentDelta: Readonly<PaymentBreakdown>;
  readonly cashierId: string;
  readonly cashierDelta: Readonly<CashierSummaryTotals>;
}

/**
 * Mutable in-transaction accumulator for `dailySummaries/{branchId}_{yyyyMMdd}`.
 */
export interface DailySummaryAccumulator {
  readonly id: string;
  readonly branchId: string;
  readonly businessDay: string;
  readonly day: string;
  salesCount: number;
  returnsCount: number;
  voidsCount: number;
  partialReturnsCount: number;
  grossTotal: number;
  discountsTotal: number;
  salesTaxTotal: number;
  returnsTaxTotal: number;
  taxTotal: number;
  salesTotal: number;
  returnsTotal: number;
  voidsTotal: number;
  partialReturnsTotal: number;
  netSalesTotal: number;
  netRevenueExVat: number;
  salesCostTotal: number;
  returnsCostTotal: number;
  costTotal: number;
  grossProfit: number;
  expensesTotal: number;
  netProfit: number;
  salesByPayment: PaymentBreakdown;
  refundsByPayment: PaymentBreakdown;
  byPayment: PaymentBreakdown;
  byCashier: Record<string, CashierSummaryTotals>;
  revision: number;
}

/**
 * Computes `yyyyMMdd` in `Africa/Cairo` from UTC epoch milliseconds.
 * Handles both EET (UTC+2) and EEST (UTC+3) via ICU timezone data so
 * sales at 23:59 and 00:01 Cairo time always land on distinct business days.
 */
export function formatCairoBusinessDay(epochMs: number): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Cairo",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date(epochMs));
  const year = parts.find((p) => p.type === "year")?.value ?? "1970";
  const month = parts.find((p) => p.type === "month")?.value ?? "01";
  const day = parts.find((p) => p.type === "day")?.value ?? "01";
  return `${year}${month}${day}`;
}

/** Formats `yyyyMMdd` as ISO date `yyyy-MM-dd`. */
export function formatBusinessDayIso(businessDay: string): string {
  if (/^\d{8}$/.test(businessDay)) {
    return `${businessDay.slice(0, 4)}-${businessDay.slice(4, 6)}-${businessDay.slice(6, 8)}`;
  }
  return businessDay;
}

/** Deterministic `dailySummaries` doc ID: `{branchId}_{yyyyMMdd}`. */
export function buildDailySummaryId(
  branchId: string,
  businessDay: string
): string {
  return `${branchId}_${businessDay}`;
}

/**
 * Deterministic idempotency marker ID under
 * `dailySummaries/{branchId}_{yyyyMMdd}/appliedDocs/{collection}_{docId}`.
 */
export function buildDailySummaryAppliedDocId(
  collection: string,
  docId: string
): string {
  return `${collection}_${docId}`;
}

function emptyPaymentBreakdown(): PaymentBreakdown {
  return { cash: 0, card: 0, wallet: 0, credit: 0 };
}

function isSalePaymentMethod(value: unknown): value is SalePaymentMethod {
  return (
    typeof value === "string" &&
    (SALE_PAYMENT_METHODS as readonly string[]).includes(value)
  );
}

function asNonNegSafeInt(
  obj: Record<string, unknown>,
  field: string,
  fallback?: number
): number {
  const raw = obj[field];
  if (raw === undefined || raw === null) {
    if (fallback !== undefined) return fallback;
    throw new PermanentProjectionError(
      `Missing required integer field "${field}" for daily summary.`
    );
  }
  if (typeof raw !== "number" || !Number.isSafeInteger(raw) || raw < 0) {
    throw new PermanentProjectionError(
      `Field "${field}" must be a non-negative safe integer (got ${String(raw)}).`
    );
  }
  return raw;
}

function asAnySafeInt(value: unknown, fallback = 0): number {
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

function computeLineSnapshotCost(line: Record<string, unknown>): number {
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

function readCashierMemberId(data: Record<string, unknown>): string {
  if (
    typeof data.cashierMemberId === "string" &&
    data.cashierMemberId.trim().length > 0
  ) {
    return data.cashierMemberId.trim();
  }
  if (typeof data.createdBy === "string" && data.createdBy.trim().length > 0) {
    return data.createdBy.trim();
  }
  return "unknown";
}

function extractSalePaymentsBreakdown(
  data: Record<string, unknown>,
  total: number,
  changeDue: number
): PaymentBreakdown {
  const breakdown = emptyPaymentBreakdown();
  const rawPayments = Array.isArray(data.payments) ? data.payments : [];
  let remainingChange = changeDue;
  let sawValidPayment = false;

  for (const entry of rawPayments) {
    if (typeof entry !== "object" || entry === null || Array.isArray(entry)) {
      continue;
    }
    const obj = entry as Record<string, unknown>;
    const method = isSalePaymentMethod(obj.method) ? obj.method : null;
    const rawAmount = obj.amount;
    if (
      method === null ||
      typeof rawAmount !== "number" ||
      !Number.isSafeInteger(rawAmount) ||
      rawAmount < 0
    ) {
      continue;
    }
    sawValidPayment = true;
    let netAmount = rawAmount;
    if (method === "cash" && remainingChange > 0) {
      const deduction = Math.min(netAmount, remainingChange);
      netAmount -= deduction;
      remainingChange -= deduction;
    }
    if (netAmount > 0) {
      breakdown[method] += netAmount;
    }
  }

  if (!sawValidPayment && total > 0) {
    const fallbackMethod = isSalePaymentMethod(data.paymentMethod)
      ? data.paymentMethod
      : "cash";
    breakdown[fallbackMethod] += total;
  }

  return breakdown;
}

function extractReturnRefundsBreakdown(
  data: Record<string, unknown>,
  total: number
): PaymentBreakdown {
  const breakdown = emptyPaymentBreakdown();
  const rawRefunds = Array.isArray(data.refunds) ? data.refunds : [];
  let sawValidRefund = false;

  for (const entry of rawRefunds) {
    if (typeof entry !== "object" || entry === null || Array.isArray(entry)) {
      continue;
    }
    const obj = entry as Record<string, unknown>;
    const method = isSalePaymentMethod(obj.method) ? obj.method : null;
    const rawAmount = obj.amount;
    if (
      method === null ||
      typeof rawAmount !== "number" ||
      !Number.isSafeInteger(rawAmount) ||
      rawAmount < 0
    ) {
      continue;
    }
    sawValidRefund = true;
    if (rawAmount > 0) {
      breakdown[method] += rawAmount;
    }
  }

  if (!sawValidRefund && total > 0) {
    const fallbackMethod = isSalePaymentMethod(data.refundMethod)
      ? data.refundMethod
      : "cash";
    breakdown[fallbackMethod] += total;
  }

  return breakdown;
}

/**
 * Derives a deterministic `dailySummaries` delta from a `sales` or
 * `saleReturns` document (`TAS2-33`, `docs/plan/steps/12-daily-report.md`).
 *
 * The target `businessDay` is ALWAYS derived authoritatively from
 * `ctx.occurredAtMs` (`deviceTime`) in `Africa/Cairo`, so sales at 23:59 and
 * 00:01 Cairo time always land on distinct daily summary documents.
 */
export function deriveDailySummaryDeltaForDocument(
  ctx: DocumentProjectionContext
): DerivedDailySummaryDelta | null {
  if (
    ctx.collection !== "sales" &&
    ctx.collection !== "saleReturns" &&
    ctx.collection !== "expenses"
  ) {
    return null;
  }

  const branchId =
    typeof ctx.data.branchId === "string" ? ctx.data.branchId.trim() : "";
  if (!isValidUlid(branchId)) {
    throw new PermanentProjectionError(
      `Document ${ctx.collection}/${ctx.docId} has invalid branchId "${branchId}" for daily summary.`
    );
  }

  const businessDay = formatCairoBusinessDay(ctx.occurredAtMs);
  const day = formatBusinessDayIso(businessDay);
  const summaryId = buildDailySummaryId(branchId, businessDay);
  const appliedDocId = buildDailySummaryAppliedDocId(ctx.collection, ctx.docId);

  if (ctx.collection === "expenses") {
    const rawAmount = ctx.data.amount;
    if (
      typeof rawAmount !== "number" ||
      !Number.isSafeInteger(rawAmount) ||
      rawAmount === 0
    ) {
      return null;
    }
    return {
      summaryId,
      appliedDocId,
      branchId,
      businessDay,
      day,
      collection: "expenses",
      docId: ctx.docId,
      deviceId: ctx.deviceId,
      deviceSeq: ctx.deviceSeq,
      occurredAtMs: ctx.occurredAtMs,
      salesCountDelta: 0,
      returnsCountDelta: 0,
      voidsCountDelta: 0,
      partialReturnsCountDelta: 0,
      grossTotalDelta: 0,
      discountsTotalDelta: 0,
      salesTaxTotalDelta: 0,
      returnsTaxTotalDelta: 0,
      salesTotalDelta: 0,
      returnsTotalDelta: 0,
      voidsTotalDelta: 0,
      partialReturnsTotalDelta: 0,
      salesCostTotalDelta: 0,
      returnsCostTotalDelta: 0,
      expensesTotalDelta: rawAmount,
      salesByPaymentDelta: emptyPaymentBreakdown(),
      refundsByPaymentDelta: emptyPaymentBreakdown(),
      cashierId: "",
      cashierDelta: {
        salesCount: 0,
        salesTotal: 0,
        discountsTotal: 0,
        returnsCount: 0,
        returnsTotal: 0,
        netSalesTotal: 0,
      },
    };
  }

  if (ctx.collection === "sales") {
    const lines = extractLines(ctx.data);
    let derivedLineTotal = 0;
    let derivedLineGross = 0;
    let salesCostTotalDelta = 0;
    for (const line of lines) {
      derivedLineTotal += asAnySafeInt(line.lineTotal, 0);
      derivedLineGross += asAnySafeInt(line.lineGross, 0);
      salesCostTotalDelta += computeLineSnapshotCost(line);
    }

    const total = asNonNegSafeInt(ctx.data, "total", derivedLineTotal);
    const discount = asNonNegSafeInt(ctx.data, "discount", 0);
    const tax = asNonNegSafeInt(ctx.data, "tax", 0);
    const subTotal = asNonNegSafeInt(
      ctx.data,
      "subTotal",
      derivedLineGross > 0 ? derivedLineGross : total + discount
    );
    const changeDue = asNonNegSafeInt(ctx.data, "changeDue", 0);

    const salesByPaymentDelta = extractSalePaymentsBreakdown(
      ctx.data,
      total,
      changeDue
    );

    const cashierId = readCashierMemberId(ctx.data);

    return {
      summaryId,
      appliedDocId,
      branchId,
      businessDay,
      day,
      collection: "sales",
      docId: ctx.docId,
      deviceId: ctx.deviceId,
      deviceSeq: ctx.deviceSeq,
      occurredAtMs: ctx.occurredAtMs,
      salesCountDelta: 1,
      returnsCountDelta: 0,
      voidsCountDelta: 0,
      partialReturnsCountDelta: 0,
      grossTotalDelta: subTotal,
      discountsTotalDelta: discount,
      salesTaxTotalDelta: tax,
      returnsTaxTotalDelta: 0,
      salesTotalDelta: total,
      returnsTotalDelta: 0,
      voidsTotalDelta: 0,
      partialReturnsTotalDelta: 0,
      salesCostTotalDelta,
      returnsCostTotalDelta: 0,
      expensesTotalDelta: 0,
      salesByPaymentDelta,
      refundsByPaymentDelta: emptyPaymentBreakdown(),
      cashierId,
      cashierDelta: {
        salesCount: 1,
        salesTotal: total,
        discountsTotal: discount,
        returnsCount: 0,
        returnsTotal: 0,
        netSalesTotal: total,
      },
    };
  }

  // `saleReturns` (both full `void` and partial `return`)
  const lines = extractLines(ctx.data);
  const docRestock = ctx.data.restock !== false;
  let derivedReturnTotal = 0;
  let returnsCostTotalDelta = 0;
  for (const line of lines) {
    derivedReturnTotal += asAnySafeInt(line.lineTotal, 0);
    if (docRestock && line.restock !== false) {
      returnsCostTotalDelta += computeLineSnapshotCost(line);
    }
  }

  const total = asNonNegSafeInt(ctx.data, "total", derivedReturnTotal);
  const tax = asNonNegSafeInt(ctx.data, "tax", 0);
  const isVoid = ctx.data.kind === "void";

  const refundsByPaymentDelta = extractReturnRefundsBreakdown(ctx.data, total);

  const cashierId = readCashierMemberId(ctx.data);

  return {
    summaryId,
    appliedDocId,
    branchId,
    businessDay,
    day,
    collection: "saleReturns",
    docId: ctx.docId,
    deviceId: ctx.deviceId,
    deviceSeq: ctx.deviceSeq,
    occurredAtMs: ctx.occurredAtMs,
    salesCountDelta: 0,
    returnsCountDelta: 1,
    voidsCountDelta: isVoid ? 1 : 0,
    partialReturnsCountDelta: isVoid ? 0 : 1,
    grossTotalDelta: 0,
    discountsTotalDelta: 0,
    salesTaxTotalDelta: 0,
    returnsTaxTotalDelta: tax,
    salesTotalDelta: 0,
    returnsTotalDelta: total,
    voidsTotalDelta: isVoid ? total : 0,
    partialReturnsTotalDelta: isVoid ? 0 : total,
    salesCostTotalDelta: 0,
    returnsCostTotalDelta,
    expensesTotalDelta: 0,
    salesByPaymentDelta: emptyPaymentBreakdown(),
    refundsByPaymentDelta,
    cashierId,
    cashierDelta: {
      salesCount: 0,
      salesTotal: 0,
      discountsTotal: 0,
      returnsCount: 1,
      returnsTotal: total,
      netSalesTotal: -total,
    },
  };
}

function parsePaymentBreakdown(raw: unknown): PaymentBreakdown {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    return emptyPaymentBreakdown();
  }
  const obj = raw as Record<string, unknown>;
  return {
    cash: asAnySafeInt(obj.cash, 0),
    card: asAnySafeInt(obj.card, 0),
    wallet: asAnySafeInt(obj.wallet, 0),
    credit: asAnySafeInt(obj.credit, 0),
  };
}

function parseByCashier(
  raw: unknown
): Record<string, CashierSummaryTotals> {
  const result: Record<string, CashierSummaryTotals> = {};
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    return result;
  }
  for (const [memberId, entry] of Object.entries(
    raw as Record<string, unknown>
  )) {
    if (typeof entry !== "object" || entry === null || Array.isArray(entry)) {
      continue;
    }
    const obj = entry as Record<string, unknown>;
    const salesTotal = asAnySafeInt(obj.salesTotal, 0);
    const returnsTotal = asAnySafeInt(obj.returnsTotal, 0);
    result[memberId] = {
      salesCount: asAnySafeInt(obj.salesCount, 0),
      salesTotal,
      discountsTotal: asAnySafeInt(obj.discountsTotal, 0),
      returnsCount: asAnySafeInt(obj.returnsCount, 0),
      returnsTotal,
      netSalesTotal: asAnySafeInt(obj.netSalesTotal, salesTotal - returnsTotal),
    };
  }
  return result;
}

/**
 * Hydrates a mutable [DailySummaryAccumulator] from an existing Firestore
 * `dailySummaries/{branchId}_{yyyyMMdd}` snapshot (or initializes zeroed state).
 */
export function parseDailySummaryDoc(
  summaryId: string,
  branchId: string,
  businessDay: string,
  raw?: Record<string, unknown>
): DailySummaryAccumulator {
  const day = formatBusinessDayIso(businessDay);
  if (!raw) {
    return {
      id: summaryId,
      branchId,
      businessDay,
      day,
      salesCount: 0,
      returnsCount: 0,
      voidsCount: 0,
      partialReturnsCount: 0,
      grossTotal: 0,
      discountsTotal: 0,
      salesTaxTotal: 0,
      returnsTaxTotal: 0,
      taxTotal: 0,
      salesTotal: 0,
      returnsTotal: 0,
      voidsTotal: 0,
      partialReturnsTotal: 0,
      netSalesTotal: 0,
      netRevenueExVat: 0,
      salesCostTotal: 0,
      returnsCostTotal: 0,
      costTotal: 0,
      grossProfit: 0,
      expensesTotal: 0,
      netProfit: 0,
      salesByPayment: emptyPaymentBreakdown(),
      refundsByPayment: emptyPaymentBreakdown(),
      byPayment: emptyPaymentBreakdown(),
      byCashier: {},
      revision: 0,
    };
  }

  const salesTaxTotal = asAnySafeInt(raw.salesTaxTotal, 0);
  const returnsTaxTotal = asAnySafeInt(raw.returnsTaxTotal, 0);
  const taxTotal = asAnySafeInt(raw.taxTotal, salesTaxTotal - returnsTaxTotal);
  const salesTotal = asAnySafeInt(raw.salesTotal, 0);
  const returnsTotal = asAnySafeInt(raw.returnsTotal, 0);
  const netSalesTotal = asAnySafeInt(
    raw.netSalesTotal,
    salesTotal - returnsTotal
  );
  const netRevenueExVat = asAnySafeInt(
    raw.netRevenueExVat,
    netSalesTotal - taxTotal
  );
  const salesCostTotal = asAnySafeInt(raw.salesCostTotal, 0);
  const returnsCostTotal = asAnySafeInt(raw.returnsCostTotal, 0);
  const costTotal = asAnySafeInt(
    raw.costTotal,
    salesCostTotal - returnsCostTotal
  );
  const salesByPayment = parsePaymentBreakdown(raw.salesByPayment);
  const refundsByPayment = parsePaymentBreakdown(raw.refundsByPayment);
  const byPayment =
    raw.byPayment !== undefined
      ? parsePaymentBreakdown(raw.byPayment)
      : {
          cash: salesByPayment.cash - refundsByPayment.cash,
          card: salesByPayment.card - refundsByPayment.card,
          wallet: salesByPayment.wallet - refundsByPayment.wallet,
          credit: salesByPayment.credit - refundsByPayment.credit,
        };

  return {
    id: summaryId,
    branchId: typeof raw.branchId === "string" ? raw.branchId : branchId,
    businessDay:
      typeof raw.businessDay === "string" ? raw.businessDay : businessDay,
    day: typeof raw.day === "string" ? raw.day : day,
    salesCount: asAnySafeInt(raw.salesCount, 0),
    returnsCount: asAnySafeInt(raw.returnsCount, 0),
    voidsCount: asAnySafeInt(raw.voidsCount, 0),
    partialReturnsCount: asAnySafeInt(raw.partialReturnsCount, 0),
    grossTotal: asAnySafeInt(raw.grossTotal, 0),
    discountsTotal: asAnySafeInt(raw.discountsTotal, 0),
    salesTaxTotal,
    returnsTaxTotal,
    taxTotal,
    salesTotal,
    returnsTotal,
    voidsTotal: asAnySafeInt(raw.voidsTotal, 0),
    partialReturnsTotal: asAnySafeInt(raw.partialReturnsTotal, 0),
    netSalesTotal,
    netRevenueExVat,
    salesCostTotal,
    returnsCostTotal,
    costTotal,
    grossProfit: asAnySafeInt(raw.grossProfit, netRevenueExVat - costTotal),
    expensesTotal: asAnySafeInt(raw.expensesTotal, 0),
    netProfit: asAnySafeInt(
      raw.netProfit,
      asAnySafeInt(raw.grossProfit, netRevenueExVat - costTotal) -
        asAnySafeInt(raw.expensesTotal, 0)
    ),
    salesByPayment,
    refundsByPayment,
    byPayment,
    byCashier: parseByCashier(raw.byCashier),
    revision: asAnySafeInt(raw.revision, 0),
  };
}

/**
 * Applies one [DerivedDailySummaryDelta] onto [acc] in-place using exact
 * integer arithmetic and recomputes all derived totals (`netSalesTotal`,
 * `taxTotal`, `netRevenueExVat`, `costTotal`, `grossProfit`, `byPayment`).
 */
export function applyDailySummaryDelta(
  acc: DailySummaryAccumulator,
  delta: DerivedDailySummaryDelta
): void {
  acc.salesCount += delta.salesCountDelta;
  acc.returnsCount += delta.returnsCountDelta;
  acc.voidsCount += delta.voidsCountDelta;
  acc.partialReturnsCount += delta.partialReturnsCountDelta;

  acc.grossTotal += delta.grossTotalDelta;
  acc.discountsTotal += delta.discountsTotalDelta;
  acc.salesTaxTotal += delta.salesTaxTotalDelta;
  acc.returnsTaxTotal += delta.returnsTaxTotalDelta;
  acc.taxTotal = acc.salesTaxTotal - acc.returnsTaxTotal;

  acc.salesTotal += delta.salesTotalDelta;
  acc.returnsTotal += delta.returnsTotalDelta;
  acc.voidsTotal += delta.voidsTotalDelta;
  acc.partialReturnsTotal += delta.partialReturnsTotalDelta;
  acc.netSalesTotal = acc.salesTotal - acc.returnsTotal;
  acc.netRevenueExVat = acc.netSalesTotal - acc.taxTotal;

  acc.salesCostTotal += delta.salesCostTotalDelta;
  acc.returnsCostTotal += delta.returnsCostTotalDelta;
  acc.costTotal = acc.salesCostTotal - acc.returnsCostTotal;
  acc.grossProfit = acc.netRevenueExVat - acc.costTotal;
  acc.expensesTotal += delta.expensesTotalDelta;
  acc.netProfit = acc.grossProfit - acc.expensesTotal;

  for (const method of SALE_PAYMENT_METHODS) {
    acc.salesByPayment[method] += delta.salesByPaymentDelta[method];
    acc.refundsByPayment[method] += delta.refundsByPaymentDelta[method];
    acc.byPayment[method] =
      acc.salesByPayment[method] - acc.refundsByPayment[method];
  }

  if (delta.collection !== "expenses" && delta.cashierId.length > 0) {
    const prevCashier = acc.byCashier[delta.cashierId] ?? {
      salesCount: 0,
      salesTotal: 0,
      discountsTotal: 0,
      returnsCount: 0,
      returnsTotal: 0,
      netSalesTotal: 0,
    };
    prevCashier.salesCount += delta.cashierDelta.salesCount;
    prevCashier.salesTotal += delta.cashierDelta.salesTotal;
    prevCashier.discountsTotal += delta.cashierDelta.discountsTotal;
    prevCashier.returnsCount += delta.cashierDelta.returnsCount;
    prevCashier.returnsTotal += delta.cashierDelta.returnsTotal;
    prevCashier.netSalesTotal =
      prevCashier.salesTotal - prevCashier.returnsTotal;
    acc.byCashier[delta.cashierId] = prevCashier;
  }
}

/**
 * Serializes [acc] into the Firestore `dailySummaries/{branchId}_{yyyyMMdd}`
 * payload (caller appends `updatedAt: FieldValue.serverTimestamp()`).
 */
export function buildDailySummaryDocPayload(
  acc: DailySummaryAccumulator,
  companyId: string
): Record<string, unknown> {
  return {
    id: acc.id,
    companyId,
    branchId: acc.branchId,
    businessDay: acc.businessDay,
    day: acc.day,
    salesCount: acc.salesCount,
    returnsCount: acc.returnsCount,
    voidsCount: acc.voidsCount,
    partialReturnsCount: acc.partialReturnsCount,
    grossTotal: acc.grossTotal,
    discountsTotal: acc.discountsTotal,
    salesTaxTotal: acc.salesTaxTotal,
    returnsTaxTotal: acc.returnsTaxTotal,
    taxTotal: acc.taxTotal,
    salesTotal: acc.salesTotal,
    returnsTotal: acc.returnsTotal,
    voidsTotal: acc.voidsTotal,
    partialReturnsTotal: acc.partialReturnsTotal,
    netSalesTotal: acc.netSalesTotal,
    netRevenueExVat: acc.netRevenueExVat,
    salesCostTotal: acc.salesCostTotal,
    returnsCostTotal: acc.returnsCostTotal,
    costTotal: acc.costTotal,
    grossProfit: acc.grossProfit,
    expensesTotal: acc.expensesTotal,
    netProfit: acc.netProfit,
    salesByPayment: { ...acc.salesByPayment },
    refundsByPayment: { ...acc.refundsByPayment },
    byPayment: { ...acc.byPayment },
    byCashier: acc.byCashier,
    revision: acc.revision + 1,
  };
}
