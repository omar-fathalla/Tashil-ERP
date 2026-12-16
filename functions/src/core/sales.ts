import { z } from "zod";
import type { ModuleId } from "./modules";
import { computeLine, roundMulDiv } from "./money";
import type { SaleLineOfferCheckInput } from "./offers";
import { CASH_CUSTOMER_ID } from "./parties";
import { hasPermission, PERMISSIONS, type Permission } from "./permissions";
import { resolveProductPrice } from "./priceResolver";
import { isValidUlid } from "./ulid";

const ulidSchema = z.string().trim().refine(isValidUlid, "Invalid ULID");

export const SALE_PAYMENT_METHODS = ["cash", "card", "wallet", "credit"] as const;
export type SalePaymentMethod = (typeof SALE_PAYMENT_METHODS)[number];

export const SALE_RETURN_KINDS = ["void", "return"] as const;
export type SaleReturnKind = (typeof SALE_RETURN_KINDS)[number];

const SaleBuyerSnapshotSchema = z.object({
  buyerType: z.enum(["P", "B", "F"]).default("P"),
  name: z.string().trim().min(1).max(200),
  phone: z.string().trim().max(40).nullable().optional(),
  taxId: z.string().trim().max(40).nullable().optional(),
  nationalId: z.string().trim().max(40).nullable().optional(),
  addressJson: z.string().max(1000).nullable().optional(),
});

const SaleLineSchema = z.object({
  lineNo: z.number().int().min(1),
  productId: ulidSchema,
  productName: z.string().trim().min(1).max(240),
  barcode: z.string().trim().max(80).nullable().optional(),
  productUnitId: ulidSchema.nullable().optional(),
  scaleLabelPricePiastres: z.number().int().positive().nullable().optional(),
  scaleLabelCount: z.number().int().min(1).max(1000).nullable().optional(),
  unitName: z.string().trim().min(1).max(80),
  unitFactorMilli: z.number().int().positive().max(1_000_000_000),
  quantityMilli: z.number().int().positive(),
  baseQuantityMilli: z.number().int().positive(),
  unitPrice: z.number().int().min(0),
  /** Base-unit cost in integer piastres (used by projector `stockMovements`). */
  unitCost: z.number().int().min(0),
  /** Sale-unit cost snapshot in integer piastres (`tashil-erp.dbml`). */
  costPrice: z.number().int().min(0).optional(),
  priceOverridden: z.boolean().default(false),
  lineDiscount: z.number().int().min(0).default(0),
  offerId: ulidSchema.nullable().optional(),
  offerRevision: z.number().int().positive().nullable().optional(),
  offerName: z.string().trim().max(160).nullable().optional(),
  offerDiscount: z.number().int().min(0).default(0),
  vatRateBp: z.number().int().min(0).max(10000).default(0),
  lineGross: z.number().int().min(0),
  lineNet: z.number().int().min(0),
  lineTax: z.number().int().min(0),
  lineTotal: z.number().int().min(0),
  trackStock: z.boolean().default(true),
  etaUnitCode: z.string().trim().max(32).nullable().optional(),
  etaItemType: z.string().trim().max(32).nullable().optional(),
  etaItemCode: z.string().trim().max(80).nullable().optional(),
  etaTaxType: z.string().trim().max(32).nullable().optional(),
  etaTaxSubtype: z.string().trim().max(32).nullable().optional(),
});

const SalePaymentSchema = z.object({
  lineNo: z.number().int().min(1),
  method: z.enum(SALE_PAYMENT_METHODS),
  amount: z.number().int().min(0),
  reference: z.string().trim().max(120).nullable().optional(),
});

const SalePayloadSchema = z.object({
  invoiceNo: z.string().trim().min(1).max(64),
  branchId: ulidSchema,
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  cashierMemberId: ulidSchema.optional(),
  shiftId: ulidSchema.nullable().optional(),
  customerId: ulidSchema.nullable().optional(),
  customerName: z.string().trim().min(1).max(200),
  buyerSnapshot: SaleBuyerSnapshotSchema.nullable().optional(),
  pricesIncludeVat: z.boolean().default(true),
  subTotal: z.number().int().min(0),
  discount: z.number().int().min(0).default(0),
  invoiceDiscount: z.number().int().min(0).default(0),
  tax: z.number().int().min(0).default(0),
  total: z.number().int().min(0),
  paidTotal: z.number().int().min(0),
  changeDue: z.number().int().min(0).default(0),
  approvedBy: ulidSchema.nullable().optional(),
  notes: z.string().trim().max(500).nullable().optional(),
  items: z.array(SaleLineSchema).min(1).max(500),
  payments: z.array(SalePaymentSchema).min(1).max(20),
});

const SaleReturnLineSchema = z.object({
  lineNo: z.number().int().min(1),
  saleLineNo: z.number().int().min(1),
  productId: ulidSchema,
  productName: z.string().trim().min(1).max(240),
  productUnitId: ulidSchema.nullable().optional(),
  unitName: z.string().trim().min(1).max(80),
  unitFactorMilli: z.number().int().positive().max(1_000_000_000),
  quantityMilli: z.number().int().positive(),
  baseQuantityMilli: z.number().int().positive(),
  unitPrice: z.number().int().min(0),
  unitCost: z.number().int().min(0),
  costPrice: z.number().int().min(0).optional(),
  vatRateBp: z.number().int().min(0).max(10000).default(0),
  lineNet: z.number().int().min(0),
  lineTax: z.number().int().min(0),
  lineTotal: z.number().int().min(0),
  trackStock: z.boolean().default(true),
  restock: z.boolean().default(true),
});

const SaleReturnPayloadSchema = z.object({
  returnNo: z.string().trim().min(1).max(64),
  saleId: ulidSchema,
  invoiceNo: z.string().trim().min(1).max(64),
  branchId: ulidSchema,
  businessDay: z.string().regex(/^\d{8}$/).optional(),
  createdBy: ulidSchema,
  shiftId: ulidSchema.nullable().optional(),
  kind: z.enum(SALE_RETURN_KINDS),
  restock: z.boolean().default(true),
  customerId: ulidSchema.nullable().optional(),
  customerName: z.string().trim().min(1).max(200),
  pricesIncludeVat: z.boolean().default(true),
  reason: z.string().trim().min(1).max(500),
  refundMethod: z.enum(SALE_PAYMENT_METHODS).default("cash"),
  refunds: z.array(SalePaymentSchema).max(20),
  approvedBy: ulidSchema.nullable().optional(),
  subTotal: z.number().int().min(0),
  tax: z.number().int().min(0).default(0),
  total: z.number().int().min(0),
  items: z.array(SaleReturnLineSchema).min(1).max(500),
});

