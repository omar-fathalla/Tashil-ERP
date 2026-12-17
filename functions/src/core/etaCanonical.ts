import { createHash } from "node:crypto";

/**
 * Exact ETA SDK v1.2 `documentType.receiptType` values.
 * Never normalize or alter casing (`docs/eta.md` §3.1):
 * - `s`   = Receipt v1.2 (Sale)
 * - `r`   = Return Receipt v1.2 (with `referenceUUID`)
 * - `RWR` = Return Receipt Without Reference v1.2
 */
export type EtaReceiptTypeCode = "s" | "r" | "RWR";

export type EtaEnvironment = "preprod" | "prod";

export const ETA_ENDPOINTS: Readonly<
  Record<
    EtaEnvironment,
    {
      readonly idBase: string;
      readonly apiBase: string;
      readonly portalBase: string;
    }
  >
> = {
  preprod: {
    idBase: "https://id.preprod.eta.gov.eg",
    apiBase: "https://api.preprod.invoicing.eta.gov.eg",
    portalBase: "https://preprod.invoicing.eta.gov.eg",
  },
  prod: {
    idBase: "https://id.eta.gov.eg",
    apiBase: "https://api.invoicing.eta.gov.eg",
    portalBase: "https://invoicing.eta.gov.eg",
  },
};

/**
 * Wrapper for exact integer-derived decimal literals so that the JSON payload
 * sent over HTTP, the canonical string hashed for `header.uuid`, and the QR
 * `#Total:` suffix all preserve the exact decimal string without binary float
 * drift (`AGENTS.md` #1–#3, `docs/eta.md` §3.2–§3.3).
 */
export interface EtaDecimalLiteral {
  readonly __etaDecimal: true;
  readonly raw: string;
}

export function etaDecimal(raw: string): EtaDecimalLiteral {
  return { __etaDecimal: true, raw };
}

export function isEtaDecimalLiteral(value: unknown): value is EtaDecimalLiteral {
  return (
    typeof value === "object" &&
    value !== null &&
    (value as Record<string, unknown>).__etaDecimal === true &&
    typeof (value as Record<string, unknown>).raw === "string"
  );
}

/**
 * Formats integer piastres into an exact 2-decimal string (e.g. `1250` -> `"12.50"`,
 * `100000` -> `"1000.00"`, `-50` -> `"-0.50"`). Never uses floating-point division.
 */
export function formatPiastresEtaDecimal(piastres: number): string {
  if (!Number.isSafeInteger(piastres)) {
    throw new Error(`Piastres must be a safe integer, got: ${String(piastres)}`);
  }
  const negative = piastres < 0;
  const abs = Math.abs(piastres);
  const whole = Math.floor(abs / 100);
  const frac = String(abs % 100).padStart(2, "0");
  return `${negative ? "-" : ""}${whole}.${frac}`;
}

/**
 * Formats integer thousandths (`*Milli`) into an exact decimal string with up
 * to 3 decimals (trimming trailing fractional zeros, e.g. `2000` -> `"2"`,
 * `1500` -> `"1.5"`, `125` -> `"0.125"`). Never uses floating-point division.
 */
export function formatMilliEtaDecimal(milli: number): string {
  if (!Number.isSafeInteger(milli)) {
    throw new Error(`Quantity milli must be a safe integer, got: ${String(milli)}`);
  }
  const negative = milli < 0;
  const abs = Math.abs(milli);
  const whole = Math.floor(abs / 1000);
  const rem = abs % 1000;
  if (rem === 0) {
    return `${negative ? "-" : ""}${whole}`;
  }
  const frac = String(rem).padStart(3, "0").replace(/0+$/, "");
  return `${negative ? "-" : ""}${whole}.${frac}`;
}

/**
 * Formats integer basis points (e.g. `1400` -> `"14"`, `1450` -> `"14.5"`,
 * `1425` -> `"14.25"`) without floating-point arithmetic.
 */
