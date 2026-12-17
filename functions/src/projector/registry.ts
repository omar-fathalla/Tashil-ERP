import { SYNC_PUSH_COLLECTION_SPECS } from "../core/syncPushLogic";
import { isValidUlid } from "../core/ulid";
import { PermanentProjectionError } from "./errorClassification";

/**
 * Canonical stock movement source types (`core-schema §5.1`).
 * Never change the meaning of an existing value; new modules may add new types.
 */
export type StockMovementSourceType =
  | "OPENING"
  | "PURCHASE"
  | "PURCHASE_RETURN"
  | "SALE"
  | "SALE_RETURN"
  | "TRANSFER_OUT"
  | "TRANSFER_IN"
  | "COUNT"
  | "WASTE";

/**
 * Pure stock movement derived from a single immutable document line.
 */
export interface DerivedStockMovement {
  readonly movementId: string;
  readonly branchId: string;
  readonly productId: string;
  /** Signed quantity in base-unit thousandths: positive = in, negative = out. */
  readonly quantityMilli: number;
  /** Unit cost in integer piastres per base unit. */
  readonly unitCost: number;
  /**
   * `true` when the source line explicitly supplied `unitCost` or `costPrice`
   * (including explicit `0` for bonus/free PURCHASE lines); `false` when
   * omitted so legacy/imported lines fall back to the product's `costPrice`.
   */
  readonly hasExplicitUnitCost?: boolean;
  readonly sourceType: StockMovementSourceType;
  readonly sourceId: string;
  readonly lineNo: number;
  readonly deviceId: string;
  readonly deviceSeq: number;
  readonly createdBy: string | null;
  readonly occurredAtMs: number;
  readonly businessDay: string;
  /** `true` for PURCHASE movements that update company weighted average cost. */
  readonly updatesWeightedCost: boolean;
}

/**
 * Pure party account ledger entry derived from a credit document (`TAS2-43`,
 * `TAS2-39`, `docs/database/tashil-erp.dbml` `account_entries` &
 * `party_balances`).
 *
 * Sign convention (`tashil-erp.dbml`): `balance = sum(debit - credit)` where
 * `+` means they owe us and `-` means we owe them.
 * - Credit `sales`           → `debit: creditPaid`   (`deltaBalance = +creditPaid`, increases customer receivable)
 * - Credit `saleReturns`     → `credit: creditRefund` (`deltaBalance = -creditRefund`, reduces customer receivable)
 * - Credit `purchases`       → `credit: total`       (`deltaBalance = -total`, increases payable to supplier)
 * - Credit `purchaseReturns` → `debit: total`        (`deltaBalance = +total`, reduces payable to supplier)
 * - Credit `purchaseVoids`   → `debit: total`        (`deltaBalance = +total`, reduces payable to supplier)
 */
export type PartyLedgerSourceType =
  | "SALE"
  | "SALE_RETURN"
  | "PURCHASE"
  | "PURCHASE_RETURN"
  | "PURCHASE_VOID"
  | "VOUCHER"
  | "OPENING";

export interface DerivedPartyLedgerEntry {
  readonly entryId: string;
  readonly partyBalanceId: string;
  readonly partyType: "supplier" | "customer";
  readonly partyId: string;
  readonly branchId: string | null;
  readonly debit: number;
  readonly credit: number;
  readonly deltaBalance: number;
  readonly sourceType: PartyLedgerSourceType;
  readonly sourceId: string;
  readonly deviceId: string;
  readonly deviceSeq: number;
  readonly createdBy: string | null;
  readonly occurredAtMs: number;
  readonly businessDay: string;
}

/**
 * Deterministic `accountEntries` document ID (`tashil-erp.dbml`):
 * `{sourceType}_{sourceId}`.
 */
export function buildAccountEntryId(
  sourceType: PartyLedgerSourceType,
  sourceId: string
): string {
  return `${sourceType}_${sourceId}`;
}

/**
 * Deterministic `partyBalances` document ID (`core-schema §4.1–§4.2`):
 * `{partyType}_{partyId}`.
 */
export function buildPartyBalanceId(
  partyType: "supplier" | "customer",
  partyId: string
): string {
  return `${partyType}_${partyId}`;
}

/**
 * Context passed to every registered collection projector mapper.
 */
export interface DocumentProjectionContext {
  readonly companyId: string;
  readonly collection: string;
  readonly docId: string;
  readonly deviceId: string;
  readonly deviceSeq: number;
  readonly occurredAtMs: number;
  readonly businessDay: string;
  readonly data: Record<string, unknown>;
}