export type PosDocumentCollection = "sales" | "saleReturns";

export function isPosDocumentCollection(
  collection: string
): collection is PosDocumentCollection {
  return collection === "sales" || collection === "saleReturns";
}

/**
 * Computes exact integer ceiling discount rate in basis points (`0..10000`),
 * mirroring Dart `computeDiscountBp` in `lib/core/auth/permissions.dart`.
 */
export function computeDiscountBp(
  subTotalPiastres: number,
  discountPiastres: number
): number {
  if (discountPiastres <= 0) return 0;
  if (subTotalPiastres <= 0 || discountPiastres >= subTotalPiastres) {
    return 10000;
  }
  const num = BigInt(discountPiastres) * 10000n;
  const den = BigInt(subTotalPiastres);
  const ceilBp = (num + den - 1n) / den;
  return Number(ceilBp > 10000n ? 10000n : ceilBp);
}

export interface SaleLinePriceCheckInput {
  readonly productId: string;
  readonly productUnitId: string | null;
  readonly unitFactorMilli: number;
  readonly unitPrice: number;
  readonly priceOverridden: boolean;
  readonly scaleLookupBarcode?: string | null;
  readonly scaleLabelPricePiastres?: number | null;
}

export interface ScalePriceBarcodeConfig {
  readonly prefixes: readonly string[];
  readonly itemDigits: number;
  readonly valueDigits: number;
  readonly valueDecimals: number;
  readonly validateCheckDigit: boolean;
}

export const DEFAULT_SCALE_PRICE_BARCODE_CONFIG: ScalePriceBarcodeConfig = {
  prefixes: ["20", "21"],
  itemDigits: 5,
  valueDigits: 5,
  valueDecimals: 2,
  validateCheckDigit: false,
};

export interface ParsedScalePriceBarcode {
  readonly rawBarcode: string;
  readonly lookupBarcode: string;
  readonly pricePiastres: number;
}

function isValidEan13CheckDigit(code: string): boolean {
  if (!/^\d{13}$/.test(code)) return false;
  let sum = 0;
  for (let i = 0; i < 12; i++) {
    const digit = code.charCodeAt(i) - 0x30;
    sum += i % 2 === 0 ? digit : digit * 3;
  }
  const expected = (10 - (sum % 10)) % 10;
  return code.charCodeAt(12) - 0x30 === expected;
}

export function extractScalePriceBarcodeConfig(
  productsModuleData: Record<string, unknown> | undefined
): ScalePriceBarcodeConfig {
  const settings = productsModuleData?.settings;
  if (!settings || typeof settings !== "object") {
    return DEFAULT_SCALE_PRICE_BARCODE_CONFIG;
  }
  const raw = (settings as Record<string, unknown>).scaleBarcode;
  if (!raw || typeof raw !== "object") {
    return DEFAULT_SCALE_PRICE_BARCODE_CONFIG;
  }
  const map = raw as Record<string, unknown>;
  const prefixes = Array.isArray(map.prefixes)
    ? map.prefixes
        .filter((p): p is string => typeof p === "string")
        .map((p) => p.trim())
        .filter((p) => p.length > 0)
    : [];
  const itemDigits =
    typeof map.itemDigits === "number" && Number.isSafeInteger(map.itemDigits)
      ? map.itemDigits
      : DEFAULT_SCALE_PRICE_BARCODE_CONFIG.itemDigits;
  const valueDigits =
    typeof map.valueDigits === "number" && Number.isSafeInteger(map.valueDigits)
      ? map.valueDigits
      : DEFAULT_SCALE_PRICE_BARCODE_CONFIG.valueDigits;
  const valueDecimals =
    map.valueType === "price" &&
    typeof map.valueDecimals === "number" &&
    Number.isSafeInteger(map.valueDecimals)
      ? map.valueDecimals
      : DEFAULT_SCALE_PRICE_BARCODE_CONFIG.valueDecimals;
  return {
    prefixes:
      prefixes.length > 0
        ? prefixes
        : DEFAULT_SCALE_PRICE_BARCODE_CONFIG.prefixes,
    itemDigits,
    valueDigits,
    valueDecimals,
    validateCheckDigit: map.validateCheckDigit === true,
  };
}

/**
 * Parses a price-embedded EAN-13 scale barcode (`core-schema §3.5`), mirroring
 * Dart `parseScaleBarcode` (`ScaleValueType.price`).
 */
export function parseScalePriceBarcode(
  rawBarcode: string,
  config: ScalePriceBarcodeConfig = DEFAULT_SCALE_PRICE_BARCODE_CONFIG
): ParsedScalePriceBarcode | null {
  const code = rawBarcode.trim();
  if (!/^\d{13}$/.test(code)) return null;
  if (config.validateCheckDigit && !isValidEan13CheckDigit(code)) return null;
  if (config.itemDigits <= 0 || config.valueDigits <= 0) return null;
  if (config.valueDecimals < 0 || config.valueDecimals > 2) return null;

  let matchedPrefix: string | null = null;
  for (const prefix of config.prefixes) {
    if (prefix.length > 0 && code.startsWith(prefix)) {
      matchedPrefix = prefix;
      break;
    }
  }
  if (!matchedPrefix) return null;

  const itemStart = matchedPrefix.length;
  const itemEnd = itemStart + config.itemDigits;
  const valueStart = itemEnd;
  const valueEnd = valueStart + config.valueDigits;
  if (valueEnd > 12) return null;

  const itemCode = code.slice(itemStart, itemEnd);
  const rawValue = Number.parseInt(code.slice(valueStart, valueEnd), 10);
  if (!Number.isSafeInteger(rawValue) || rawValue <= 0) return null;

  const multiplier = 10 ** (2 - config.valueDecimals);
  return {
    rawBarcode: code,
    lookupBarcode: `${matchedPrefix}${itemCode}`,
    pricePiastres: rawValue * multiplier,
  };
}

