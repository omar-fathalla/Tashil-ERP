-- Tashil ERP · BigQuery Reporting View 04 (TAS2-80, TAS2-27)
-- Current branch stock valuation at weighted-average cost & effective branch
-- selling price, plus low-stock, out-of-stock, and 30-day stagnant indicators.
-- Uses exact INT64 half-away-from-zero integer division `DIV(qty * price + 500, 1000)`
-- matching Dart & TypeScript `roundMulDiv` (zero FLOAT64).

CREATE OR REPLACE VIEW `${PROJECT_ID}.${REPORTS_DATASET}.v_stock_valuation_and_shortages` AS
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
    AND COALESCE(SAFE_CAST(JSON_VALUE(data, '$.isActive') AS BOOL), TRUE) = TRUE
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
    JSON_VALUE(data, '$.categoryId') AS category_id,
    GREATEST(COALESCE(SAFE_CAST(JSON_VALUE(data, '$.costPrice') AS INT64), 0), 0) AS cost_price_piastres,
    GREATEST(COALESCE(SAFE_CAST(JSON_VALUE(data, '$.sellingPrice') AS INT64), 0), 0) AS default_selling_price_piastres,
    GREATEST(COALESCE(SAFE_CAST(JSON_VALUE(data, '$.minStockMilli') AS INT64), 0), 0) AS min_stock_milli,
    COALESCE(
      TIMESTAMP_SECONDS(SAFE_CAST(JSON_VALUE(data, '$.createdAt._seconds') AS INT64)),
      SAFE.PARSE_TIMESTAMP('%Y-%m-%dT%H:%M:%E*S%Ez', JSON_VALUE(data, '$.createdAt')),
      TIMESTAMP_MILLIS(SAFE_CAST(JSON_VALUE(data, '$.createdAt') AS INT64)),
      timestamp
    ) AS product_created_at
  FROM `${PROJECT_ID}.${RAW_DATASET}.products_raw_latest`
  WHERE operation != 'DELETE'
    AND (JSON_QUERY(data, '$.deletedAt') IS NULL OR JSON_QUERY(data, '$.deletedAt') = 'null')
    AND COALESCE(SAFE_CAST(JSON_VALUE(data, '$.isActive') AS BOOL), TRUE) = TRUE
    AND COALESCE(SAFE_CAST(JSON_VALUE(data, '$.trackStock') AS BOOL), TRUE) = TRUE
),
branch_prices AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    JSON_VALUE(data, '$.branchId') AS branch_id,
    JSON_VALUE(data, '$.productId') AS product_id,
    GREATEST(COALESCE(SAFE_CAST(JSON_VALUE(data, '$.sellingPrice') AS INT64), 0), 0) AS override_selling_price_piastres
  FROM `${PROJECT_ID}.${RAW_DATASET}.product_branch_prices_raw_latest`
  WHERE operation != 'DELETE'
    AND (JSON_QUERY(data, '$.deletedAt') IS NULL OR JSON_QUERY(data, '$.deletedAt') = 'null')
    AND JSON_VALUE(data, '$.productUnitId') IS NULL
),
stock_levels AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    JSON_VALUE(data, '$.branchId') AS branch_id,
    JSON_VALUE(data, '$.productId') AS product_id,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.quantityMilli') AS INT64), 0) AS quantity_milli,
    COALESCE(
      TIMESTAMP_SECONDS(SAFE_CAST(JSON_VALUE(data, '$.lastSaleAt._seconds') AS INT64)),
      SAFE.PARSE_TIMESTAMP('%Y-%m-%dT%H:%M:%E*S%Ez', JSON_VALUE(data, '$.lastSaleAt')),
      TIMESTAMP_MILLIS(SAFE_CAST(JSON_VALUE(data, '$.lastSaleAt') AS INT64))
    ) AS last_sale_at,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.oversold') AS BOOL), FALSE) AS oversold,
    timestamp AS synced_at
  FROM `${PROJECT_ID}.${RAW_DATASET}.stock_levels_raw_latest`
  WHERE operation != 'DELETE'
),
joined AS (
  SELECT
    p.company_id,
    b.branch_id,
    b.branch_name,
    p.product_id,
    p.product_name,
    p.sku,
    p.category_id,
    COALESCE(c.category_name, 'بدون تصنيف') AS category_name,
    COALESCE(sl.quantity_milli, 0) AS quantity_milli,
    p.min_stock_milli,
    p.cost_price_piastres,
    COALESCE(bp.override_selling_price_piastres, p.default_selling_price_piastres) AS effective_selling_price_piastres,
    sl.last_sale_at,
    COALESCE(sl.last_sale_at, p.product_created_at) AS stagnant_reference_at,
    COALESCE(sl.oversold, FALSE) AS oversold,
    sl.synced_at
  FROM products AS p
  INNER JOIN branches AS b
    ON b.company_id = p.company_id
  LEFT JOIN categories AS c
    ON c.company_id = p.company_id
    AND c.category_id = p.category_id
  LEFT JOIN branch_prices AS bp
    ON bp.company_id = p.company_id
    AND bp.branch_id = b.branch_id
    AND bp.product_id = p.product_id
  LEFT JOIN stock_levels AS sl
    ON sl.company_id = p.company_id
    AND sl.branch_id = b.branch_id
    AND sl.product_id = p.product_id
)
SELECT
  j.company_id,
  j.branch_id,
  j.branch_name,
  j.product_id,
  j.product_name,
  j.sku,
  j.category_id,
  j.category_name,
  j.quantity_milli,
  j.min_stock_milli,
  j.cost_price_piastres,
  j.effective_selling_price_piastres,
  IF(
    j.quantity_milli > 0,
    DIV(j.quantity_milli * j.cost_price_piastres + 500, 1000),
    0
  ) AS cost_value_piastres,
  IF(
    j.quantity_milli > 0,
    DIV(j.quantity_milli * j.effective_selling_price_piastres + 500, 1000),
    0
  ) AS selling_value_piastres,
  j.quantity_milli <= 0 AS is_out_of_stock,
  (j.quantity_milli > 0 AND j.min_stock_milli > 0 AND j.quantity_milli <= j.min_stock_milli) AS is_low_stock,
  (
    j.quantity_milli > 0
    AND TIMESTAMP_DIFF(CURRENT_TIMESTAMP(), j.stagnant_reference_at, DAY) >= 30
  ) AS is_stagnant,
  j.last_sale_at,
  j.oversold,
  ROUND(
    CAST(
      IF(
        j.quantity_milli > 0,
        DIV(j.quantity_milli * j.cost_price_piastres + 500, 1000),
        0
      ) AS NUMERIC
    ) / 100,
    2
  ) AS cost_value_egp,
  ROUND(
    CAST(
      IF(
        j.quantity_milli > 0,
        DIV(j.quantity_milli * j.effective_selling_price_piastres + 500, 1000),
        0
      ) AS NUMERIC
    ) / 100,
    2
  ) AS selling_value_egp,
  j.synced_at
FROM joined AS j;
