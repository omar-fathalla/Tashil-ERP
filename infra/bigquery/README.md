# Tashil ERP · Firestore → BigQuery Export & Reporting Views (`TAS2-80`)

Versioned BigQuery export specification, curated Standard SQL reporting views,
and cost-control guardrails for long-period reporting (Step 15,
`docs/plan/steps/15-reports-bigquery.md`).

> **Owner Checkpoint (Billing):** Installing Firebase Extensions on real
> Firebase projects (`tashil-erp-dev`, `tashil-erp-prod`) incurs Cloud Functions
> + BigQuery storage/streaming charges on Blaze. Follow the runbook below as the
> project owner to install the extension and deploy the views.

---

## 1. Architecture

```text
Firestore (europe-west1)
  └─ companies/{companyId}/{sales, saleReturns, stockMovements, expenses,
                            dailySummaries, dailyProductSales, stockLevels,
                            products, categories, branches, productBranchPrices}
        │  Firebase Extension: firebase/firestore-bigquery-export (WILDCARD_IDS=true)
        ▼
BigQuery dataset: tashil_erp_raw (europe-west1, DAY-partitioned on `timestamp`, clustered by `document_id`)
  └─ *_raw_changelog  (append-only change log)
  └─ *_raw_latest     (latest non-deleted document view maintained by extension)
        │  ./infra/bigquery/deploy-views.sh <PROJECT_ID>
        ▼
BigQuery dataset: tashil_erp_reports (europe-west1)
  ├─ v_daily_sales_and_profit       (1:1 with Firestore `dailySummaries`)
  ├─ v_sales_transactions           (unified `sales` + `saleReturns` audit ledger)
  ├─ v_product_sales_profit         (1:1 with Firestore `dailyProductSales`, enriched with product/category)
  ├─ v_stock_valuation_and_shortages (1:1 with Stock & Shortages report: cost/selling/low/out/stagnant)
  ├─ v_stock_movements_ledger       (append-only `stockMovements` audit ledger)
  └─ v_expenses_by_category         (net `expenses` by category & drawer/safe source)
```

### Canonical Data Conventions
- **Tenant & branch isolation:** Every view exposes `company_id` (extracted from
  `path_params.companyId` with fallback to `data.companyId`) and `branch_id`.
  Always filter by `company_id = @companyId` (and `branch_id` when branch-scoped)
  in dashboards, Looker Studio connectors, or backend queries.
- **Integer money & quantities (`core-schema §1.1 & §1.4`):**
  - Canonical money columns are `INT64` piastres (`*_piastres`).
  - Canonical quantity columns are `INT64` thousandths (`*_milli`).
  - Stock valuation uses exact integer half-away-from-zero
    `DIV(quantity_milli * price_piastres + 500, 1000)` matching Dart & TypeScript
    `roundMulDiv`.
  - Convenience display columns (`*_egp`, `net_quantity`) use exact `NUMERIC`
    (never `FLOAT64`).

---

## 2. Owner Setup Runbook (Install Extension on `tashil-erp-dev` / `tashil-erp-prod`)

All 11 collection instances are declared in
[`extensions/extensions.manifest.json`](./extensions/extensions.manifest.json).

### Step 2.1 — Create the BigQuery datasets in `europe-west1` (co-located with Firestore)

```bash
export PROJECT_ID=tashil-erp-dev   # or tashil-erp-prod

bq --project_id="$PROJECT_ID" --location=europe-west1 mk --dataset \
  --description="Raw Firestore changelog & latest views (TAS2-80)" \
  "${PROJECT_ID}:tashil_erp_raw"

bq --project_id="$PROJECT_ID" --location=europe-west1 mk --dataset \
  --description="Curated Tashil ERP reporting views (TAS2-80)" \
  "${PROJECT_ID}:tashil_erp_reports"
```

### Step 2.2 — Install `firebase/firestore-bigquery-export` for each collection

Run the following for every entry in `extensions/extensions.manifest.json`
(either via Firebase Console → **Extensions → Stream Firestore to BigQuery** or
via `firebase ext:install`):