export function validateScalePriceCatalogLines(options: {
  readonly items: readonly SaleLinePriceCheckInput[];
  readonly productsById: ReadonlyMap<string, Record<string, unknown>>;
  readonly barcodesByCode: ReadonlyMap<string, Record<string, unknown>>;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  for (const line of options.items) {
    if (
      line.scaleLabelPricePiastres === undefined ||
      line.scaleLabelPricePiastres === null
    ) {
      continue;
    }
    const productData = options.productsById.get(line.productId);
    if (
      !productData ||
      (productData.deletedAt !== null && productData.deletedAt !== undefined) ||
      productData.isWeighed !== true
    ) {
      return { ok: false, reason: "scale_label_not_weighed" };
    }
    const lookup = line.scaleLookupBarcode;
    if (!lookup) {
      return { ok: false, reason: "invalid_scale_label_barcode" };
    }
    const barcodeData = options.barcodesByCode.get(lookup);
    if (
      !barcodeData ||
      (barcodeData.deletedAt !== null && barcodeData.deletedAt !== undefined) ||
      barcodeData.productId !== line.productId
    ) {
      return { ok: false, reason: "scale_label_barcode_mismatch" };
    }
  }
  return { ok: true };
}

export type PosPayloadValidation =
  | {
      readonly ok: true;
      readonly collection: "sales";
      readonly createdBy: string;
      readonly approvedBy: string | null;
      readonly subTotal: number;
      readonly totalDiscount: number;
      readonly totalOfferDiscount: number;
      readonly hasDiscount: boolean;
      readonly discountBp: number;
      readonly hasPriceOverride: boolean;
      readonly hasCreditPayment: boolean;
      readonly linePriceChecks: readonly SaleLinePriceCheckInput[];
      readonly lineOfferChecks: readonly SaleLineOfferCheckInput[];
    }
  | {
      readonly ok: true;
      readonly collection: "saleReturns";
      readonly createdBy: string;
      readonly approvedBy: string | null;
      readonly saleId: string;
      readonly kind: SaleReturnKind;
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Formats the authoritative expected invoice number (`sync-strategy §2.1`):
 * `{prefix}-{yyyyMMdd}-{pad4(deviceSeq)}`.
 */
export function formatExpectedSaleInvoiceNo(
  prefix: string,
  businessDay: string,
  deviceSeq: number
): string {
  return `${prefix.trim().toUpperCase()}-${businessDay}-${String(deviceSeq).padStart(4, "0")}`;
}

/**
 * Formats the authoritative expected return number (`tashil-erp.dbml`):
 * `{prefix}-{yyyyMMdd}-R-{pad4(deviceSeq)}`.
 */
export function formatExpectedSaleReturnNo(
  prefix: string,
  businessDay: string,
  deviceSeq: number
): string {
  return `${prefix.trim().toUpperCase()}-${businessDay}-R-${String(deviceSeq).padStart(4, "0")}`;
}

/**
 * Validates canonical POS document payloads (`sales`, `saleReturns`) pushed
 * via `syncPush` (`core-schema §1.4`, `§1.6`, `sync-strategy §2.1`, `TAS2-21`).
 */
export function validatePosDocumentPayload(
  collection: PosDocumentCollection,
  payload: Record<string, unknown>,
  options?: {
    readonly expectedInvoicePrefix?: string;
    readonly deviceSeq?: number;
    readonly scaleBarcodeConfig?: ScalePriceBarcodeConfig;
  }
): PosPayloadValidation {
  if (collection === "sales") {
    const parsed = SalePayloadSchema.safeParse(payload);
    if (!parsed.success) {
      return { ok: false, reason: "invalid_sale_payload" };
    }
    const data = parsed.data;
    if (data.invoiceNo.includes("/")) {
      return { ok: false, reason: "invalid_invoice_no" };
    }
    if (
      options?.expectedInvoicePrefix &&
      options.deviceSeq !== undefined
    ) {
      if (!data.businessDay) {
        return { ok: false, reason: "missing_business_day" };
      }
      const expectedNo = formatExpectedSaleInvoiceNo(
        options.expectedInvoicePrefix,
        data.businessDay,
        options.deviceSeq
      );
      if (data.invoiceNo !== expectedNo) {
        return { ok: false, reason: "sale_invoice_no_mismatch" };
      }
    }
    if (
      data.cashierMemberId !== undefined &&
      data.cashierMemberId !== data.createdBy
    ) {
      return { ok: false, reason: "sale_cashier_mismatch" };
    }

    const seenLines = new Set<number>();
    let sumGross = 0;
    let sumDiscount = 0;
    let sumOfferDiscount = 0;
    let sumTax = 0;
    let sumTotal = 0;
    let hasPriceOverride = false;
    const scaleLookupByLineNo = new Map<number, string>();

    for (const line of data.items) {
      if (seenLines.has(line.lineNo)) {
        return { ok: false, reason: "duplicate_sale_line_no" };
      }
      seenLines.add(line.lineNo);

      const expectedBaseQty = roundMulDiv(
        line.quantityMilli,
        line.unitFactorMilli,
        1000
      );
      if (line.baseQuantityMilli !== expectedBaseQty) {
        return { ok: false, reason: "sale_base_qty_mismatch" };
      }

      if (line.lineDiscount > line.lineGross) {
        return { ok: false, reason: "sale_line_discount_exceeds_gross" };
      }
      const lineOfferId =
        line.offerId !== undefined && line.offerId !== null
          ? line.offerId
          : null;
      if (lineOfferId === null && line.offerDiscount !== 0) {
        return { ok: false, reason: "offer_discount_without_offer_id" };
      }
      if (lineOfferId !== null && line.offerDiscount <= 0) {
        return { ok: false, reason: "offer_discount_must_be_positive" };
      }
      if (line.offerDiscount > line.lineDiscount) {
        return { ok: false, reason: "offer_discount_exceeds_line_discount" };
      }

      let lineGrossOverride: number | undefined;
      if (
        line.scaleLabelPricePiastres !== undefined &&
        line.scaleLabelPricePiastres !== null
      ) {
        if (line.priceOverridden) {
          return { ok: false, reason: "scale_label_price_override_conflict" };
        }
        if (line.productUnitId !== undefined && line.productUnitId !== null) {
          return { ok: false, reason: "scale_label_unit_not_allowed" };
        }
        const rawBarcode = line.barcode?.trim() ?? "";
        if (!rawBarcode) {
          return { ok: false, reason: "scale_label_missing_barcode" };
        }
        const parsedScale = parseScalePriceBarcode(
          rawBarcode,
          options?.scaleBarcodeConfig
        );
        if (!parsedScale) {
          return { ok: false, reason: "invalid_scale_label_barcode" };
        }
        const labelCount = line.scaleLabelCount ?? 1;
        if (parsedScale.pricePiastres * labelCount !== line.scaleLabelPricePiastres) {
          return { ok: false, reason: "scale_label_price_mismatch" };
        }
        if (line.unitPrice <= 0) {
          return { ok: false, reason: "scale_label_zero_catalog_price" };
        }
        const rawUnitWeight = roundMulDiv(
          parsedScale.pricePiastres,
          1000,
          line.unitPrice
        );
        const expectedUnitWeight = rawUnitWeight > 0 ? rawUnitWeight : 1;
        if (line.quantityMilli !== expectedUnitWeight * labelCount) {
          return { ok: false, reason: "scale_label_quantity_mismatch" };
        }
        lineGrossOverride = line.scaleLabelPricePiastres;
        scaleLookupByLineNo.set(line.lineNo, parsedScale.lookupBarcode);
      }

      const expectedLine = computeLine(
        {
          unitPrice: line.unitPrice,
          quantityMilli: line.quantityMilli,
          lineDiscount: line.lineDiscount,
          vatRateBp: line.vatRateBp,
          lineGrossOverride,
        },
        data.pricesIncludeVat
      );
      if (line.lineGross !== expectedLine.lineGross) {
        return { ok: false, reason: "sale_line_gross_mismatch" };
      }
      if (line.lineNet !== expectedLine.lineNet) {
        return { ok: false, reason: "sale_line_net_mismatch" };
      }
      if (line.lineTax !== expectedLine.lineTax) {
        return { ok: false, reason: "sale_line_tax_mismatch" };
      }
      if (line.lineTotal !== expectedLine.lineTotal) {
        return { ok: false, reason: "sale_line_total_mismatch" };
      }

      if (line.priceOverridden) {
        hasPriceOverride = true;
      }

      sumGross += line.lineGross;
      sumDiscount += line.lineDiscount;
      sumOfferDiscount += line.offerDiscount;
      sumTax += line.lineTax;
      sumTotal += line.lineTotal;
    }

    if (data.subTotal !== sumGross) {
      return { ok: false, reason: "sale_subtotal_mismatch" };
    }
    if (data.discount !== sumDiscount) {
      return { ok: false, reason: "sale_discount_mismatch" };
    }
    if (data.invoiceDiscount > data.discount) {
      return { ok: false, reason: "sale_invoice_discount_mismatch" };
    }
    if (data.tax !== sumTax) {
      return { ok: false, reason: "sale_tax_mismatch" };
    }
    if (data.total !== sumTotal) {
      return { ok: false, reason: "sale_total_mismatch" };
    }

    const seenPayments = new Set<number>();
    let paidSum = 0;
    let cashSum = 0;
    let hasCreditPayment = false;
    for (const payment of data.payments) {
      if (seenPayments.has(payment.lineNo)) {
        return { ok: false, reason: "duplicate_payment_line_no" };
      }
      seenPayments.add(payment.lineNo);
      if (payment.amount === 0 && data.total > 0) {
        return { ok: false, reason: "zero_payment_amount" };
      }
      paidSum += payment.amount;
      if (payment.method === "cash") {
        cashSum += payment.amount;
      }
      if (payment.method === "credit") {
        hasCreditPayment = true;
      }
    }

    if (paidSum !== data.paidTotal) {
      return { ok: false, reason: "sale_paid_total_mismatch" };
    }
    if (data.paidTotal < data.total) {
      return { ok: false, reason: "sale_insufficient_payment" };
    }
    if (data.changeDue !== data.paidTotal - data.total) {
      return { ok: false, reason: "sale_change_due_mismatch" };
    }
    if (data.changeDue > cashSum) {
      return { ok: false, reason: "sale_change_exceeds_cash" };
    }
    if (
      hasCreditPayment &&
      (!data.customerId || data.customerId === CASH_CUSTOMER_ID)
    ) {
      return { ok: false, reason: "credit_sale_requires_customer" };
    }

    const manualDiscount = data.discount - sumOfferDiscount;
    const manualBase = data.subTotal - sumOfferDiscount;
    const hasDiscount = manualDiscount > 0;
    const discountBp = hasDiscount
      ? computeDiscountBp(manualBase, manualDiscount)
      : 0;

    return {
      ok: true,
      collection: "sales",
      createdBy: data.createdBy,
      approvedBy: data.approvedBy ?? null,
      subTotal: data.subTotal,
      totalDiscount: data.discount,
      totalOfferDiscount: sumOfferDiscount,
      hasDiscount,
      discountBp,
      hasPriceOverride,
      hasCreditPayment,
      linePriceChecks: data.items.map((l) => ({
        productId: l.productId,
        productUnitId: l.productUnitId ?? null,
        unitFactorMilli: l.unitFactorMilli,
        unitPrice: l.unitPrice,
        priceOverridden: l.priceOverridden,
        scaleLookupBarcode: scaleLookupByLineNo.get(l.lineNo) ?? null,
        scaleLabelPricePiastres: l.scaleLabelPricePiastres ?? null,
      })),
      lineOfferChecks: data.items.map((l) => ({
        lineNo: l.lineNo,
        productId: l.productId,
        unitPrice: l.unitPrice,
        quantityMilli: l.quantityMilli,
        lineGross: l.lineGross,
        lineDiscount: l.lineDiscount,
        offerId: l.offerId ?? null,
        offerRevision: l.offerRevision ?? null,
        offerDiscount: l.offerDiscount,
      })),
    };
  }

  // `saleReturns` (`kind = 'void' | 'return'`)
  const parsed = SaleReturnPayloadSchema.safeParse(payload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_sale_return_payload" };
  }
  const data = parsed.data;
  if (data.returnNo.includes("/")) {
    return { ok: false, reason: "invalid_return_no" };
  }
  if (
    options?.expectedInvoicePrefix &&
    options.deviceSeq !== undefined
  ) {
    if (!data.businessDay) {
      return { ok: false, reason: "missing_business_day" };
    }
    const expectedNo = formatExpectedSaleReturnNo(
      options.expectedInvoicePrefix,
      data.businessDay,
      options.deviceSeq
    );
    if (data.returnNo !== expectedNo) {
      return { ok: false, reason: "sale_return_no_mismatch" };
    }
  }

  const seenLines = new Set<number>();
  const seenSaleLines = new Set<number>();
  let sumNet = 0;
  let sumTax = 0;
  let sumTotal = 0;

  for (const line of data.items) {
    if (seenLines.has(line.lineNo)) {
      return { ok: false, reason: "duplicate_sale_return_line_no" };
    }
    seenLines.add(line.lineNo);
    if (seenSaleLines.has(line.saleLineNo)) {
      return { ok: false, reason: "duplicate_sale_return_target_line" };
    }
    seenSaleLines.add(line.saleLineNo);

    const expectedBaseQty = roundMulDiv(
      line.quantityMilli,
      line.unitFactorMilli,
      1000
    );
    if (line.baseQuantityMilli !== expectedBaseQty) {
      return { ok: false, reason: "sale_return_base_qty_mismatch" };
    }

    if (line.vatRateBp === 0 && line.lineTax !== 0) {
      return { ok: false, reason: "sale_return_line_tax_mismatch" };
    }
    if (data.pricesIncludeVat && line.lineTax > line.lineNet) {
      return { ok: false, reason: "sale_return_line_tax_mismatch" };
    }
    const expectedTotal = data.pricesIncludeVat
      ? line.lineNet
      : line.lineNet + line.lineTax;
    if (line.lineTotal !== expectedTotal) {
      return { ok: false, reason: "sale_return_line_total_mismatch" };
    }

    sumNet += line.lineNet;
    sumTax += line.lineTax;
    sumTotal += line.lineTotal;
  }

  if (data.subTotal !== sumNet) {
    return { ok: false, reason: "sale_return_subtotal_mismatch" };
  }
  if (data.tax !== sumTax) {
    return { ok: false, reason: "sale_return_tax_mismatch" };
  }
  if (data.total !== sumTotal) {
    return { ok: false, reason: "sale_return_total_mismatch" };
  }

  const seenRefunds = new Set<number>();
  let refundSum = 0;
  for (const refund of data.refunds) {
    if (seenRefunds.has(refund.lineNo)) {
      return { ok: false, reason: "duplicate_refund_line_no" };
    }
    seenRefunds.add(refund.lineNo);
    if (refund.amount === 0 && data.total > 0) {
      return { ok: false, reason: "zero_refund_amount" };
    }
    refundSum += refund.amount;
  }
  if (refundSum !== data.total) {
    return { ok: false, reason: "sale_return_refunds_total_mismatch" };
  }

  return {
    ok: true,
    collection: "saleReturns",
    createdBy: data.createdBy,
    approvedBy: data.approvedBy ?? null,
    saleId: data.saleId,
    kind: data.kind,
  };
}

/**
 * Checks whether any sale line's `unitPrice` is below the authoritative
 * Firestore catalog price (`products` + `productUnits` +
 * `productBranchPrices`), so a client forging `priceOverridden: false` cannot
 * bypass server-side `pos.price_override` enforcement (`TAS2-21`).
 */
export function detectCatalogPriceOverride(options: {
  readonly items: readonly SaleLinePriceCheckInput[];
  readonly productsById: ReadonlyMap<string, Record<string, unknown>>;
  readonly branchBasePrices: ReadonlyMap<string, number>;
  readonly branchUnitPrices: ReadonlyMap<string, number>;
}): boolean {
  for (const line of options.items) {
    if (line.priceOverridden) return true;
    const productData = options.productsById.get(line.productId);
    if (!productData) continue;
    if (productData.deletedAt !== null && productData.deletedAt !== undefined) {
      continue;
    }
    const companyBasePrice = productData.sellingPrice;
    if (
      typeof companyBasePrice !== "number" ||
      !Number.isSafeInteger(companyBasePrice) ||
      companyBasePrice < 0
    ) {
      continue;
    }

    let productUnitPrice: number | null = null;
    let resolvedFactorMilli = line.unitFactorMilli;
    if (line.productUnitId !== null && Array.isArray(productData.units)) {
      for (const rawUnit of productData.units) {
        if (
          typeof rawUnit === "object" &&
          rawUnit !== null &&
          (rawUnit as Record<string, unknown>).id === line.productUnitId
        ) {
          const unitObj = rawUnit as Record<string, unknown>;
          if (
            typeof unitObj.sellingPrice === "number" &&
            Number.isSafeInteger(unitObj.sellingPrice) &&
            unitObj.sellingPrice >= 0
          ) {
            productUnitPrice = unitObj.sellingPrice;
          }
          if (
            typeof unitObj.factorMilli === "number" &&
            Number.isSafeInteger(unitObj.factorMilli) &&
            unitObj.factorMilli > 0
          ) {
            resolvedFactorMilli = unitObj.factorMilli;
          }
          break;
        }
      }
    }

    const branchBasePrice = options.branchBasePrices.get(line.productId) ?? null;
    const branchUnitPrice =
      line.productUnitId !== null
        ? (options.branchUnitPrices.get(
            `${line.productId}:${line.productUnitId}`
          ) ?? null)
        : null;

    const resolved = resolveProductPrice({
      companyBasePrice,
      branchBasePrice,
      isPackagingUnit: line.productUnitId !== null,
      factorMilli: resolvedFactorMilli,
      productUnitPrice,
      branchUnitPrice,
    });

    if (line.unitPrice < resolved.pricePiastres) {
      return true;
    }
  }
  return false;
}

export interface PosActorSnapshot {
  readonly memberExists: boolean;
  readonly memberData: Record<string, unknown> | undefined;
  readonly roleExists: boolean;
  readonly roleData: Record<string, unknown> | undefined;
}

interface VerifiedMemberRole {
  readonly ok: true;
  readonly roleId: string;
  readonly permissions: readonly string[];
  readonly maxDiscountBp: number;
}

function verifyActiveMemberInBranch(
  actor: PosActorSnapshot,
  branchId: string
): VerifiedMemberRole | { readonly ok: false; readonly reason: string } {
  if (!actor.memberExists || !actor.memberData) {
    return { ok: false, reason: "actor_not_found" };
  }
  if (
    actor.memberData.status !== "active" ||
    actor.memberData.deletedAt !== null &&
      actor.memberData.deletedAt !== undefined
  ) {
    return { ok: false, reason: "actor_inactive" };
  }

  const branchIds = actor.memberData.branchIds;
  if (Array.isArray(branchIds) && branchIds.length > 0) {
    const allowed = branchIds.filter((b): b is string => typeof b === "string");
    if (!allowed.includes(branchId)) {
      return { ok: false, reason: "actor_branch_forbidden" };
    }
  }

  const roleId =
    typeof actor.memberData.roleId === "string"
      ? actor.memberData.roleId.trim()
      : "";
  if (!roleId) {
    return { ok: false, reason: "actor_role_invalid" };
  }
  if (roleId === "owner") {
    return {
      ok: true,
      roleId: "owner",
      permissions: [],
      maxDiscountBp: 10000,
    };
  }
  if (!actor.roleExists || !actor.roleData) {
    return { ok: false, reason: "actor_role_not_found" };
  }
  if (
    actor.roleData.deletedAt !== null &&
    actor.roleData.deletedAt !== undefined
  ) {
    return { ok: false, reason: "actor_role_deleted" };
  }
  const perms = Array.isArray(actor.roleData.permissions)
    ? actor.roleData.permissions.filter((p): p is string => typeof p === "string")
    : [];
  const rawMaxBp = actor.roleData.maxDiscountBp;
  const maxDiscountBp =
    typeof rawMaxBp === "number" &&
    Number.isInteger(rawMaxBp) &&
    rawMaxBp >= 0 &&
    rawMaxBp <= 10000
      ? rawMaxBp
      : 0;

  return {
    ok: true,
    roleId,
    permissions: perms,
    maxDiscountBp,
  };
}

function memberCan(
  member: VerifiedMemberRole,
  enabledModules: readonly ModuleId[],
  permission: Permission
): boolean {
  return hasPermission({
    roleId: member.roleId,
    rolePermissions: member.permissions,
    enabledModules,
    permission,
  });
}

function memberCanDiscount(
  member: VerifiedMemberRole,
  enabledModules: readonly ModuleId[],
  discountBp: number
): boolean {
  if (discountBp <= 0) return true;
  if (!memberCan(member, enabledModules, PERMISSIONS.posDiscount)) {
    return false;
  }
  if (member.roleId === "owner") return true;
  return discountBp <= member.maxDiscountBp;
}

/**
 * Authorizes a `sales` document pushed via `syncPush` (`TAS2-21`).
 *
 * Enforces that a `cashier` (`maxDiscountBp = 0`, no `pos.discount` /
 * `pos.price_override`) can NEVER push discounted or price-overridden sales
 * without a valid authorized `approvedBy` manager.
 */
export function authorizeSaleActor(options: {
  branchId: string;
  actor: PosActorSnapshot;
  approver?: PosActorSnapshot | null;
  enabledModules: readonly ModuleId[];
  hasDiscount: boolean;
  discountBp: number;
  hasPriceOverride: boolean;
  hasCreditPayment: boolean;
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  const verifiedActor = verifyActiveMemberInBranch(
    options.actor,
    options.branchId
  );
  if (!verifiedActor.ok) {
    return verifiedActor;
  }

  if (!memberCan(verifiedActor, options.enabledModules, PERMISSIONS.posSell)) {
    return { ok: false, reason: "pos_sell_forbidden" };
  }

  let verifiedApprover: VerifiedMemberRole | null = null;
  if (options.approver) {
    const checked = verifyActiveMemberInBranch(
      options.approver,
      options.branchId
    );
    if (!checked.ok) {
      return { ok: false, reason: `approver_${checked.reason}` };
    }
    verifiedApprover = checked;
  }

  if (options.hasDiscount) {
    const actorOk = memberCanDiscount(
      verifiedActor,
      options.enabledModules,
      options.discountBp
    );
    const approverOk =
      verifiedApprover !== null &&
      memberCanDiscount(
        verifiedApprover,
        options.enabledModules,
        options.discountBp
      );
    if (!actorOk && !approverOk) {
      return { ok: false, reason: "pos_discount_forbidden" };
    }
  }

  if (options.hasPriceOverride) {
    const actorOk = memberCan(
      verifiedActor,
      options.enabledModules,
      PERMISSIONS.posPriceOverride
    );
    const approverOk =
      verifiedApprover !== null &&
      memberCan(
        verifiedApprover,
        options.enabledModules,
        PERMISSIONS.posPriceOverride
      );
    if (!actorOk && !approverOk) {
      return { ok: false, reason: "pos_price_override_forbidden" };
    }
  }

  if (options.hasCreditPayment) {
    const actorOk = memberCan(
      verifiedActor,
      options.enabledModules,
      PERMISSIONS.creditSellOnCredit
    );
    const approverOk =
      verifiedApprover !== null &&
      memberCan(
        verifiedApprover,
        options.enabledModules,
        PERMISSIONS.creditSellOnCredit
      );
    if (!actorOk && !approverOk) {
      return { ok: false, reason: "credit_sell_forbidden" };
    }
  }

  return { ok: true };
}

/**
 * Authorizes a `saleReturns` (`kind = 'void' | 'return'`) document pushed via
 * `syncPush` (`TAS2-21`, `TAS2-34`).
 *
 * Enforces that a `cashier` can NEVER void (`pos.cancel`) or refund
 * (`pos.refund`) without an authorized `approvedBy` manager.
 */
export function authorizeSaleReturnActor(options: {
  branchId: string;
  kind: SaleReturnKind;
  actor: PosActorSnapshot;
  approver?: PosActorSnapshot | null;
  enabledModules: readonly ModuleId[];
}): { readonly ok: true } | { readonly ok: false; readonly reason: string } {
  const verifiedActor = verifyActiveMemberInBranch(
    options.actor,
    options.branchId
  );
  if (!verifiedActor.ok) {
    return verifiedActor;
  }

  let verifiedApprover: VerifiedMemberRole | null = null;
  if (options.approver) {
    const checked = verifyActiveMemberInBranch(
      options.approver,
      options.branchId
    );
    if (!checked.ok) {
      return { ok: false, reason: `approver_${checked.reason}` };
    }
    verifiedApprover = checked;
  }

  const requiredPerm: Permission =
    options.kind === "void" ? PERMISSIONS.posCancel : PERMISSIONS.posRefund;
  const actorOk = memberCan(verifiedActor, options.enabledModules, requiredPerm);
  const approverOk =
    verifiedApprover !== null &&
    memberCan(verifiedApprover, options.enabledModules, requiredPerm);
  if (!actorOk && !approverOk) {
    return {
      ok: false,
      reason:
        options.kind === "void"
          ? "pos_cancel_forbidden"
          : "pos_refund_forbidden",
    };
  }

  return { ok: true };
}

/**
 * Computes exact expected pro-rata `(lineNet, lineTax)` for a partial/full
 * sale return line, mirroring Dart `computeProRataSaleReturnLine` 1-to-1.
 */
export function computeExpectedSaleReturnLineAmounts(options: {
  origBaseQty: number;
  origLineNet: number;
  origLineTax: number;
  origVatRateBp: number;
  pricesIncludeVat: boolean;
  prevReturnedQty: number;
  prevReturnedNet: number;
  prevReturnedTax: number;
  returnBaseQty: number;
}): { readonly lineNet: number; readonly lineTax: number } {
  const remainingNet = Math.max(0, options.origLineNet - options.prevReturnedNet);
  const remainingTax = Math.max(0, options.origLineTax - options.prevReturnedTax);

  if (options.prevReturnedQty + options.returnBaseQty === options.origBaseQty) {
    return { lineNet: remainingNet, lineTax: remainingTax };
  }

  const rawNet = roundMulDiv(
    options.origLineNet,
    options.returnBaseQty,
    options.origBaseQty
  );
  const lineNet = Math.min(rawNet, remainingNet);
  const rawTax = options.pricesIncludeVat
    ? roundMulDiv(
        lineNet,
        options.origVatRateBp,
        10000 + options.origVatRateBp
      )
    : roundMulDiv(lineNet, options.origVatRateBp, 10000);
  const lineTax = Math.min(rawTax, remainingTax);
  return { lineNet, lineTax };
}

function readIntMap(raw: unknown): Record<string, number> {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    return {};
  }
  const out: Record<string, number> = {};
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    if (typeof v === "number" && Number.isSafeInteger(v) && v >= 0) {
      out[k] = v;
    }
  }
  return out;
}

function computeSaleNetPaymentsByMethod(
  saleData: Record<string, unknown>
): Map<string, number> | null {
  const rawOrigPayments = saleData.payments;
  if (!Array.isArray(rawOrigPayments)) return null;
  const expectedByMethod = new Map<string, number>();
  let remainingChange =
    typeof saleData.changeDue === "number" &&
    Number.isSafeInteger(saleData.changeDue) &&
    saleData.changeDue > 0
      ? saleData.changeDue
      : 0;
  for (const rawPay of rawOrigPayments) {
    if (typeof rawPay !== "object" || rawPay === null) continue;
    const payObj = rawPay as Record<string, unknown>;
    const method = typeof payObj.method === "string" ? payObj.method : "cash";
    let amount =
      typeof payObj.amount === "number" && Number.isSafeInteger(payObj.amount)
        ? payObj.amount
        : 0;
    if (method === "cash" && remainingChange > 0) {
      const deduction = Math.min(amount, remainingChange);
      amount -= deduction;
      remainingChange -= deduction;
    }
    if (amount > 0) {
      expectedByMethod.set(method, (expectedByMethod.get(method) ?? 0) + amount);
    }
  }
  return expectedByMethod;
}

export type SaleReturnTargetValidation =
  | {
      readonly ok: true;
      readonly kind: "void";
    }
  | {
      readonly ok: true;
      readonly kind: "return";
      readonly nextReturnedByLineNo: Record<string, number>;
      readonly nextReturnedNetByLineNo: Record<string, number>;
      readonly nextReturnedTaxByLineNo: Record<string, number>;
      readonly nextReturnedRefundsByMethod: Record<string, number>;
      readonly nextReturnIds: string[];
    }
  | { readonly ok: false; readonly reason: string };

/**
 * Validates a `saleReturns` (`kind = 'void' | 'return'`) document against its
 * target `sales/{saleId}`, `saleVoidLocks/{saleId}`, and
 * `saleReturnProgress/{saleId}` inside the `syncPush` transaction.
 */
export function validateSaleReturnTarget(options: {
  saleExists: boolean;
  saleData: Record<string, unknown> | undefined;
  voidLockExists: boolean;
  voidLockData: Record<string, unknown> | undefined;
  returnProgressExists: boolean;
  returnProgressData: Record<string, unknown> | undefined;
  returnDocId: string;
  branchId: string;
  returnPayload: Record<string, unknown>;
}): SaleReturnTargetValidation {
  if (!options.saleExists || !options.saleData) {
    return { ok: false, reason: "target_sale_not_found" };
  }
  if (options.saleData.branchId !== options.branchId) {
    return { ok: false, reason: "target_sale_branch_mismatch" };
  }

  const parsed = SaleReturnPayloadSchema.safeParse(options.returnPayload);
  if (!parsed.success) {
    return { ok: false, reason: "invalid_sale_return_payload" };
  }
  const ret = parsed.data;

  const rawOrigItems = options.saleData.items;
  if (!Array.isArray(rawOrigItems) || rawOrigItems.length === 0) {
    return { ok: false, reason: "target_sale_missing_items" };
  }

  const origByLineNo = new Map<number, Record<string, unknown>>();
  for (const raw of rawOrigItems) {
    if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
      return { ok: false, reason: "target_sale_invalid_items" };
    }
    const lineObj = raw as Record<string, unknown>;
    const lineNo = lineObj.lineNo;
    if (typeof lineNo === "number" && Number.isInteger(lineNo) && lineNo >= 1) {
      origByLineNo.set(lineNo, lineObj);
    }
  }

  if (ret.kind === "void") {
    if (
      options.voidLockExists &&
      options.voidLockData?.voidId !== options.returnDocId
    ) {
      return { ok: false, reason: "sale_already_voided" };
    }
    if (options.returnProgressExists) {
      return { ok: false, reason: "sale_has_returns" };
    }
    if (ret.items.length !== origByLineNo.size) {
      return { ok: false, reason: "sale_void_line_count_mismatch" };
    }
    if (
      typeof options.saleData.total === "number" &&
      ret.total !== options.saleData.total
    ) {
      return { ok: false, reason: "sale_void_total_mismatch" };
    }

    for (const item of ret.items) {
      const orig = origByLineNo.get(item.saleLineNo);
      if (!orig) {
        return { ok: false, reason: "sale_void_line_not_found" };
      }
      if (orig.productId !== item.productId) {
        return { ok: false, reason: "sale_void_product_mismatch" };
      }
      if (orig.baseQuantityMilli !== item.baseQuantityMilli) {
        return { ok: false, reason: "sale_void_qty_mismatch" };
      }
      if (orig.lineNet !== item.lineNet || orig.lineTax !== item.lineTax) {
        return { ok: false, reason: "sale_void_amount_mismatch" };
      }
    }

    // Verify void refunds mirror the original sale's net payment split (with
    // cash reduced by changeDue) so shift expected_cash stays exact.
    const expectedByMethod = computeSaleNetPaymentsByMethod(options.saleData);
    if (expectedByMethod !== null) {
      const actualByMethod = new Map<string, number>();
      for (const refund of ret.refunds) {
        if (refund.amount > 0) {
          actualByMethod.set(
            refund.method,
            (actualByMethod.get(refund.method) ?? 0) + refund.amount
          );
        }
      }

      if (expectedByMethod.size !== actualByMethod.size) {
        return { ok: false, reason: "sale_void_refund_split_mismatch" };
      }
      for (const [method, expectedAmt] of expectedByMethod.entries()) {
        if (actualByMethod.get(method) !== expectedAmt) {
          return { ok: false, reason: "sale_void_refund_split_mismatch" };
        }
      }
    }

    return { ok: true, kind: "void" };
  }

  // `kind === "return"` (partial or full return)
  if (options.voidLockExists) {
    return { ok: false, reason: "sale_already_voided" };
  }

  const prevQtyMap = readIntMap(options.returnProgressData?.returnedByLineNo);
  const prevNetMap = readIntMap(
    options.returnProgressData?.returnedNetByLineNo
  );
  const prevTaxMap = readIntMap(
    options.returnProgressData?.returnedTaxByLineNo
  );
  const prevRefundsByMethod = readIntMap(
    options.returnProgressData?.returnedRefundsByMethod
  );
  const prevIds = Array.isArray(options.returnProgressData?.returnIds)
    ? options.returnProgressData!.returnIds.filter(
        (id): id is string => typeof id === "string"
      )
    : [];

  const nextQtyMap: Record<string, number> = { ...prevQtyMap };
  const nextNetMap: Record<string, number> = { ...prevNetMap };
  const nextTaxMap: Record<string, number> = { ...prevTaxMap };
  const nextRefundsByMethod: Record<string, number> = {
    ...prevRefundsByMethod,
  };

  // Verify partial return refunds only draw from the original sale's net
  // payment methods (never refunding card/wallet sales as cash) and never
  // exceed any original tender's cumulative net amount (`TAS2-34`).
  const origNetByMethod = computeSaleNetPaymentsByMethod(options.saleData);
  for (const refund of ret.refunds) {
    if (refund.amount <= 0) continue;
    const nextAmt = (nextRefundsByMethod[refund.method] ?? 0) + refund.amount;
    if (origNetByMethod !== null) {
      const origAmt = origNetByMethod.get(refund.method) ?? 0;
      if (nextAmt > origAmt) {
        return { ok: false, reason: "sale_return_refund_split_mismatch" };
      }
    }
    nextRefundsByMethod[refund.method] = nextAmt;
  }

  const salePricesIncludeVat =
    typeof options.saleData.pricesIncludeVat === "boolean"
      ? options.saleData.pricesIncludeVat
      : true;
  if (ret.pricesIncludeVat !== salePricesIncludeVat) {
    return { ok: false, reason: "sale_return_vat_mode_mismatch" };
  }

  for (const item of ret.items) {
    const orig = origByLineNo.get(item.saleLineNo);
    if (!orig) {
      return { ok: false, reason: "sale_return_line_not_found" };
    }
    if (orig.productId !== item.productId) {
      return { ok: false, reason: "sale_return_product_mismatch" };
    }

    const origBaseQty = orig.baseQuantityMilli;
    const origLineNet = orig.lineNet;
    const origLineTax = orig.lineTax;
    const origVatRateBp = typeof orig.vatRateBp === "number" ? orig.vatRateBp : 0;
    if (
      typeof origBaseQty !== "number" ||
      !Number.isSafeInteger(origBaseQty) ||
      origBaseQty <= 0 ||
      typeof origLineNet !== "number" ||
      !Number.isSafeInteger(origLineNet) ||
      typeof origLineTax !== "number" ||
      !Number.isSafeInteger(origLineTax)
    ) {
      return { ok: false, reason: "target_sale_invalid_items" };
    }

    const key = String(item.saleLineNo);
    const prevQty = prevQtyMap[key] ?? 0;
    const prevNet = prevNetMap[key] ?? 0;
    const prevTax = prevTaxMap[key] ?? 0;

    if (prevQty + item.baseQuantityMilli > origBaseQty) {
      return { ok: false, reason: "sale_return_qty_exceeded" };
    }

    const expected = computeExpectedSaleReturnLineAmounts({
      origBaseQty,
      origLineNet,
      origLineTax,
      origVatRateBp,
      pricesIncludeVat: salePricesIncludeVat,
      prevReturnedQty: prevQty,
      prevReturnedNet: prevNet,
      prevReturnedTax: prevTax,
      returnBaseQty: item.baseQuantityMilli,
    });
    if (item.lineNet !== expected.lineNet) {
      return { ok: false, reason: "sale_return_line_net_mismatch" };
    }
    if (item.lineTax !== expected.lineTax) {
      return { ok: false, reason: "sale_return_line_tax_mismatch" };
    }

    nextQtyMap[key] = prevQty + item.baseQuantityMilli;
    nextNetMap[key] = prevNet + item.lineNet;
    nextTaxMap[key] = prevTax + item.lineTax;
  }

  const nextReturnIds = prevIds.includes(options.returnDocId)
    ? prevIds
    : [...prevIds, options.returnDocId];

  return {
    ok: true,
    kind: "return",
    nextReturnedByLineNo: nextQtyMap,
    nextReturnedNetByLineNo: nextNetMap,
    nextReturnedTaxByLineNo: nextTaxMap,
    nextReturnedRefundsByMethod: nextRefundsByMethod,
    nextReturnIds,
  };
}