export function formatBasisPointsEtaDecimal(bp: number): string {
  if (!Number.isSafeInteger(bp)) {
    throw new Error(`Basis points must be a safe integer, got: ${String(bp)}`);
  }
  const negative = bp < 0;
  const abs = Math.abs(bp);
  const whole = Math.floor(abs / 100);
  const rem = abs % 100;
  if (rem === 0) {
    return `${negative ? "-" : ""}${whole}`;
  }
  const frac = String(rem).padStart(2, "0").replace(/0+$/, "");
  return `${negative ? "-" : ""}${whole}.${frac}`;
}

/**
 * Formats epoch ms UTC into full ETA `header.dateTimeIssued` ISO-8601 UTC with
 * seconds (`YYYY-MM-DDTHH:MM:SSZ`).
 */
export function formatEtaUtcDateTime(epochMs: number): string {
  if (!Number.isFinite(epochMs)) {
    throw new Error(`Invalid epochMs: ${String(epochMs)}`);
  }
  const d = new Date(Math.trunc(epochMs));
  const y = String(d.getUTCFullYear()).padStart(4, "0");
  const m = String(d.getUTCMonth() + 1).padStart(2, "0");
  const day = String(d.getUTCDate()).padStart(2, "0");
  const hh = String(d.getUTCHours()).padStart(2, "0");
  const mm = String(d.getUTCMinutes()).padStart(2, "0");
  const ss = String(d.getUTCSeconds()).padStart(2, "0");
  return `${y}-${m}-${day}T${hh}:${mm}:${ss}Z`;
}

/**
 * Truncates a full ETA UTC timestamp (`YYYY-MM-DDTHH:MM:SSZ`) to the minute
 * precision required by the ETA QR code path (`YYYY-MM-DDTHH:MMZ`).
 */
export function formatEtaQrDateTime(dateTimeIssuedUtc: string): string {
  const match = /^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2})(?::\d{2})?Z$/.exec(
    dateTimeIssuedUtc.trim()
  );
  if (!match) {
    throw new Error(`Invalid ETA UTC timestamp: "${dateTimeIssuedUtc}"`);
  }
  return `${match[1]}Z`;
}

/**
 * Builds the official ETA e-Receipt QR verification string (`docs/eta.md` §3.3):
 * `{portalBase}/receipts/search/{UUID}/share/{YYYY-MM-DDTHH:MMZ}#Total:{Total},IssuerRIN:{IssuerRIN}`
 *
 * `{Total}` uses `formatPiastresEtaDecimal(totalPiastres)` — identical to the
 * receipt JSON's `totalAmount`.
 */
export function buildEtaQrString(params: {
  readonly environment: EtaEnvironment;
  readonly uuid: string;
  readonly dateTimeIssuedUtc: string;
  readonly totalPiastres: number;
  readonly issuerRin: string;
}): string {
  const portalBase = ETA_ENDPOINTS[params.environment].portalBase;
  const qrDateTime = formatEtaQrDateTime(params.dateTimeIssuedUtc);
  const totalFormatted = formatPiastresEtaDecimal(params.totalPiastres);
  const rin = params.issuerRin.trim();
  return `${portalBase}/receipts/search/${params.uuid}/share/${qrDateTime}#Total:${totalFormatted},IssuerRIN:${rin}`;
}

export type EtaValue =
  | string
  | number
  | boolean
  | null
  | EtaDecimalLiteral
  | readonly EtaValue[]
  | { readonly [key: string]: EtaValue | undefined };

/**
 * Implements the official ETA e-Receipt canonical document serialization
 * (`sdk.invoicing.eta.gov.eg` Document Serialization Algorithm):
 * - Recursive traversal in property order.
 * - All property names converted to culture-invariant UPPERCASE wrapped in `"`.
 * - Simple primitive values wrapped in `"` with raw decimal strings preserved.
 * - Arrays emit `"ARRAYNAME"` once, then prefix every element with `"ARRAYNAME"`.
 */