/**
 * Pure mapper converting one immutable device document into zero or more
 * deterministic stock movements. Later systems register their own mappers via
 * [registerCollectionProjector].
 */
export type CollectionProjectorMapper = (
  ctx: DocumentProjectionContext
) => DerivedStockMovement[];

/**
 * Deterministic `stockMovements` document ID (`core-schema §5.1`,
 * `sync-strategy §10.2(5)`): `{SOURCE}_{sourceId}_{lineNo}`.
 */
export function buildStockMovementId(
  sourceType: StockMovementSourceType,
  sourceId: string,
  lineNo: number
): string {
  return `${sourceType}_${sourceId}_${lineNo}`;
}

/**
 * Deterministic `stockLevels` document ID (`core-schema §5.2`):
 * `{branchId}_{productId}`.
 */
export function buildStockLevelId(branchId: string, productId: string): string {
  return `${branchId}_${productId}`;
}

/**
 * Deterministic negative-stock alert document ID under `stockAlerts`:
 * `{branchId}_{productId}_negative`.
 */
export function buildNegativeStockAlertId(
  branchId: string,
  productId: string
): string {
  return `${branchId}_${productId}_negative`;
}

/**
 * Weighted average cost formula (`core-schema §5.3`, integer piastres):
 *
 * `newCost = roundDiv(oldQty * oldCost + inQty * inCost, oldQty + inQty)`
 * using half-away-from-zero integer division (BigInt to avoid 53-bit overflow).
 * When `oldQty <= 0`, returns `inCost`.
 */
export function computeWeightedAverageCost(
  oldQtyMilli: number,
  oldCostPiastres: number,
  inQtyMilli: number,
  inCostPiastres: number
): number {
  if (
    !Number.isSafeInteger(oldQtyMilli) ||
    !Number.isSafeInteger(oldCostPiastres) ||
    !Number.isSafeInteger(inQtyMilli) ||
    !Number.isSafeInteger(inCostPiastres)
  ) {
    throw new PermanentProjectionError(
      "Weighted average cost inputs must be safe integers."
    );
  }
  if (inQtyMilli <= 0) {
    return oldCostPiastres;
  }
  if (oldQtyMilli <= 0) {
    return inCostPiastres;
  }

  const oldQty = BigInt(oldQtyMilli);
  const oldCost = BigInt(oldCostPiastres);
  const inQty = BigInt(inQtyMilli);
  const inCost = BigInt(inCostPiastres);
  const numerator = oldQty * oldCost + inQty * inCost;
  const denominator = oldQty + inQty;

  // Half away from zero (matching core-schema §1.4 / money.ts).
  const negative = numerator < 0n;
  const absNum = negative ? -numerator : numerator;
  const quotient = (absNum * 2n + denominator) / (denominator * 2n);
  const result = negative ? -quotient : quotient;
  return Number(result);
}

function readRequiredString(
  obj: Record<string, unknown>,
  field: string
): string {
  const val = obj[field];
  if (typeof val !== "string" || val.trim().length === 0) {
    throw new PermanentProjectionError(`Missing required string field "${field}".`);
  }
  return val;
}

function readSafeInt(
  obj: Record<string, unknown>,
  field: string,
  fallback?: number
): number {
  const val = obj[field];
  if (val === undefined || val === null) {
    if (fallback !== undefined) return fallback;
    throw new PermanentProjectionError(`Missing required integer field "${field}".`);
  }
  if (typeof val !== "number" || !Number.isSafeInteger(val)) {
    throw new PermanentProjectionError(
      `Field "${field}" must be a safe integer (got ${String(val)}).`
    );
  }
  return val;
}

function extractLinesArray(
  data: Record<string, unknown>
): Array<Record<string, unknown>> {
  const raw = data.lines !== undefined ? data.lines : data.items;
  if (raw === undefined || raw === null) {
    return [];
  }
  if (!Array.isArray(raw)) {
    throw new PermanentProjectionError(
      "Document lines/items field must be an array when present."
    );
  }
  const out: Array<Record<string, unknown>> = [];
  for (let i = 0; i < raw.length; i++) {
    const entry = raw[i];
    if (typeof entry !== "object" || entry === null || Array.isArray(entry)) {
      throw new PermanentProjectionError(
        `Document line at index ${i} must be an object.`
      );
    }
    out.push(entry as Record<string, unknown>);
  }
  return out;
}

