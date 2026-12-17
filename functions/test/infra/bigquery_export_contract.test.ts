import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { getApps, initializeApp } from "firebase-admin/app";
import {
  getFirestore,
  Timestamp,
  type Firestore,
} from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { roundMulDiv } from "../../src/core/money";
import { SYNC_PUSH_COLLECTION_SPECS } from "../../src/core/syncPushLogic";
import { UlidFactory } from "../../src/core/ulid";
import {
  MASTER_COLLECTIONS,
  parseUpsertMasterRequest,
} from "../../src/core/upsertMasterLogic";
import { buildDailyProductSaleId } from "../../src/projector/dailyProductSales";
import { buildDailySummaryId } from "../../src/projector/dailySummary";
import { projectDeviceDocumentCore } from "../../src/projector/projectorEngine";
import { buildStockLevelId } from "../../src/projector/registry";
import { PROJECT_ID } from "../helpers/callable_client";

interface ExtensionCollectionEntry {
  readonly instanceId: string;
  readonly collectionPath: string;
  readonly tableId: string;
  readonly latestView: string;
  readonly category: "reference" | "documents" | "projections";
}

interface ExtensionsManifest {
  readonly extension: string;
  readonly location: string;
  readonly rawDataset: string;
  readonly reportsDataset: string;
  readonly timePartitioning: string;
  readonly timePartitioningFieldType: string;
  readonly clustering: readonly string[];
  readonly wildcardIds: boolean;
  readonly collections: readonly ExtensionCollectionEntry[];
}

interface BigQueryRawRow {
  readonly document_name: string;
  readonly document_id: string;
  readonly timestamp_ms: number;
  readonly operation: "CREATE" | "UPDATE" | "DELETE";
  readonly path_params: string;
  readonly data: string;
}

const REPO_ROOT = path.resolve(__dirname, "..", "..", "..");
const BQ_DIR = path.join(REPO_ROOT, "infra", "bigquery");
const MANIFEST_PATH = path.join(
  BQ_DIR,
  "extensions",
  "extensions.manifest.json"
);
const VIEWS_DIR = path.join(BQ_DIR, "views");
const RULES_PATH = path.join(REPO_ROOT, "firestore.rules");

/**
 * Faithful serializer matching `firebase/firestore-bigquery-export`:
 * converts Firestore `Timestamp` instances to `{ _seconds, _nanoseconds }`
 * JSON objects, preserves integers/booleans/strings/nulls verbatim.
 */
function serializeFirestoreValueForBigQuery(value: unknown): unknown {
  if (value === null || value === undefined) return null;
  if (value instanceof Timestamp) {
    return {
      _seconds: value.seconds,
      _nanoseconds: value.nanoseconds,
    };
  }
  if (Array.isArray(value)) {
    return value.map(serializeFirestoreValueForBigQuery);
  }
  if (typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (v !== undefined) {
        out[k] = serializeFirestoreValueForBigQuery(v);
      }
    }
    return out;
  }
  return value;
}

/**
 * Emulates BigQuery `JSON_VALUE(jsonStr, '$.a.b')`:
 * returns a scalar value as string, or `null` when missing, null, object, or array.
 */
function bqJsonValue(jsonStr: string, jsonPath: string): string | null {
  const raw = bqResolvePath(jsonStr, jsonPath);
  if (raw === undefined || raw === null) return null;
  if (typeof raw === "object") return null;
  return String(raw);
}

/**
 * Emulates BigQuery `JSON_QUERY(jsonStr, '$.a.b')`:
 * returns JSON-encoded value (including `'null'` for explicit JSON null), or
 * SQL `null` when the key does not exist.
 */
function bqJsonQuery(jsonStr: string, jsonPath: string): string | null {
  const raw = bqResolvePath(jsonStr, jsonPath);
  if (raw === undefined) return null;
  return JSON.stringify(raw);
}

function bqResolvePath(jsonStr: string, jsonPath: string): unknown {
  if (!jsonPath.startsWith("$.")) {
    throw new Error(`Unsupported JSON path: ${jsonPath}`);
  }
  let cur: unknown = JSON.parse(jsonStr);
  for (const segment of jsonPath.slice(2).split(".")) {
    if (cur === null || cur === undefined || typeof cur !== "object") {
      return undefined;
    }
    cur = (cur as Record<string, unknown>)[segment];
  }
  return cur;
}