export function serializeEtaCanonical(value: EtaValue): string {
  if (value === null || value === undefined) {
    return '""';
  }
  if (isEtaDecimalLiteral(value)) {
    return `"${value.raw}"`;
  }
  if (typeof value === "string") {
    return `"${value}"`;
  }
  if (typeof value === "number" || typeof value === "boolean") {
    return `"${String(value)}"`;
  }
  if (Array.isArray(value)) {
    // Top-level arrays are not valid receipts; element prefixing is handled in
    // the parent object property branch per ETA specification.
    return value.map((item) => serializeEtaCanonical(item)).join("");
  }

  let out = "";
  const obj = value as { readonly [key: string]: EtaValue | undefined };
  for (const key of Object.keys(obj)) {
    const propVal = obj[key];
    if (propVal === undefined) {
      continue;
    }
    const upperKey = key.toUpperCase();
    if (Array.isArray(propVal)) {
      out += `"${upperKey}"`;
      for (const elem of propVal) {
        out += `"${upperKey}"`;
        out += serializeEtaCanonical(elem);
      }
    } else {
      out += `"${upperKey}"`;
      out += serializeEtaCanonical(propVal);
    }
  }
  return out;
}

/**
 * Serializes an ETA payload containing `EtaDecimalLiteral` nodes into exact
 * JSON text so decimal numbers (e.g. `1000.00`) appear identically in the HTTP
 * body, canonical hash input, and QR `#Total:` suffix.
 */
export function stringifyEtaJson(value: EtaValue): string {
  if (value === null) {
    return "null";
  }
  if (isEtaDecimalLiteral(value)) {
    return value.raw;
  }
  if (typeof value === "string") {
    return JSON.stringify(value);
  }
  if (typeof value === "number" || typeof value === "boolean") {
    return String(value);
  }
  if (Array.isArray(value)) {
    return `[${value.map((v) => stringifyEtaJson(v)).join(",")}]`;
  }
  const obj = value as { readonly [key: string]: EtaValue | undefined };
  const parts: string[] = [];
  for (const key of Object.keys(obj)) {
    const propVal = obj[key];
    if (propVal === undefined) continue;
    parts.push(`${JSON.stringify(key)}:${stringifyEtaJson(propVal)}`);
  }
  return `{${parts.join(",")}}`;
}

/**
 * Computes the 64-character lowercase SHA-256 hex UUID for an ETA Receipt v1.2
 * document. Ensures `header.uuid` is forced to `""` during hashing.
 */
export function computeEtaReceiptUuid(
  receipt: { readonly header: { readonly [k: string]: EtaValue | undefined }; readonly [k: string]: EtaValue | undefined }
): string {
  const forHash: { readonly [k: string]: EtaValue | undefined } = {
    ...receipt,
    header: {
      ...receipt.header,
      uuid: "",
    },
  };
  const canonical = serializeEtaCanonical(forHash);
  return createHash("sha256").update(canonical, "utf8").digest("hex");
}

/**
 * Maps Tashil payment tenders to ETA v1.2 `paymentMethod` code (`docs/eta.md` §4.3,
 * Decision #25):
 * - `cash`   -> `C`
 * - `card`   -> `V` (never `CC`)
 * - `wallet` -> `O`
 * - `credit` -> `O`
 * For mixed tenders, selects the largest tender amount (deterministic tie-break
 * by first appearance).
 */
export function mapPaymentMethodToEta(
  tenders: readonly { readonly method?: unknown; readonly amount?: unknown }[] | undefined
): "C" | "V" | "O" {
  if (!Array.isArray(tenders) || tenders.length === 0) {
    return "C";
  }
  let bestMethod = "cash";
  let bestAmount = -1;
  for (const tender of tenders) {
    const method = typeof tender.method === "string" ? tender.method.toLowerCase() : "cash";
    const amount =
      typeof tender.amount === "number" && Number.isFinite(tender.amount)
        ? tender.amount
        : 0;
    if (amount > bestAmount) {
      bestAmount = amount;
      bestMethod = method;
    }
  }
  switch (bestMethod) {
    case "cash":
      return "C";
    case "card":
      return "V";
    case "wallet":
    case "credit":
    default:
      return "O";
  }
}

export interface EtaValidationErrorItem {
  readonly code: string;
  readonly message: string;
  readonly target: string;
}

export interface EtaBranchAddressInput {
  readonly country?: string | null;
  readonly governorate?: string | null;
  readonly regionCity?: string | null;
  readonly street?: string | null;
  readonly buildingNumber?: string | null;
}