| Instance ID | `COLLECTION_PATH` | `TABLE_ID` |
|---|---|---|
| `bq-export-sales` | `companies/{companyId}/sales` | `sales` |
| `bq-export-sale-returns` | `companies/{companyId}/saleReturns` | `sale_returns` |
| `bq-export-stock-movements` | `companies/{companyId}/stockMovements` | `stock_movements` |
| `bq-export-expenses` | `companies/{companyId}/expenses` | `expenses` |
| `bq-export-daily-summaries` | `companies/{companyId}/dailySummaries` | `daily_summaries` |
| `bq-export-daily-product-sales` | `companies/{companyId}/dailyProductSales` | `daily_product_sales` |
| `bq-export-stock-levels` | `companies/{companyId}/stockLevels` | `stock_levels` |
| `bq-export-products` | `companies/{companyId}/products` | `products` |
| `bq-export-categories` | `companies/{companyId}/categories` | `categories` |
| `bq-export-branches` | `companies/{companyId}/branches` | `branches` |
| `bq-export-product-branch-prices` | `companies/{companyId}/productBranchPrices` | `product_branch_prices` |

**Shared extension parameters (identical across all 11 instances):**
- `LOCATION`: `europe-west1`
- `DATASET_LOCATION`: `europe-west1`
- `DATASET_ID`: `tashil_erp_raw`
- `WILDCARD_IDS`: `true` *(required so `path_params.companyId` is populated)*
- `TABLE_PARTITIONING`: `DAY`
- `TIME_PARTITIONING_FIELD_TYPE`: `TIMESTAMP`
- `CLUSTERING`: `document_id`
- `USE_NEW_SNAPSHOT_QUERY_SYNTAX`: `true`

CLI example for the first instance:

```bash
firebase ext:install firebase/firestore-bigquery-export@0.1.56 \
  --project="$PROJECT_ID" \
  --instance-id=bq-export-sales
```

### Step 2.3 — Backfill existing Firestore documents (one-time per collection)

After installing an extension instance, import historical documents with the
official Firebase backfill tool:

```bash
npx @firebaseextensions/fs-bq-import-collection \
  --non-interactive \
  --project "$PROJECT_ID" \
  --source-collection-path "companies/{companyId}/sales" \
  --dataset "tashil_erp_raw" \
  --table-name-prefix "sales" \
  --batch-size 300 \
  --query-collection-group true \
  --dataset-location "europe-west1" \
  --multi-threaded true
```

Repeat with the matching `--source-collection-path` and `--table-name-prefix`
for the remaining collections in `extensions/extensions.manifest.json`.

### Step 2.4 — Deploy the versioned reporting views

Preview rendered SQL without touching BigQuery:

```bash
./infra/bigquery/deploy-views.sh "$PROJECT_ID" --dry-run
```

Deploy all views to `${PROJECT_ID}.tashil_erp_reports`:

```bash
./infra/bigquery/deploy-views.sh "$PROJECT_ID"
```

---

## 3. Cost Control & Budget Alerts

1. **Project-level budget alerts (already configured by owner):**
   - `tashil-erp-dev`: **\$10 / month** Cloud Billing budget alert (thresholds 50% / 90% / 100%).
   - `tashil-erp-prod`: **\$10 / month** Cloud Billing budget alert (thresholds 50% / 90% / 100%).
   - To add a dedicated BigQuery-only budget alert via CLI:
     ```bash
     gcloud billing budgets create \
       --billing-account="<BILLING_ACCOUNT_ID>" \
       --display-name="Tashil ERP BigQuery Monthly Guardrail (${PROJECT_ID})" \
       --filter-projects="projects/${PROJECT_ID}" \
       --filter-services="services/24E6-581D-38E5" \
       --budget-amount=5USD \
       --threshold-rule=percent=0.5 \
       --threshold-rule=percent=0.9 \
       --threshold-rule=percent=1.0
     ```
     *(Service ID `24E6-581D-38E5` is Google BigQuery.)*
2. **Zero cross-region egress:** Firestore, Cloud Functions, the extension, and
   both BigQuery datasets are co-located in `europe-west1`.
3. **Partitioning & clustering:** All raw changelog tables are `DAY`-partitioned
   on `timestamp` and clustered by `document_id`.
4. **Query scan cap:** `deploy-views.sh` and BI queries set
   `--maximum_bytes_billed=100000000` (100 MB per query; BigQuery's free tier
   includes 1 TiB scanned/month and 10 GiB active storage/month). Always filter
   views by `company_id` and `report_date` (or `business_day`).