function bqSafeCastInt64(value: string | null): number | null {
  if (value === null) return null;
  if (!/^-?\d+$/.test(value)) return null;
  const parsed = Number(value);
  return Number.isSafeInteger(parsed) ? parsed : null;
}

function bqSafeCastBool(value: string | null): boolean | null {
  if (value === "true") return true;
  if (value === "false") return false;
  return null;
}

function bqIsNotDeleted(dataJson: string): boolean {
  const deletedAt = bqJsonQuery(dataJson, "$.deletedAt");
  return deletedAt === null || deletedAt === "null";
}

function bqCoalesceTimestampMs(dataJson: string, field: string): number | null {
  const secs = bqSafeCastInt64(bqJsonValue(dataJson, `$.${field}._seconds`));
  if (secs !== null) {
    const nanos =
      bqSafeCastInt64(bqJsonValue(dataJson, `$.${field}._nanoseconds`)) ?? 0;
    return secs * 1000 + Math.trunc(nanos / 1_000_000);
  }
  const rawStr = bqJsonValue(dataJson, `$.${field}`);
  if (rawStr === null) return null;
  const asInt = bqSafeCastInt64(rawStr);
  if (asInt !== null) return asInt;
  const parsedIso = Date.parse(rawStr);
  return Number.isNaN(parsedIso) ? null : parsedIso;
}

function bqExtractDeviceTimeMs(dataJson: string): number | null {
  const directMs = bqSafeCastInt64(bqJsonValue(dataJson, "$.deviceTimeMs"));
  if (directMs !== null) return directMs;
  const directRaw = bqSafeCastInt64(bqJsonValue(dataJson, "$.deviceTime"));
  if (directRaw !== null) return directRaw;
  const secs = bqSafeCastInt64(bqJsonValue(dataJson, "$.deviceTime._seconds"));
  if (secs !== null) {
    const nanos =
      bqSafeCastInt64(bqJsonValue(dataJson, "$.deviceTime._nanoseconds")) ?? 0;
    return secs * 1000 + Math.trunc(nanos / 1_000_000);
  }
  return null;
}

/**
 * Extracts every `(latestView, jsonPath, isInt64Cast)` reference from a SQL
 * view file by pairing each `SELECT ... FROM ... <view>_raw_latest` block with
 * the `JSON_VALUE(data, '$....')` and `JSON_QUERY(data, '$....')` calls inside
 * that block.
 */
function extractSqlDataPathsByRawTable(sql: string): Map<
  string,
  Array<{
    readonly path: string;
    readonly fn: "JSON_VALUE" | "JSON_QUERY";
    readonly isInt64Cast: boolean;
  }>
> {
  const sqlNoComments = sql
    .split("\n")
    .filter((line) => !line.trimStart().startsWith("--"))
    .join("\n");

  const result = new Map<
    string,
    Array<{
      readonly path: string;
      readonly fn: "JSON_VALUE" | "JSON_QUERY";
      readonly isInt64Cast: boolean;
    }>
  >();

  // Split around each FROM `${PROJECT_ID}.${RAW_DATASET}.<table_raw_latest>` block
  const blockPattern =
    /SELECT[\s\S]*?FROM\s+`\$\{PROJECT_ID\}\.\$\{RAW_DATASET\}\.([a-z0-9_]+_raw_latest)`[\s\S]*?(?=\n\)|;\s*$)/g;
  const pathPattern =
    /(SAFE_CAST\s*\(\s*)?(JSON_VALUE|JSON_QUERY)\s*\(\s*data\s*,\s*'(\$\.[A-Za-z0-9_.]+)'\s*\)(\s*AS\s+INT64\s*\))?/g;

  for (const blockMatch of sqlNoComments.matchAll(blockPattern)) {
    const rawTable = blockMatch[1]!;
    const blockSql = blockMatch[0];
    const list = result.get(rawTable) ?? [];
    for (const pm of blockSql.matchAll(pathPattern)) {
      const fn = pm[2] as "JSON_VALUE" | "JSON_QUERY";
      const jsonPath = pm[3]!;
      const isInt64Cast = Boolean(pm[1] && pm[4]);
      if (!list.some((x) => x.path === jsonPath && x.fn === fn)) {
        list.push({ path: jsonPath, fn, isInt64Cast });
      }
    }
    result.set(rawTable, list);
  }
  return result;
}

