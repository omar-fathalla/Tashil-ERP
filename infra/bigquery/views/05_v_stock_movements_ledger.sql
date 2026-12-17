-- Tashil ERP · BigQuery Reporting View 05 (TAS2-80)
-- Append-only server stock movements ledger per company, branch, and product
-- for long-period stock movement and shrinkage auditing.

CREATE OR REPLACE VIEW `${PROJECT_ID}.${REPORTS_DATASET}.v_stock_movements_ledger` AS
SELECT
  COALESCE(
    JSON_VALUE(path_params, '$.companyId'),
    JSON_VALUE(data, '$.companyId')
  ) AS company_id,
  JSON_VALUE(data, '$.branchId') AS branch_id,
  document_id AS movement_id,
  JSON_VALUE(data, '$.productId') AS product_id,
  JSON_VALUE(data, '$.sourceType') AS source_type,
  JSON_VALUE(data, '$.sourceId') AS source_id,
  SAFE_CAST(JSON_VALUE(data, '$.lineNo') AS INT64) AS line_no,
  COALESCE(SAFE_CAST(JSON_VALUE(data, '$.quantityMilli') AS INT64), 0) AS quantity_delta_milli,
  COALESCE(SAFE_CAST(JSON_VALUE(data, '$.unitCost') AS INT64), 0) AS unit_cost_piastres,
  JSON_VALUE(data, '$.deviceId') AS device_id,
  SAFE_CAST(JSON_VALUE(data, '$.deviceSeq') AS INT64) AS device_seq,
  JSON_VALUE(data, '$.createdBy') AS created_by,
  JSON_VALUE(data, '$.businessDay') AS business_day,
  SAFE.PARSE_DATE('%Y%m%d', JSON_VALUE(data, '$.businessDay')) AS report_date,
  COALESCE(
    TIMESTAMP_SECONDS(SAFE_CAST(JSON_VALUE(data, '$.occurredAt._seconds') AS INT64)),
    SAFE.PARSE_TIMESTAMP('%Y-%m-%dT%H:%M:%E*S%Ez', JSON_VALUE(data, '$.occurredAt')),
    TIMESTAMP_MILLIS(SAFE_CAST(JSON_VALUE(data, '$.occurredAt') AS INT64)),
    timestamp
  ) AS occurred_at,
  timestamp AS synced_at
FROM `${PROJECT_ID}.${RAW_DATASET}.stock_movements_raw_latest`
WHERE operation != 'DELETE';
