import { execFileSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

interface ExtensionCollectionEntry {
  readonly instanceId: string;
  readonly collectionPath: string;
  readonly tableId: string;
  readonly latestView: string;
  readonly category: string;
}

interface ExtensionsManifest {
  readonly extension: string;
  readonly location: string;
  readonly rawDataset: string;
  readonly reportsDataset: string;
  readonly timePartitioning: string;
  readonly wildcardIds: boolean;
  readonly collections: readonly ExtensionCollectionEntry[];
}

const REPO_ROOT = path.resolve(__dirname, "..", "..", "..");
const BQ_DIR = path.join(REPO_ROOT, "infra", "bigquery");
const MANIFEST_PATH = path.join(
  BQ_DIR,
  "extensions",
  "extensions.manifest.json"
);
const VIEWS_DIR = path.join(BQ_DIR, "views");
const DEPLOY_SCRIPT = path.join(BQ_DIR, "deploy-views.sh");
const README_PATH = path.join(BQ_DIR, "README.md");

describe("BigQuery export manifest & versioned SQL views (TAS2-80)", () => {
  const manifest = JSON.parse(
    readFileSync(MANIFEST_PATH, "utf8")
  ) as ExtensionsManifest;
  const viewFiles = readdirSync(VIEWS_DIR)
    .filter((name) => name.endsWith(".sql"))
    .sort();

  it("declares all required Firestore collections in europe-west1 with DAY partitioning and wildcardIds", () => {
    expect(manifest.extension).toBe("firebase/firestore-bigquery-export");
    expect(manifest.location).toBe("europe-west1");
    expect(manifest.timePartitioning).toBe("DAY");
    expect(manifest.wildcardIds).toBe(true);

    const paths = new Set(manifest.collections.map((c) => c.collectionPath));
    for (const required of [
      "companies/{companyId}/sales",
      "companies/{companyId}/saleReturns",
      "companies/{companyId}/stockMovements",
      "companies/{companyId}/expenses",
      "companies/{companyId}/dailySummaries",
      "companies/{companyId}/dailyProductSales",
      "companies/{companyId}/stockLevels",
      "companies/{companyId}/products",
      "companies/{companyId}/categories",
      "companies/{companyId}/branches",
      "companies/{companyId}/productBranchPrices",
    ]) {
      expect(paths.has(required)).toBe(true);
    }

    // All instance IDs and latestView names are unique
    const instanceIds = new Set(manifest.collections.map((c) => c.instanceId));
    const latestViews = new Set(manifest.collections.map((c) => c.latestView));
    expect(instanceIds.size).toBe(manifest.collections.length);
    expect(latestViews.size).toBe(manifest.collections.length);
  });

  it("ships all curated SQL views using INT64/NUMERIC (no FLOAT64), tenant/branch scoping, and manifest-backed raw tables", () => {
    expect(viewFiles).toEqual([
      "01_v_daily_sales_and_profit.sql",
      "02_v_sales_transactions.sql",
      "03_v_product_sales_profit.sql",
      "04_v_stock_valuation_and_shortages.sql",
      "05_v_stock_movements_ledger.sql",
      "06_v_expenses_by_category.sql",
    ]);

    const declaredLatestViews = new Set(
      manifest.collections.map((c) => c.latestView)
    );
    const rawTablePattern =
      /\$\{PROJECT_ID\}\.\$\{RAW_DATASET\}\.([a-z0-9_]+_raw_latest)/g;

    for (const file of viewFiles) {
      const sql = readFileSync(path.join(VIEWS_DIR, file), "utf8");

      // Parameterized view creation (no hardcoded project IDs)
      expect(sql).toContain(
        "CREATE OR REPLACE VIEW `${PROJECT_ID}.${REPORTS_DATASET}."
      );
      expect(sql).not.toMatch(/tashil-erp-(dev|prod)/);

      // Tenant + branch scoping + soft-delete/DELETE filtering
      expect(sql).toContain("company_id");
      expect(sql).toContain("branch_id");
      expect(sql).toContain("operation != 'DELETE'");

      // Strictly integer/NUMERIC money (never FLOAT64/DOUBLE in SQL code)
      const sqlNoComments = sql
        .split("\n")
        .filter((line) => !line.trimStart().startsWith("--"))
        .join("\n");
      expect(sqlNoComments).not.toMatch(/\b(FLOAT64|DOUBLE)\b/i);

      // Tombstone filtering must never use bare JSON_VALUE(data, '$.deletedAt')
      // because Firestore Timestamps serialize as JSON objects (`{"_seconds":...}`).
      expect(sqlNoComments).not.toMatch(
        /JSON_VALUE\s*\(\s*data\s*,\s*'\$\.deletedAt'\s*\)/i
      );

      // Every referenced raw_latest table must exist in extensions.manifest.json
      const matches = [...sql.matchAll(rawTablePattern)];
      expect(matches.length).toBeGreaterThan(0);
      for (const m of matches) {
        expect(declaredLatestViews.has(m[1]!)).toBe(true);
      }
    }
  });

  it("renders all views cleanly via deploy-views.sh --dry-run with zero unexpanded placeholders", () => {
    const out = execFileSync(
      "bash",
      [DEPLOY_SCRIPT, "tashil-erp-dev", "--dry-run"],
      { encoding: "utf8" }
    );
    expect(out).toContain("Completed 6 BigQuery reporting views");
    expect(out).toContain(
      "CREATE OR REPLACE VIEW `tashil-erp-dev.tashil_erp_reports.v_daily_sales_and_profit`"
    );
    expect(out).toContain(
      "CREATE OR REPLACE VIEW `tashil-erp-dev.tashil_erp_reports.v_product_sales_profit`"
    );
    expect(out).toContain(
      "CREATE OR REPLACE VIEW `tashil-erp-dev.tashil_erp_reports.v_stock_valuation_and_shortages`"
    );
    expect(out).toContain(
      "CREATE OR REPLACE VIEW `tashil-erp-dev.tashil_erp_reports.v_expenses_by_category`"
    );
    expect(out).not.toContain("${PROJECT_ID}");
    expect(out).not.toContain("${RAW_DATASET}");
    expect(out).not.toContain("${REPORTS_DATASET}");
  });

  it("documents Firebase extension setup, backfill, and budget alert cost guardrails in README", () => {
    const readme = readFileSync(README_PATH, "utf8");
    expect(readme).toContain("firebase/firestore-bigquery-export");
    expect(readme).toContain("fs-bq-import-collection");
    expect(readme).toContain("budget");
    expect(readme).toContain("maximum_bytes_billed");
    expect(readme).toContain("europe-west1");
  });
});