describe("BigQuery export contract: manifest, Firestore writers & SQL views (TAS2-105)", () => {
  const manifest = JSON.parse(
    readFileSync(MANIFEST_PATH, "utf8")
  ) as ExtensionsManifest;
  const rulesText = readFileSync(RULES_PATH, "utf8");
  const viewFiles = readdirSync(VIEWS_DIR)
    .filter((f) => f.endsWith(".sql"))
    .sort();

  it("aligns extensions.manifest.json with firestore.rules, syncPush specs, master specs, and extension naming", () => {
    expect(manifest.extension).toBe("firebase/firestore-bigquery-export");
    expect(manifest.location).toBe("europe-west1");
    expect(manifest.timePartitioning).toBe("DAY");
    expect(manifest.timePartitioningFieldType).toBe("TIMESTAMP");
    expect(manifest.clustering).toEqual(["document_id"]);
    expect(manifest.wildcardIds).toBe(true);

    const masterSet = new Set<string>(MASTER_COLLECTIONS);
    const projectionSet = new Set<string>([
      "stockMovements",
      "dailySummaries",
      "dailyProductSales",
      "stockLevels",
    ]);

    for (const entry of manifest.collections) {
      const m = /^companies\/\{companyId\}\/([A-Za-z0-9]+)$/.exec(
        entry.collectionPath
      );
      expect(m, `Invalid collectionPath: ${entry.collectionPath}`).not.toBeNull();
      const collectionName = m![1]!;

      // Extension latestView contract: `<tableId>_raw_latest`
      expect(entry.latestView).toBe(`${entry.tableId}_raw_latest`);

      // Collection must be explicitly declared in firestore.rules
      expect(
        rulesText,
        `Missing Firestore Security Rules match for ${collectionName}`
      ).toContain(`/${collectionName}/`);

      // Data kind (`core-schema §1.6`) must match actual Cloud Functions writer
      if (entry.category === "reference") {
        expect(masterSet.has(collectionName)).toBe(true);
      } else if (entry.category === "documents") {
        expect(collectionName in SYNC_PUSH_COLLECTION_SPECS).toBe(true);
      } else {
        expect(projectionSet.has(collectionName)).toBe(true);
      }
    }
  });

  it("matches BigQuery INT64 stock valuation formula DIV(qty * price + 500, 1000) with roundMulDiv", () => {
    const bqStockValuation = (qtyMilli: number, pricePiastres: number): number =>
      qtyMilli > 0 ? Math.trunc((qtyMilli * pricePiastres + 500) / 1000) : 0;

    const samples: Array<[number, number, number]> = [
      [1000, 5000, 5000],
      [500, 1001, 501], // 500.5 -> 501 (half away from zero)
      [1500, 333, 500], // 499.5 -> 500 (half away from zero)
      [1255, 4333, 5438], // 5437.915 -> 5438
      [333, 1000, 333],
      [1, 499, 0], // 0.499 -> 0
      [1, 500, 1], // 0.500 -> 1
      [0, 5000, 0],
      [-2000, 5000, 0], // oversold clamped to 0 in valuation
    ];

    for (const [qty, price, expected] of samples) {
      expect(bqStockValuation(qty, price)).toBe(expected);
      if (qty >= 0) {
        expect(bqStockValuation(qty, price)).toBe(roundMulDiv(qty, price, 1000));
      }
    }
  });

  it("every BigQuery SQL view extracts only non-empty, schema-valid paths and uses $.deviceTimeMs on sales/returns", () => {
    const view02 = readFileSync(
      path.join(VIEWS_DIR, "02_v_sales_transactions.sql"),
      "utf8"
    );
    expect(view02).toContain("JSON_VALUE(data, '$.deviceTimeMs')");

    for (const file of viewFiles) {
      const sql = readFileSync(path.join(VIEWS_DIR, file), "utf8");
      const tablePaths = extractSqlDataPathsByRawTable(sql);
      expect(
        tablePaths.size,
        `Expected parsed raw_latest CTEs in ${file}`
      ).toBeGreaterThan(0);
    }
  });

  describe("Live Firestore emulator → BigQuery JSON export & 6-view reconciliation", () => {
    let db: Firestore;
    const ulids = new UlidFactory();
    const companyId = ulids.next();
    const branchId = ulids.next();
    const deletedBranchId = ulids.next();
    const categoryId = ulids.next();
    const productMilkId = ulids.next();
    const productCheeseId = ulids.next();
    const deletedProductId = ulids.next();
    const branchPriceId = `${branchId}_${productMilkId}_base`;
    const baseUnitId = ulids.next();
    const deviceId = ulids.next();
    const cashierId = ulids.next();

    const openingId = ulids.next();
    const sale1Id = ulids.next();
    const sale2Id = ulids.next();
    const return1Id = ulids.next();
    const expense1Id = ulids.next();
    const expenseVoidId = ulids.next();

    // 2026-12-16 10:00 UTC = 12:00 Cairo (businessDay = 20261216)
    const baseMs = Date.parse("2026-12-16T10:00:00.000Z");
    const businessDay = "20261216";

    const rawTables = new Map<string, BigQueryRawRow[]>();

    beforeAll(async () => {
      const app =
        getApps().length > 0
          ? getApps()[0]!
          : initializeApp({ projectId: PROJECT_ID });
      db = getFirestore(app);

      // 1) Write real master docs via `parseUpsertMasterRequest` validation
      const writeMaster = async (
        collection: string,
        docId: string,
        rawPayload: Record<string, unknown>,
        options?: { deleted?: boolean; serverFields?: Record<string, unknown> }
      ): Promise<void> => {
        const deleted = options?.deleted ?? false;
        const parsed = parseUpsertMasterRequest(
          {
            collection,
            id: docId,
            data: rawPayload,
          },
          companyId
        );
        const nowTs = Timestamp.fromMillis(baseMs - 40 * 24 * 60 * 60 * 1000);
        await db
          .doc(`companies/${companyId}/${collection}/${docId}`)
          .set({
            ...(parsed.data ?? {}),
            ...(options?.serverFields ?? {}),
            id: docId,
            companyId,
            revision: 1,
            createdAt: nowTs,
            updatedAt: nowTs,
            deletedAt: deleted ? Timestamp.fromMillis(baseMs) : null,
            updatedBy: cashierId,
          });
      };

      await writeMaster("branches", branchId, {
        name: "فرع المعادي",
        code: "MAADI",
        isActive: true,
      });
      await writeMaster(
        "branches",
        deletedBranchId,
        {
          name: "فرع محذوف",
          code: "DEL",
          isActive: true,
        },
        { deleted: true }
      );
      await writeMaster("categories", categoryId, {
        name: "ألبان ومنتجاتها",
        isActive: true,
      });
      await writeMaster(
        "products",
        productMilkId,
        {
          name: "لبن كامل الدسم",
          sku: "MILK-001",
          categoryId,
          baseUnitId,
          sellingPrice: 5000, // 50.00 EGP default (overridden to 55.00 below)
          minStockMilli: 5000, // 5 units
          trackStock: true,
          isActive: true,
        },
        { serverFields: { costPrice: 3000 } }
      );
      await writeMaster(
        "products",
        productCheeseId,
        {
          name: "جبنة بيضاء",
          sku: "CHS-002",
          categoryId,
          baseUnitId,
          sellingPrice: 7000,
          minStockMilli: 10000, // 10 units -> low stock test
          trackStock: true,
          isActive: true,
        },
        { serverFields: { costPrice: 4000 } }
      );
      await writeMaster(
        "products",
        deletedProductId,
        {
          name: "صنف محذوف",
          sku: "DEL-999",
          categoryId,
          baseUnitId,
          sellingPrice: 2000,
          minStockMilli: 1000,
          trackStock: true,
          isActive: true,
        },
        { deleted: true, serverFields: { costPrice: 1000 } }
      );
      await writeMaster("productBranchPrices", branchPriceId, {
        branchId,
        productId: productMilkId,
        productUnitId: null,
        sellingPrice: 5500, // 55.00 EGP override for branchId
      });

      // 2) Write real `syncPush` immutable documents and run production projector
      const pushAndProject = async (
        collection: string,
        docId: string,
        seq: number,
        occurredAtMs: number,
        payload: Record<string, unknown>
      ): Promise<void> => {
        const docData: Record<string, unknown> = {
          ...payload,
          id: docId,
          companyId,
          deviceId,
          deviceSeq: seq,
          deviceTime: Timestamp.fromMillis(occurredAtMs),
          deviceTimeMs: occurredAtMs,
          businessDay,
          payloadHash: `h_${seq}`,
          prevHash: seq === 1 ? "" : `h_${seq - 1}`,
          hashVersion: 1,
          serverReceivedAt: Timestamp.fromMillis(occurredAtMs + 100),
          flags: [],
        };
        await db
          .doc(`companies/${companyId}/${collection}/${docId}`)
          .set(docData);
        const res = await projectDeviceDocumentCore(db, {
          companyId,
          collection,
          docId,
          data: docData,
          nowMs: occurredAtMs + 200,
        });
        // When the Functions emulator is running (e.g. full Emulator Suite in
        // CI), the Firestore `onDocumentCreated` trigger may project the doc
        // before this direct call returns, yielding idempotent `already_applied`.
        expect(["applied", "already_applied"]).toContain(res.outcome);
      };

      // seq 1: openingBalances (+20 milk, +6 cheese)
      await pushAndProject("openingBalances", openingId, 1, baseMs, {
        branchId,
        createdBy: cashierId,
        lines: [
          {
            lineNo: 1,
            productId: productMilkId,
            quantityMilli: 20000,
            unitCost: 3000,
          },
          {
            lineNo: 2,
            productId: productCheeseId,
            quantityMilli: 6000,
            unitCost: 4000,
          },
        ],
      });

      // seq 2: Sale 1 (3 milk @ 5700 incl. 14% VAT = 17100, tax 2100, cash 20000, change 2900)
      await pushAndProject("sales", sale1Id, 2, baseMs + 60_000, {
        branchId,
        invoiceNo: "INV-D1-0001",
        createdBy: cashierId,
        cashierMemberId: cashierId,
        customerId: null,
        customerName: "عميل نقدي",
        subTotal: 17100,
        discount: 0,
        tax: 2100,
        total: 17100,
        paidTotal: 20000,
        changeDue: 2900,
        items: [
          {
            lineNo: 1,
            productId: productMilkId,
            productName: "لبن كامل الدسم",
            quantityMilli: 3000,
            baseQuantityMilli: 3000,
            unitPrice: 5700,
            unitCost: 3000,
            lineGross: 17100,
            lineDiscount: 0,
            lineTax: 2100,
            lineTotal: 17100,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 20000 }],
      });

      // seq 3: Sale 2 (1 cheese @ 11400 incl. 14% VAT, tax 1400, card 11400)
      await pushAndProject("sales", sale2Id, 3, baseMs + 120_000, {
        branchId,
        invoiceNo: "INV-D1-0002",
        createdBy: cashierId,
        cashierMemberId: cashierId,
        customerId: null,
        customerName: "عميل نقدي",
        subTotal: 11400,
        discount: 0,
        tax: 1400,
        total: 11400,
        paidTotal: 11400,
        changeDue: 0,
        items: [
          {
            lineNo: 1,
            productId: productCheeseId,
            productName: "جبنة بيضاء",
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitPrice: 11400,
            unitCost: 4000,
            lineGross: 11400,
            lineDiscount: 0,
            lineTax: 1400,
            lineTotal: 11400,
          },
        ],
        payments: [{ lineNo: 1, method: "card", amount: 11400 }],
      });

      // seq 4: Partial Return of 1 milk (5700 total, 700 tax, restock true, cash refund 5700)
      await pushAndProject("saleReturns", return1Id, 4, baseMs + 180_000, {
        branchId,
        returnNo: "RET-D1-0001",
        saleId: sale1Id,
        invoiceNo: "INV-D1-0001",
        createdBy: cashierId,
        customerId: null,
        customerName: "عميل نقدي",
        kind: "partial",
        reason: "تبديل عبوة",
        restock: true,
        subTotal: 5700,
        tax: 700,
        total: 5700,
        refundMethod: "cash",
        items: [
          {
            lineNo: 1,
            productId: productMilkId,
            productName: "لبن كامل الدسم",
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitPrice: 5700,
            unitCost: 3000,
            restock: true,
            lineTax: 700,
            lineTotal: 5700,
          },
        ],
        refunds: [{ lineNo: 1, method: "cash", amount: 5700 }],
      });

      // seq 5: Regular drawer expense (5000 piastres)
      await pushAndProject("expenses", expense1Id, 5, baseMs + 240_000, {
        branchId,
        expenseNo: "EXP-D1-0001",
        createdBy: cashierId,
        categoryId: ulids.next(),
        categoryName: "كهرباء ومياه",
        source: "drawer",
        amount: 5000,
        voidOfId: null,
      });

      // seq 6: Partial/full void of expense (-1500 piastres)
      await pushAndProject("expenses", expenseVoidId, 6, baseMs + 300_000, {
        branchId,
        expenseNo: "EXP-D1-0002",
        createdBy: cashierId,
        categoryId: (
          await db.doc(`companies/${companyId}/expenses/${expense1Id}`).get()
        ).data()!.categoryId,
        categoryName: "كهرباء ومياه",
        source: "drawer",
        amount: -1500,
        voidOfId: expense1Id,
      });

      // 3) Read ALL 11 manifest collections back from Firestore and serialize
      //    them into the exact `firebase/firestore-bigquery-export` raw format.
      for (const entry of manifest.collections) {
        const colName = entry.collectionPath.split("/").pop()!;
        const snap = await db
          .collection(`companies/${companyId}/${colName}`)
          .get();
        const rows: BigQueryRawRow[] = snap.docs.map((doc) => ({
          document_name: `projects/${PROJECT_ID}/databases/(default)/documents/companies/${companyId}/${colName}/${doc.id}`,
          document_id: doc.id,
          timestamp_ms: baseMs + 600_000,
          operation: "CREATE",
          path_params: JSON.stringify({ companyId }),
          data: JSON.stringify(serializeFirestoreValueForBigQuery(doc.data())),
        }));
        rawTables.set(entry.latestView, rows);
      }
    });

    it("exports non-empty documents for all 11 manifest collections and satisfies every SQL JSON path & INT64 type", () => {
      // Every single collection in extensions.manifest.json must have live rows
      for (const entry of manifest.collections) {
        const rows = rawTables.get(entry.latestView) ?? [];
        expect(
          rows.length,
          `Expected exported Firestore rows for ${entry.latestView}`
        ).toBeGreaterThan(0);
      }

      // Optional/fallback paths that may legitimately be null on specific rows
      const nullablePaths = new Set<string>([
        "$.deletedAt",
        "$.customerId",
        "$.voidOfId",
        "$.productUnitId",
        "$.createdAt", // Firestore Timestamp -> object, resolved via ._seconds
        "$.lastSaleAt", // Firestore Timestamp -> object, resolved via ._seconds
        "$.occurredAt", // Firestore Timestamp -> object, resolved via ._seconds
        "$.deviceTime", // Firestore Timestamp -> object, fallback after $.deviceTimeMs
        "$.deviceTime._nanoseconds",
      ]);

      for (const file of viewFiles) {
        const sql = readFileSync(path.join(VIEWS_DIR, file), "utf8");
        const tablePaths = extractSqlDataPathsByRawTable(sql);

        for (const [rawTable, refs] of tablePaths.entries()) {
          const rows = rawTables.get(rawTable) ?? [];
          expect(rows.length, `Missing rows for ${rawTable} in ${file}`).toBeGreaterThan(0);

          const activeRows = rows.filter((r) => bqIsNotDeleted(r.data));
          expect(activeRows.length).toBeGreaterThan(0);

          for (const ref of refs) {
            if (nullablePaths.has(ref.path)) continue;

            for (const row of activeRows) {
              if (ref.fn === "JSON_QUERY") {
                expect(
                  bqJsonQuery(row.data, ref.path),
                  `${file} -> ${rawTable} missing JSON_QUERY(${ref.path})`
                ).not.toBeNull();
                continue;
              }
              const val = bqJsonValue(row.data, ref.path);
              expect(
                val,
                `${file} -> ${rawTable} (${row.document_id}) missing JSON_VALUE(${ref.path})`
              ).not.toBeNull();

              if (ref.isInt64Cast) {
                expect(
                  bqSafeCastInt64(val),
                  `${file} -> ${rawTable} (${row.document_id}) non-INT64 value "${val}" for ${ref.path}`
                ).not.toBeNull();
              }
              if (ref.path === "$.businessDay") {
                expect(val).toMatch(/^\d{8}$/);
              }
            }
          }
        }
      }
    });

    it("excludes soft-deleted Firestore tombstones (Timestamp deletedAt) via JSON_QUERY filter", () => {
      const branchRows = rawTables.get("branches_raw_latest")!;
      expect(branchRows).toHaveLength(2);
      const activeBranches = branchRows.filter((r) => bqIsNotDeleted(r.data));
      expect(activeBranches.map((r) => r.document_id)).toEqual([branchId]);

      const productRows = rawTables.get("products_raw_latest")!;
      expect(productRows).toHaveLength(3);
      const activeProducts = productRows.filter((r) => bqIsNotDeleted(r.data));
      expect(activeProducts.map((r) => r.document_id).sort()).toEqual(
        [productMilkId, productCheeseId].sort()
      );
    });

    it("reconciles all 6 BigQuery reporting views 1:1 to the single piastre & milli-unit", () => {
      // View 01: v_daily_sales_and_profit
      const summaryRow = rawTables
        .get("daily_summaries_raw_latest")!
        .find((r) => r.document_id === buildDailySummaryId(branchId, businessDay))!;
      expect(summaryRow).toBeDefined();

      const v01 = {
        salesCount: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.salesCount"))!,
        returnsCount: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.returnsCount"))!,
        salesTotal: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.salesTotal"))!,
        returnsTotal: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.returnsTotal"))!,
        netSales: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.netSalesTotal"))!,
        taxTotal: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.taxTotal"))!,
        netRevExVat: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.netRevenueExVat"))!,
        costTotal: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.costTotal"))!,
        grossProfit: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.grossProfit"))!,
        expensesTotal: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.expensesTotal"))!,
        netProfit: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.netProfit"))!,
        payCash: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.byPayment.cash"))!,
        payCard: bqSafeCastInt64(bqJsonValue(summaryRow.data, "$.byPayment.card"))!,
      };
      // Sales: 17100 + 11400 = 28500; Return: 5700; Net sales: 22800; Tax: 2100+1400-700 = 2800
      // Net rev ex VAT: 20000; COGS: 9000+4000-3000 = 10000; Gross profit: 10000
      // Expenses: 5000 - 1500 = 3500; Net profit: 6500
      expect(v01).toEqual({
        salesCount: 2,
        returnsCount: 1,
        salesTotal: 28500,
        returnsTotal: 5700,
        netSales: 22800,
        taxTotal: 2800,
        netRevExVat: 20000,
        costTotal: 10000,
        grossProfit: 10000,
        expensesTotal: 3500,
        netProfit: 6500,
        payCash: 11400, // 17100 net cash (20000 - 2900 change) - 5700 cash refund
        payCard: 11400,
      });

      // View 02: v_sales_transactions (sales UNION ALL saleReturns + non-null device_time_ms)
      const salesRows = rawTables.get("sales_raw_latest")!;
      const returnRows = rawTables.get("sale_returns_raw_latest")!;
      let txSignedTotal = 0;
      let txSignedTax = 0;
      for (const s of salesRows) {
        txSignedTotal += bqSafeCastInt64(bqJsonValue(s.data, "$.total"))!;
        txSignedTax += bqSafeCastInt64(bqJsonValue(s.data, "$.tax"))!;
        expect(bqExtractDeviceTimeMs(s.data)).toBeGreaterThan(0);
      }
      for (const r of returnRows) {
        txSignedTotal -= bqSafeCastInt64(bqJsonValue(r.data, "$.total"))!;
        txSignedTax -= bqSafeCastInt64(bqJsonValue(r.data, "$.tax"))!;
        expect(bqExtractDeviceTimeMs(r.data)).toBeGreaterThan(0);
      }
      expect(txSignedTotal).toBe(v01.netSales);
      expect(txSignedTax).toBe(v01.taxTotal);

      // View 03: v_product_sales_profit reconciles with v_daily_sales_and_profit
      const prodSalesRows = rawTables.get("daily_product_sales_raw_latest")!;
      expect(
        prodSalesRows.map((r) => r.document_id).sort()
      ).toEqual(
        [
          buildDailyProductSaleId(branchId, businessDay, productMilkId),
          buildDailyProductSaleId(branchId, businessDay, productCheeseId),
        ].sort()
      );
      const sumProdNetSales = prodSalesRows.reduce(
        (sum, r) => sum + bqSafeCastInt64(bqJsonValue(r.data, "$.netSalesTotal"))!,
        0
      );
      const sumProdGrossProfit = prodSalesRows.reduce(
        (sum, r) => sum + bqSafeCastInt64(bqJsonValue(r.data, "$.grossProfit"))!,
        0
      );
      expect(sumProdNetSales).toBe(v01.netSales);
      expect(sumProdGrossProfit).toBe(v01.grossProfit);

      // View 04: v_stock_valuation_and_shortages (override price + low-stock + lastSaleAt timestamp)
      const stockLevels = new Map(
        rawTables
          .get("stock_levels_raw_latest")!
          .map((r) => [r.document_id, r])
      );
      const milkLevel = stockLevels.get(buildStockLevelId(branchId, productMilkId))!;
      const cheeseLevel = stockLevels.get(
        buildStockLevelId(branchId, productCheeseId)
      )!;
      // Milk: 20000 - 3000 + 1000 = 18000 milli (18 units); override price 5500p -> 99000p
      expect(bqSafeCastInt64(bqJsonValue(milkLevel.data, "$.quantityMilli"))).toBe(
        18000
      );
      expect(bqCoalesceTimestampMs(milkLevel.data, "lastSaleAt")).toBe(
        baseMs + 60_000
      );
      expect(bqSafeCastBool(bqJsonValue(milkLevel.data, "$.oversold"))).toBe(false);

      // Cheese: 6000 - 1000 = 5000 milli (<= minStockMilli 10000 -> low stock!)
      expect(
        bqSafeCastInt64(bqJsonValue(cheeseLevel.data, "$.quantityMilli"))
      ).toBe(5000);
      expect(bqCoalesceTimestampMs(cheeseLevel.data, "lastSaleAt")).toBe(
        baseMs + 120_000
      );

      const branchPriceRow = rawTables.get("product_branch_prices_raw_latest")![0]!;
      expect(
        bqSafeCastInt64(bqJsonValue(branchPriceRow.data, "$.sellingPrice"))
      ).toBe(5500);
      expect(bqJsonValue(branchPriceRow.data, "$.productUnitId")).toBeNull();

      // View 05: v_stock_movements_ledger sums match stockLevels.quantityMilli
      const movementRows = rawTables.get("stock_movements_raw_latest")!;
      const sumByProduct = new Map<string, number>();
      for (const m of movementRows) {
        const pid = bqJsonValue(m.data, "$.productId")!;
        const delta = bqSafeCastInt64(bqJsonValue(m.data, "$.quantityMilli"))!;
        expect(bqCoalesceTimestampMs(m.data, "occurredAt")).toBeGreaterThan(0);
        sumByProduct.set(pid, (sumByProduct.get(pid) ?? 0) + delta);
      }
      expect(sumByProduct.get(productMilkId)).toBe(18000);
      expect(sumByProduct.get(productCheeseId)).toBe(5000);

      // View 06: v_expenses_by_category net sum matches v_daily_sales_and_profit.expensesTotal
      const expenseRows = rawTables.get("expenses_raw_latest")!;
      const netExpenses = expenseRows.reduce(
        (sum, e) => sum + bqSafeCastInt64(bqJsonValue(e.data, "$.amount"))!,
        0
      );
      const voidExpensesCount = expenseRows.filter(
        (e) => bqJsonValue(e.data, "$.voidOfId") !== null
      ).length;
      expect(netExpenses).toBe(v01.expensesTotal);
      expect(voidExpensesCount).toBe(1);
    });
  });
});