export interface EtaLineSnapshotInput {
  readonly lineNo: number;
  readonly productId: string;
  readonly productName: string;
  readonly quantityMilli: number;
  readonly unitPrice: number;
  readonly lineDiscount: number;
  readonly lineTax: number;
  readonly lineTotal: number;
  readonly vatRateBp: number;
  readonly etaItemType?: string | null;
  readonly etaItemCode?: string | null;
  readonly etaTaxType?: string | null;
  readonly etaTaxSubtype?: string | null;
  readonly etaUnitCode?: string | null;
}

export interface BuildEtaReceiptInput {
  readonly environment: EtaEnvironment;
  readonly receiptType: EtaReceiptTypeCode;
  readonly receiptNumber: string;
  readonly dateTimeIssuedUtc: string;
  readonly previousUuid: string;
  readonly referenceUuid?: string | null;
  readonly referenceOldUuid?: string | null;
  readonly sellerRin: string;
  readonly companyTradeName: string;
  readonly branchCode: string;
  readonly branchAddress: EtaBranchAddressInput;
  readonly deviceSerialNumber: string;
  readonly activityCode: string;
  readonly buyerType?: "P" | "B" | "F";
  readonly buyerId?: string | null;
  readonly buyerName?: string | null;
  readonly items: readonly EtaLineSnapshotInput[];
  readonly invoiceDiscountPiastres: number;
  readonly totalPiastres: number;
  readonly paymentMethod: "C" | "V" | "O";
  readonly defaultItemType?: string | null;
  readonly defaultTaxType?: string | null;
  readonly defaultTaxSubtype?: string | null;
  readonly defaultUnitCode?: string | null;
}

export type BuildEtaReceiptResult =
  | {
      readonly ok: true;
      readonly uuid: string;
      readonly qrUrl: string;
      readonly receipt: {
        readonly header: { readonly [k: string]: EtaValue | undefined };
        readonly [k: string]: EtaValue | undefined;
      };
      readonly receiptJson: string;
    }
  | {
      readonly ok: false;
      readonly errors: readonly EtaValidationErrorItem[];
    };

/**
 * Pure Receipt v1.2 / Return Receipt v1.2 / RWR v1.2 builder (`docs/eta.md` §3).
 *
 * Returns structured validation errors (never throws on missing ETA product/branch
 * metadata) so missing EGS/GS1 codes mark the `etaDocuments` entry `invalid`
 * without ever blocking POS checkout (Decision #25).
 */
