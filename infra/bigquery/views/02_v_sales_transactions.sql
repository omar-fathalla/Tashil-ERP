-- Tashil ERP · BigQuery Reporting View 02 (TAS2-80)
-- Unified immutable sales & saleReturns transaction ledger per company & branch
-- for long-period invoice auditing and drill-downs.

CREATE OR REPLACE VIEW `${PROJECT_ID}.${REPORTS_DATASET}.v_sales_transactions` AS
WITH sales_docs AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    JSON_VALUE(data, '$.branchId') AS branch_id,
    'sale' AS doc_kind,
    document_id AS doc_id,
    JSON_VALUE(data, '$.invoiceNo') AS document_no,
    CAST(NULL AS STRING) AS original_sale_id,
    JSON_VALUE(data, '$.businessDay') AS business_day,
    SAFE.PARSE_DATE('%Y%m%d', JSON_VALUE(data, '$.businessDay')) AS report_date,
    JSON_VALUE(data, '$.deviceId') AS device_id,
    SAFE_CAST(JSON_VALUE(data, '$.deviceSeq') AS INT64) AS device_seq,
    COALESCE(
      JSON_VALUE(data, '$.cashierMemberId'),
      JSON_VALUE(data, '$.createdBy')
    ) AS cashier_member_id,
    JSON_VALUE(data, '$.customerId') AS customer_id,
    JSON_VALUE(data, '$.customerName') AS customer_name,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.subTotal') AS INT64), 0) AS sub_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.discount') AS INT64), 0) AS discount_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.tax') AS INT64), 0) AS signed_tax_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.total') AS INT64), 0) AS signed_total_piastres,
    COALESCE(
      SAFE_CAST(JSON_VALUE(data, '$.deviceTimeMs') AS INT64),
      SAFE_CAST(JSON_VALUE(data, '$.deviceTime') AS INT64),
      SAFE_CAST(JSON_VALUE(data, '$.deviceTime._seconds') AS INT64) * 1000
        + DIV(COALESCE(SAFE_CAST(JSON_VALUE(data, '$.deviceTime._nanoseconds') AS INT64), 0), 1000000)
    ) AS device_time_ms,
    timestamp AS synced_at
  FROM `${PROJECT_ID}.${RAW_DATASET}.sales_raw_latest`
  WHERE operation != 'DELETE'
),
return_docs AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    JSON_VALUE(data, '$.branchId') AS branch_id,
    COALESCE(JSON_VALUE(data, '$.kind'), 'return') AS doc_kind,
    document_id AS doc_id,
    JSON_VALUE(data, '$.returnNo') AS document_no,
    JSON_VALUE(data, '$.saleId') AS original_sale_id,
    JSON_VALUE(data, '$.businessDay') AS business_day,
    SAFE.PARSE_DATE('%Y%m%d', JSON_VALUE(data, '$.businessDay')) AS report_date,
    JSON_VALUE(data, '$.deviceId') AS device_id,
    SAFE_CAST(JSON_VALUE(data, '$.deviceSeq') AS INT64) AS device_seq,
    JSON_VALUE(data, '$.createdBy') AS cashier_member_id,
    JSON_VALUE(data, '$.customerId') AS customer_id,
    JSON_VALUE(data, '$.customerName') AS customer_name,
    -COALESCE(SAFE_CAST(JSON_VALUE(data, '$.subTotal') AS INT64), 0) AS sub_total_piastres,
    0 AS discount_piastres,
    -COALESCE(SAFE_CAST(JSON_VALUE(data, '$.tax') AS INT64), 0) AS signed_tax_piastres,
    -COALESCE(SAFE_CAST(JSON_VALUE(data, '$.total') AS INT64), 0) AS signed_total_piastres,
    COALESCE(
      SAFE_CAST(JSON_VALUE(data, '$.deviceTimeMs') AS INT64),
      SAFE_CAST(JSON_VALUE(data, '$.deviceTime') AS INT64),
      SAFE_CAST(JSON_VALUE(data, '$.deviceTime._seconds') AS INT64) * 1000
        + DIV(COALESCE(SAFE_CAST(JSON_VALUE(data, '$.deviceTime._nanoseconds') AS INT64), 0), 1000000)
    ) AS device_time_ms,
    timestamp AS synced_at
  FROM `${PROJECT_ID}.${RAW_DATASET}.sale_returns_raw_latest`
  WHERE operation != 'DELETE'
)
SELECT
  t.*,
  ROUND(CAST(t.signed_total_piastres AS NUMERIC) / 100, 2) AS signed_total_egp
FROM (
  SELECT * FROM sales_docs
  UNION ALL
  SELECT * FROM return_docs
) AS t;