function mapLineMovements(
  ctx: DocumentProjectionContext,
  options: {
    sourceType: StockMovementSourceType;
    branchField: "branchId" | "fromBranchId" | "toBranchId";
    sign: 1 | -1 | "signed";
    qtyField?: "quantityMilli" | "diffMilli";
    requireRestockTrue?: boolean;
    updatesWeightedCost?: boolean;
    allowZeroQty?: boolean;
  }
): DerivedStockMovement[] {
  const lines = extractLinesArray(ctx.data);
  if (lines.length === 0) {
    return [];
  }

  if (options.requireRestockTrue && ctx.data.restock === false) {
    return [];
  }

  const branchId = readRequiredString(ctx.data, options.branchField);
  if (!isValidUlid(branchId)) {
    throw new PermanentProjectionError(
      `Invalid ULID for "${options.branchField}": "${branchId}".`
    );
  }

  const rawCreatedBy =
    typeof ctx.data.createdBy === "string" ? ctx.data.createdBy.trim() : "";
  const createdBy = rawCreatedBy.length > 0 ? rawCreatedBy : null;

  const seenLineNos = new Set<number>();
  const movements: DerivedStockMovement[] = [];

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]!;
    if (line.trackStock === false) {
      continue;
    }
    if (options.requireRestockTrue && line.restock === false) {
      continue;
    }

    const lineNo = readSafeInt(line, "lineNo", i + 1);
    if (lineNo < 1) {
      throw new PermanentProjectionError(
        `Invalid lineNo (${lineNo}) on ${ctx.collection}/${ctx.docId}.`
      );
    }
    if (seenLineNos.has(lineNo)) {
      throw new PermanentProjectionError(
        `Duplicate lineNo (${lineNo}) on ${ctx.collection}/${ctx.docId}.`
      );
    }
    seenLineNos.add(lineNo);

    const productId = readRequiredString(line, "productId");
    if (!isValidUlid(productId)) {
      throw new PermanentProjectionError(
        `Invalid productId ULID "${productId}" on line ${lineNo}.`
      );
    }

    const rawQty =
      options.qtyField === "diffMilli"
        ? line.diffMilli !== undefined
          ? readSafeInt(line, "diffMilli")
          : readSafeInt(line, "quantityMilli")
        : readSafeInt(line, "quantityMilli");

    // Factor conversion: if `baseQuantityMilli` is supplied, prefer it;
    // otherwise `quantityMilli` is already in base-unit thousandths.
    const baseQty =
      line.baseQuantityMilli !== undefined
        ? readSafeInt(line, "baseQuantityMilli")
        : rawQty;

    let signedQty: number;
    if (options.sign === "signed") {
      if (baseQty === 0) {
        continue; // Zero count variance produces no stock movement.
      }
      signedQty = baseQty;
    } else {
      if (baseQty === 0 && options.allowZeroQty) {
        continue; // Zero-received transfer line recorded as full shortage without a movement.
      }
      if (baseQty <= 0) {
        throw new PermanentProjectionError(
          `Line ${lineNo} quantityMilli must be > 0 (got ${baseQty}).`
        );
      }
      signedQty = options.sign === 1 ? baseQty : -baseQty;
    }

    const hasExplicitUnitCost =
      line.unitCost !== undefined || line.costPrice !== undefined;
    const unitCost =
      line.unitCost !== undefined
        ? readSafeInt(line, "unitCost")
        : line.costPrice !== undefined
          ? readSafeInt(line, "costPrice")
          : 0;
    if (unitCost < 0) {
      throw new PermanentProjectionError(
        `Line ${lineNo} unitCost must be >= 0 (got ${unitCost}).`
      );
    }

    movements.push({
      movementId: buildStockMovementId(options.sourceType, ctx.docId, lineNo),
      branchId,
      productId,
      quantityMilli: signedQty,
      unitCost,
      hasExplicitUnitCost,
      sourceType: options.sourceType,
      sourceId: ctx.docId,
      lineNo,
      deviceId: ctx.deviceId,
      deviceSeq: ctx.deviceSeq,
      createdBy,
      occurredAtMs: ctx.occurredAtMs,
      businessDay: ctx.businessDay,
      updatesWeightedCost: options.updatesWeightedCost === true,
    });
  }

  return movements;
}

const noopMapper: CollectionProjectorMapper = () => [];