export function buildEtaReceiptV12(
  input: BuildEtaReceiptInput
): BuildEtaReceiptResult {
  const errors: EtaValidationErrorItem[] = [];

  const rin = input.sellerRin.trim();
  if (!/^\d{9}$/.test(rin)) {
    errors.push({
      code: "MISSING_SELLER_RIN",
      message: "Seller Tax Registration Number (RIN) must be 9 digits.",
      target: "seller.rin",
    });
  }
  const activityCode = input.activityCode.trim();
  if (activityCode.length === 0) {
    errors.push({
      code: "MISSING_ACTIVITY_CODE",
      message: "ETA taxpayer activityCode is required.",
      target: "seller.activityCode",
    });
  }
  const branchCode = input.branchCode.trim();
  if (branchCode.length === 0) {
    errors.push({
      code: "MISSING_BRANCH_CODE",
      message: "Branch etaBranchId (branchCode) is required.",
      target: "seller.branchCode",
    });
  }
  const serialNo = input.deviceSerialNumber.trim();
  if (serialNo.length === 0) {
    errors.push({
      code: "MISSING_POS_SERIAL",
      message: "Registered POS deviceSerialNumber is required.",
      target: "seller.deviceSerialNumber",
    });
  }
  if (input.receiptType === "r" && !(input.referenceUuid && input.referenceUuid.trim().length === 64)) {
    errors.push({
      code: "MISSING_REFERENCE_UUID",
      message: "Return receipt (r) requires 64-char original receipt referenceUUID.",
      target: "header.referenceUUID",
    });
  }
  if (input.items.length === 0) {
    errors.push({
      code: "EMPTY_ITEMS",
      message: "Receipt must contain at least one line item.",
      target: "itemData",
    });
  }

  const taxTotalsMap = new Map<string, number>();
  let totalSalesSum = 0;
  let totalCommercialDiscountSum = 0;
  let totalNetSum = 0;

  const itemData: Array<{ readonly [k: string]: EtaValue | undefined }> = [];

  for (const line of input.items) {
    const itemType = (line.etaItemType ?? input.defaultItemType ?? "EGS").trim();
    const itemCode = (line.etaItemCode ?? "").trim();
    const unitType = (line.etaUnitCode ?? input.defaultUnitCode ?? "").trim();
    const taxType = (line.etaTaxType ?? input.defaultTaxType ?? "T1").trim();
    const taxSubtype = (line.etaTaxSubtype ?? input.defaultTaxSubtype ?? "V009").trim();

    if (itemType !== "EGS" && itemType !== "GS1") {
      errors.push({
        code: "INVALID_ETA_ITEM_TYPE",
        message: `Line ${line.lineNo} (${line.productName}) has invalid etaItemType "${itemType}".`,
        target: `itemData[${line.lineNo - 1}].itemType`,
      });
    }
    if (itemCode.length === 0) {
      errors.push({
        code: "MISSING_ETA_ITEM_CODE",
        message: `Line ${line.lineNo} (${line.productName}) is missing etaItemCode (EGS/GS1).`,
        target: `itemData[${line.lineNo - 1}].itemCode`,
      });
    }
    if (unitType.length === 0) {
      errors.push({
        code: "MISSING_ETA_UNIT_CODE",
        message: `Line ${line.lineNo} (${line.productName}) is missing etaUnitCode.`,
        target: `itemData[${line.lineNo - 1}].unitType`,
      });
    }

    // Exact integer-piastre line derivation from immutable sale snapshot:
    // total = netSale + lineTax; totalSale = netSale + lineDiscount.
    const lineTotal = Math.max(0, Math.trunc(line.lineTotal));
    const lineTax = Math.max(0, Math.trunc(line.lineTax));
    const lineDiscount = Math.max(0, Math.trunc(line.lineDiscount));
    const netSale = Math.max(0, lineTotal - lineTax);
    const totalSale = netSale + lineDiscount;
    const qtyMilli = Math.max(1, Math.trunc(line.quantityMilli));
    // Compute tax-exclusive unit price in integer piastres if line is tax-inclusive
    // or match unitPrice when already tax-exclusive.
    const unitPriceExVat =
      qtyMilli === 1000
        ? totalSale
        : Math.max(0, Math.trunc(Number((BigInt(totalSale) * 1000n + BigInt(qtyMilli) / 2n) / BigInt(qtyMilli))));

    totalSalesSum += totalSale;
    totalCommercialDiscountSum += lineDiscount;
    totalNetSum += netSale;

    const taxableItems: Array<{ readonly [k: string]: EtaValue | undefined }> = [];
    if (lineTax > 0 || line.vatRateBp > 0) {
      taxTotalsMap.set(taxType, (taxTotalsMap.get(taxType) ?? 0) + lineTax);
      taxableItems.push({
        taxType,
        amount: etaDecimal(formatPiastresEtaDecimal(lineTax)),
        subType: taxSubtype,
        rate: etaDecimal(formatBasisPointsEtaDecimal(Math.max(0, Math.trunc(line.vatRateBp)))),
      });
    }

    const commercialDiscountData: Array<{ readonly [k: string]: EtaValue | undefined }> =
      lineDiscount > 0
        ? [
            {
              amount: etaDecimal(formatPiastresEtaDecimal(lineDiscount)),
              description: "Line Discount",
            },
          ]
        : [];

    itemData.push({
      internalCode: line.productId,
      description: line.productName.trim().slice(0, 500),
      itemType,
      itemCode,
      unitType,
      quantity: etaDecimal(formatMilliEtaDecimal(qtyMilli)),
      unitPrice: etaDecimal(formatPiastresEtaDecimal(unitPriceExVat)),
      netSale: etaDecimal(formatPiastresEtaDecimal(netSale)),
      totalSale: etaDecimal(formatPiastresEtaDecimal(totalSale)),
      total: etaDecimal(formatPiastresEtaDecimal(lineTotal)),
      ...(commercialDiscountData.length > 0 ? { commercialDiscountData } : {}),
      ...(taxableItems.length > 0 ? { taxableItems } : {}),
    });
  }

  if (errors.length > 0) {
    return { ok: false, errors };
  }

  const invoiceDiscount = Math.max(0, Math.trunc(input.invoiceDiscountPiastres));
  const netAmount = totalNetSum;
  const totalAmount = Math.max(0, Math.trunc(input.totalPiastres));

  const taxTotals = Array.from(taxTotalsMap.entries())
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([taxType, amount]) => ({
      taxType,
      amount: etaDecimal(formatPiastresEtaDecimal(amount)),
    }));

  const header: { [k: string]: EtaValue | undefined } = {
    dateTimeIssued: input.dateTimeIssuedUtc,
    receiptNumber: input.receiptNumber,
    uuid: "",
    previousUUID: input.previousUuid,
    ...(input.referenceOldUuid ? { referenceOldUUID: input.referenceOldUuid } : {}),
    currency: "EGP",
    ...(input.receiptType === "r" && input.referenceUuid
      ? { referenceUUID: input.referenceUuid.trim() }
      : {}),
  };

  const buyerType = input.buyerType ?? "P";
  const buyer: { [k: string]: EtaValue | undefined } = {
    type: buyerType,
    ...(input.buyerId ? { id: input.buyerId.trim() } : {}),
    ...(input.buyerName ? { name: input.buyerName.trim() } : {}),
  };

  const baseReceipt: {
    readonly header: { readonly [k: string]: EtaValue | undefined };
    readonly [k: string]: EtaValue | undefined;
  } = {
    header,
    documentType: {
      receiptType: input.receiptType,
      typeVersion: "1.2",
    },
    seller: {
      rin,
      companyTradeName: input.companyTradeName.trim(),
      branchCode,
      branchAddress: {
        country: (input.branchAddress.country ?? "EG").trim() || "EG",
        governorate: (input.branchAddress.governorate ?? "Cairo").trim() || "Cairo",
        regionCity: (input.branchAddress.regionCity ?? "Cairo").trim() || "Cairo",
        street: (input.branchAddress.street ?? "Main St").trim() || "Main St",
        buildingNumber: (input.branchAddress.buildingNumber ?? "1").trim() || "1",
      },
      deviceSerialNumber: serialNo,
      activityCode,
    },
    buyer,
    itemData,
    totalSales: etaDecimal(formatPiastresEtaDecimal(totalSalesSum)),
    totalCommercialDiscount: etaDecimal(
      formatPiastresEtaDecimal(totalCommercialDiscountSum)
    ),
    totalItemsDiscount: etaDecimal("0.00"),
    ...(invoiceDiscount > 0
      ? {
          extraReceiptDiscountData: [
            {
              amount: etaDecimal(formatPiastresEtaDecimal(invoiceDiscount)),
              description: "Invoice Discount",
            },
          ],
        }
      : {}),
    netAmount: etaDecimal(formatPiastresEtaDecimal(netAmount)),
    feesAmount: etaDecimal("0.00"),
    totalAmount: etaDecimal(formatPiastresEtaDecimal(totalAmount)),
    taxTotals,
    paymentMethod: input.paymentMethod,
  };

  const uuid = computeEtaReceiptUuid(baseReceipt);
  const finalizedReceipt = {
    ...baseReceipt,
    header: {
      ...baseReceipt.header,
      uuid,
    },
  };

  const qrUrl = buildEtaQrString({
    environment: input.environment,
    uuid,
    dateTimeIssuedUtc: input.dateTimeIssuedUtc,
    totalPiastres: totalAmount,
    issuerRin: rin,
  });

  return {
    ok: true,
    uuid,
    qrUrl,
    receipt: finalizedReceipt,
    receiptJson: stringifyEtaJson(finalizedReceipt),
  };
}
