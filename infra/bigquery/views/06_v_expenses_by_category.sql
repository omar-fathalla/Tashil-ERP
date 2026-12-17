-- Tashil ERP · BigQuery Reporting View 06 (TAS2-80, TAS2-48)
-- Net expenses by company, branch, business day, category, and cash source
-- (`drawer` vs `safe`). Expense voids carry negative `amount`, so SUM(amount)
-- produces exact net expenses matching Firestore `dailySummaries.expensesTotal`.

CREATE OR REPLACE VIEW `${PROJECT_ID}.${REPORTS_DATASET}.v_expenses_by_category` AS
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
raw_expenses AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    JSON_VALUE(data, '$.branchId') AS branch_id,
    JSON_VALUE(data, '$.businessDay') AS business_day,
    SAFE.PARSE_DATE('%Y%m%d', JSON_VALUE(data, '$.businessDay')) AS report_date,
    JSON_VALUE(data, '$.categoryId') AS category_id,
    COALESCE(
      NULLIF(JSON_VALUE(data, '$.categoryName'), ''),
      JSON_VALUE(data, '$.categoryId')
    ) AS category_name,
    COALESCE(JSON_VALUE(data, '$.source'), 'safe') AS source,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.amount') AS INT64), 0) AS amount_piastres,
    JSON_VALUE(data, '$.voidOfId') IS NOT NULL AS is_void
  FROM `${PROJECT_ID}.${RAW_DATASET}.expenses_raw_latest`
  WHERE operation != 'DELETE'
)
SELECT
  e.company_id,
  e.branch_id,
  COALESCE(b.branch_name, e.branch_id) AS branch_name,
  e.business_day,
  e.report_date,
  e.category_id,
  ANY_VALUE(e.category_name) AS category_name,
  e.source,
  COUNTIF(NOT e.is_void) AS active_count,
  COUNTIF(e.is_void) AS voids_count,
  SUM(e.amount_piastres) AS net_amount_piastres,
  ROUND(CAST(SUM(e.amount_piastres) AS NUMERIC) / 100, 2) AS net_amount_egp
FROM raw_expenses AS e
LEFT JOIN branches AS b
  ON b.company_id = e.company_id
  AND b.branch_id = e.branch_id
GROUP BY
  e.company_id,
  e.branch_id,
  branch_name,
  e.business_day,
  e.report_date,
  e.category_id,
  e.source;