/**
 * Default built-in projector registry covering every document collection
 * accepted by `syncPush` (`core-schema §5.1`, `sync-strategy §12.4(4)`).
 *
 * Non-stock device documents register a no-op mapper so per-device `appliedSeq`
 * still advances in strict order across mixed streams (e.g. shift -> sale ->
 * auditLog -> sale).
 */
function createDefaultRegistry(): Map<string, CollectionProjectorMapper> {
  const map = new Map<string, CollectionProjectorMapper>();

  // Register every syncPush collection as no-op first so no device seq stalls.
  for (const collection of Object.keys(SYNC_PUSH_COLLECTION_SPECS)) {
    map.set(collection, noopMapper);
  }

  // Stock-affecting collections (`core-schema §5.1`).
  map.set("sales", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "SALE",
      branchField: "branchId",
      sign: -1,
    })
  );
  map.set("saleReturns", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "SALE_RETURN",
      branchField: "branchId",
      sign: 1,
      requireRestockTrue: true,
    })
  );
  map.set("purchases", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "PURCHASE",
      branchField: "branchId",
      sign: 1,
      updatesWeightedCost: true,
    })
  );
  // `purchaseVoids` and `purchaseReturns` emit outbound `PURCHASE_RETURN`
  // movements at the original purchase `unitCost` and intentionally do NOT
  // recompute `products.costPrice`: per `core-schema §5.3` moving weighted
  // average, only inbound `PURCHASE`/`OPENING` receipts update `costPrice` so
  // COGS booked on intervening sales remains consistent and backing out stock
  // after partial sales can never yield unstable/negative average costs.
  map.set("purchaseVoids", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "PURCHASE_RETURN",
      branchField: "branchId",
      sign: -1,
    })
  );
  map.set("purchaseReturns", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "PURCHASE_RETURN",
      branchField: "branchId",
      sign: -1,
    })
  );
  map.set("openingBalances", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "OPENING",
      branchField: "branchId",
      sign: 1,
      updatesWeightedCost: true,
    })
  );
  map.set("stockTransfers", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "TRANSFER_OUT",
      branchField: "fromBranchId",
      sign: -1,
    })
  );
  map.set("transferReceipts", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "TRANSFER_IN",
      branchField: "toBranchId",
      sign: 1,
      allowZeroQty: true,
    })
  );
  map.set("stockCounts", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "COUNT",
      branchField: "branchId",
      sign: "signed",
      qtyField: "diffMilli",
    })
  );
  map.set("stockWaste", (ctx) =>
    mapLineMovements(ctx, {
      sourceType: "WASTE",
      branchField: "branchId",
      sign: -1,
    })
  );

  return map;
}

const projectorRegistry = createDefaultRegistry();

/**
 * Registers (or overrides) a collection's projector mapper so later systems
 * can plug in their doc-type → movements mapping cleanly (`05-sync-engine.md`).
 */
export function registerCollectionProjector(
  collection: string,
  mapper: CollectionProjectorMapper
): void {
  if (!collection || collection.trim().length === 0) {
    throw new Error("Collection name must be non-empty.");
  }
  projectorRegistry.set(collection, mapper);
}

/**
 * Restores the built-in default projector registry (intended for unit tests).
 */
export function resetProjectorRegistry(): void {
  projectorRegistry.clear();
  for (const [k, v] of createDefaultRegistry()) {
    projectorRegistry.set(k, v);
  }
}

/** Returns `true` if [collection] is handled by the device projector. */
export function isProjectedCollection(collection: string): boolean {
  return projectorRegistry.has(collection);
}

/** Lists all currently registered projected collection names. */
export function listProjectedCollections(): string[] {
  return [...projectorRegistry.keys()];
}

/**
 * Derives deterministic stock movements for a document using the registered
 * mapper for `ctx.collection`.
 */
export function deriveMovementsForDocument(
  ctx: DocumentProjectionContext
): DerivedStockMovement[] {
  const mapper = projectorRegistry.get(ctx.collection);
  if (!mapper) {
    return [];
  }
  return mapper(ctx);
}

const CASH_CUSTOMER_IDS = new Set<string>([
  "cash_customer",
  "00000000000000000000000000",
]);

function isCashCustomerId(id: string): boolean {
  return CASH_CUSTOMER_IDS.has(id);
}

