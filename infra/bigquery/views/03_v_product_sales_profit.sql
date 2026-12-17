-- Tashil ERP · BigQuery Reporting View 03 (TAS2-80, TAS2-28)
-- Per-product and per-category daily sales, net quantity, revenue ex-VAT, COGS,
-- and gross profit per company & branch. Reconciles 1:1 with Firestore
-- `companies/{companyId}/dailyProductSales/{branchId}_{yyyyMMdd}_{productId}`.

CREATE OR REPLACE VIEW `${PROJECT_ID}.${REPORTS_DATASET}.v_product_sales_profit` AS
WITH branches AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    document_id AS branch_id,
    JSON_VALUE(data, '$.name') AS branch_name
  FROM `${PROJECT_ID}.${RAW_DATASET}.branches_raw_latest`
  WHERE operation != 'DELETE'
    AND (JSON_QUERY(data, '$.deletedAt') IS NULL OR JSON_QUERY(data, '$.deletedAt') = 'null')
),
categories AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    document_id AS category_id,
    JSON_VALUE(data, '$.name') AS category_name
  FROM `${PROJECT_ID}.${RAW_DATASET}.categories_raw_latest`
  WHERE operation != 'DELETE'
    AND (JSON_QUERY(data, '$.deletedAt') IS NULL OR JSON_QUERY(data, '$.deletedAt') = 'null')
),
products AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    document_id AS product_id,
    JSON_VALUE(data, '$.name') AS product_name,
    JSON_VALUE(data, '$.sku') AS sku,
    JSON_VALUE(data, '$.categoryId') AS category_id
  FROM `${PROJECT_ID}.${RAW_DATASET}.products_raw_latest`
  WHERE operation != 'DELETE'
),
daily_prod AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    JSON_VALUE(data, '$.branchId') AS branch_id,
    JSON_VALUE(data, '$.businessDay') AS business_day,
    SAFE.PARSE_DATE('%Y%m%d', JSON_VALUE(data, '$.businessDay')) AS report_date,
    JSON_VALUE(data, '$.productId') AS product_id,
    JSON_VALUE(data, '$.productName') AS snapshot_product_name,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.soldQuantityMilli') AS INT64), 0) AS sold_quantity_milli,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.returnedQuantityMilli') AS INT64), 0) AS returned_quantity_milli,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.netQuantityMilli') AS INT64), 0) AS net_quantity_milli,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.salesLineCount') AS INT64), 0) AS sales_line_count,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.returnsLineCount') AS INT64), 0) AS returns_line_count,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.netSalesTotal') AS INT64), 0) AS net_sales_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.taxTotal') AS INT64), 0) AS tax_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.netRevenueExVat') AS INT64), 0) AS net_revenue_ex_vat_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.costTotal') AS INT64), 0) AS cost_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.grossProfit') AS INT64), 0) AS gross_profit_piastres,
    timestamp AS synced_at
  FROM `${PROJECT_ID}.${RAW_DATASET}.daily_product_sales_raw_latest`
  WHERE operation != 'DELETE'
)
SELECT
  d.company_id,
  d.branch_id,
  COALESCE(b.branch_name, d.branch_id) AS branch_name,
  d.business_day,
  d.report_date,
  d.product_id,
  COALESCE(NULLIF(p.product_name, ''), d.snapshot_product_name, d.product_id) AS product_name,
  p.sku,
  p.category_id,
  COALESCE(c.category_name, 'بدون تصنيف') AS category_name,
  d.sold_quantity_milli,
  d.returned_quantity_milli,
  d.net_quantity_milli,
  d.sales_line_count,
  d.returns_line_count,
  d.net_sales_piastres,
  d.tax_total_piastres,
  d.net_revenue_ex_vat_piastres,
  d.cost_total_piastres,
  d.gross_profit_piastres,
  ROUND(CAST(d.net_quantity_milli AS NUMERIC) / 1000, 3) AS net_quantity,
  ROUND(CAST(d.net_sales_piastres AS NUMERIC) / 100, 2) AS net_sales_egp,
  ROUND(CAST(d.gross_profit_piastres AS NUMERIC) / 100, 2) AS gross_profit_egp,
  d.synced_at
FROM daily_prod AS d
LEFT JOIN products AS p
  ON p.company_id = d.company_id
  AND p.product_id = d.product_id
LEFT JOIN categories AS c
  ON c.company_id = d.company_id
  AND c.category_id = p.category_id
LEFT JOIN branches AS b
  ON b.company_id = d.company_id
  AND b.branch_id = d.branch_id;