function extractCreditAmountFromTenders(rawList: unknown): number {
  if (!Array.isArray(rawList)) {
    return 0;
  }
  let creditTotal = 0;
  for (const item of rawList) {
    if (typeof item !== "object" || item === null || Array.isArray(item)) {
      continue;
    }
    const record = item as Record<string, unknown>;
    if (record.method !== "credit") {
      continue;
    }
    const amount = record.amount;
    if (
      typeof amount === "number" &&
      Number.isSafeInteger(amount) &&
      amount > 0
    ) {
      creditTotal += amount;
    }
  }
  return creditTotal;
}

/**
 * Derives deterministic party ledger entries (`accountEntries` + `partyBalances`)
 * for credit customer (`sales`, `saleReturns`) and supplier (`purchases`,
 * `purchaseReturns`, `purchaseVoids`) documents (`TAS2-43` AC #3, `TAS2-39`,
 * `docs/database/tashil-erp.dbml`).
 *
 * Cash-only documents and documents without a linked registered party ULID
 * produce no entries.
 */
export function derivePartyLedgerEntriesForDocument(
  ctx: DocumentProjectionContext
): DerivedPartyLedgerEntry[] {
  const branchId =
    typeof ctx.data.branchId === "string" && ctx.data.branchId.trim().length > 0
      ? ctx.data.branchId.trim()
      : null;
  const rawCreatedBy =
    typeof ctx.data.createdBy === "string" ? ctx.data.createdBy.trim() : "";
  const createdBy = rawCreatedBy.length > 0 ? rawCreatedBy : null;

  // Customer credit sales & sale returns/voids (`TAS2-39`).
  if (ctx.collection === "sales" || ctx.collection === "saleReturns") {
    const rawCustomerId =
      typeof ctx.data.customerId === "string" ? ctx.data.customerId.trim() : "";
    if (
      !rawCustomerId ||
      isCashCustomerId(rawCustomerId) ||
      !isValidUlid(rawCustomerId)
    ) {
      return [];
    }

    if (ctx.collection === "sales") {
      const creditPaid = extractCreditAmountFromTenders(ctx.data.payments);
      if (creditPaid <= 0) {
        return [];
      }
      return [
        {
          entryId: buildAccountEntryId("SALE", ctx.docId),
          partyBalanceId: buildPartyBalanceId("customer", rawCustomerId),
          partyType: "customer",
          partyId: rawCustomerId,
          branchId,
          debit: creditPaid,
          credit: 0,
          deltaBalance: creditPaid,
          sourceType: "SALE",
          sourceId: ctx.docId,
          deviceId: ctx.deviceId,
          deviceSeq: ctx.deviceSeq,
          createdBy,
          occurredAtMs: ctx.occurredAtMs,
          businessDay: ctx.businessDay,
        },
      ];
    }

    // `saleReturns`: prefer structured `refunds` array (handles mixed-tender
    // voids); fall back to `refundMethod === "credit"` + `total` when absent.
    const refundsList = ctx.data.refunds;
    let creditRefund = 0;
    if (Array.isArray(refundsList) && refundsList.length > 0) {
      creditRefund = extractCreditAmountFromTenders(refundsList);
    } else if (
      ctx.data.refundMethod === "credit" &&
      typeof ctx.data.total === "number" &&
      Number.isSafeInteger(ctx.data.total) &&
      ctx.data.total > 0
    ) {
      creditRefund = ctx.data.total;
    }
    if (creditRefund <= 0) {
      return [];
    }
    return [
      {
        entryId: buildAccountEntryId("SALE_RETURN", ctx.docId),
        partyBalanceId: buildPartyBalanceId("customer", rawCustomerId),
        partyType: "customer",
        partyId: rawCustomerId,
        branchId,
        debit: 0,
        credit: creditRefund,
        deltaBalance: -creditRefund,
        sourceType: "SALE_RETURN",
        sourceId: ctx.docId,
        deviceId: ctx.deviceId,
        deviceSeq: ctx.deviceSeq,
        createdBy,
        occurredAtMs: ctx.occurredAtMs,
        businessDay: ctx.businessDay,
      },
    ];
  }

  // Customer receipt & supplier payment vouchers (`TAS2-46`, `tashil-erp.dbml`).
  // - Receipt from customer (`kind === "receipt"`, `customerId`): reduces
  //   customer receivable (`credit: amount`, `deltaBalance: -amount`); a void
  //   voucher (`voidOfId` set) reverses it (`debit: amount`, `+amount`).
  // - Payment to supplier (`kind === "payment"`, `supplierId`): reduces
  //   supplier payable (`debit: amount`, `deltaBalance: +amount`); a void
  //   voucher (`voidOfId` set) reverses it (`credit: amount`, `-amount`).
  if (ctx.collection === "vouchers") {
    const kind = ctx.data.kind;
    const amount = ctx.data.amount;
    if (
      typeof amount !== "number" ||
      !Number.isSafeInteger(amount) ||
      amount <= 0
    ) {
      return [];
    }
    const isVoid =
      typeof ctx.data.voidOfId === "string" &&
      ctx.data.voidOfId.trim().length > 0;

    if (kind === "receipt") {
      const rawCustomerId =
        typeof ctx.data.customerId === "string"
          ? ctx.data.customerId.trim()
          : "";
      if (
        !rawCustomerId ||
        isCashCustomerId(rawCustomerId) ||
        !isValidUlid(rawCustomerId)
      ) {
        return [];
      }
      const debit = isVoid ? amount : 0;
      const credit = isVoid ? 0 : amount;
      return [
        {
          entryId: buildAccountEntryId("VOUCHER", ctx.docId),
          partyBalanceId: buildPartyBalanceId("customer", rawCustomerId),
          partyType: "customer",
          partyId: rawCustomerId,
          branchId,
          debit,
          credit,
          deltaBalance: debit - credit,
          sourceType: "VOUCHER",
          sourceId: ctx.docId,
          deviceId: ctx.deviceId,
          deviceSeq: ctx.deviceSeq,
          createdBy,
          occurredAtMs: ctx.occurredAtMs,
          businessDay: ctx.businessDay,
        },
      ];
    }

    if (kind === "payment") {
      const rawSupplierId =
        typeof ctx.data.supplierId === "string"
          ? ctx.data.supplierId.trim()
          : "";
      if (!rawSupplierId || !isValidUlid(rawSupplierId)) {
        return [];
      }
      const debit = isVoid ? 0 : amount;
      const credit = isVoid ? amount : 0;
      return [
        {
          entryId: buildAccountEntryId("VOUCHER", ctx.docId),
          partyBalanceId: buildPartyBalanceId("supplier", rawSupplierId),
          partyType: "supplier",
          partyId: rawSupplierId,
          branchId,
          debit,
          credit,
          deltaBalance: debit - credit,
          sourceType: "VOUCHER",
          sourceId: ctx.docId,
          deviceId: ctx.deviceId,
          deviceSeq: ctx.deviceSeq,
          createdBy,
          occurredAtMs: ctx.occurredAtMs,
          businessDay: ctx.businessDay,
        },
      ];
    }

    return [];
  }

  // Supplier credit receiving documents (`purchases`, `purchaseReturns`, `purchaseVoids`).
  let sourceType: PartyLedgerSourceType;
  let isCreditReduction: boolean;

  if (ctx.collection === "purchases") {
    sourceType = "PURCHASE";
    isCreditReduction = false;
  } else if (ctx.collection === "purchaseReturns") {
    sourceType = "PURCHASE_RETURN";
    isCreditReduction = true;
  } else if (ctx.collection === "purchaseVoids") {
    sourceType = "PURCHASE_VOID";
    isCreditReduction = true;
  } else {
    return [];
  }

  if (ctx.data.paymentMethod !== "credit") {
    return [];
  }

  const rawSupplierId =
    typeof ctx.data.supplierId === "string" ? ctx.data.supplierId.trim() : "";
  if (!rawSupplierId || !isValidUlid(rawSupplierId)) {
    return [];
  }

  const total = ctx.data.total;
  if (typeof total !== "number" || !Number.isSafeInteger(total) || total <= 0) {
    return [];
  }

  const debit = isCreditReduction ? total : 0;
  const credit = isCreditReduction ? 0 : total;

  return [
    {
      entryId: buildAccountEntryId(sourceType, ctx.docId),
      partyBalanceId: buildPartyBalanceId("supplier", rawSupplierId),
      partyType: "supplier",
      partyId: rawSupplierId,
      branchId,
      debit,
      credit,
      deltaBalance: debit - credit,
      sourceType,
      sourceId: ctx.docId,
      deviceId: ctx.deviceId,
      deviceSeq: ctx.deviceSeq,
      createdBy,
      occurredAtMs: ctx.occurredAtMs,
      businessDay: ctx.businessDay,
    },
  ];
}
