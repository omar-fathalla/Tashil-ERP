-- Tashil ERP · BigQuery Reporting View 01 (TAS2-80)
-- Daily Sales, Tax, COGS, Gross Profit, Expenses, and Net Profit per company & branch.
-- Reconciles 1:1 with Firestore `companies/{companyId}/dailySummaries/{branchId}_{yyyyMMdd}`.
-- All canonical money columns are INT64 piastres (`*_piastres`); convenience EGP columns
-- use exact NUMERIC (never FLOAT64).

CREATE OR REPLACE VIEW `${PROJECT_ID}.${REPORTS_DATASET}.v_daily_sales_and_profit` AS
WITH branches AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    document_id AS branch_id,
    JSON_VALUE(data, '$.name') AS branch_name,
    JSON_VALUE(data, '$.code') AS branch_code
  FROM `${PROJECT_ID}.${RAW_DATASET}.branches_raw_latest`
  WHERE operation != 'DELETE'
    AND (JSON_QUERY(data, '$.deletedAt') IS NULL OR JSON_QUERY(data, '$.deletedAt') = 'null')
),
summaries AS (
  SELECT
    COALESCE(
      JSON_VALUE(path_params, '$.companyId'),
      JSON_VALUE(data, '$.companyId')
    ) AS company_id,
    JSON_VALUE(data, '$.branchId') AS branch_id,
    JSON_VALUE(data, '$.businessDay') AS business_day,
    SAFE.PARSE_DATE('%Y%m%d', JSON_VALUE(data, '$.businessDay')) AS report_date,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.salesCount') AS INT64), 0) AS sales_count,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.returnsCount') AS INT64), 0) AS returns_count,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.voidsCount') AS INT64), 0) AS voids_count,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.partialReturnsCount') AS INT64), 0) AS partial_returns_count,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.grossTotal') AS INT64), 0) AS gross_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.discountsTotal') AS INT64), 0) AS discounts_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.taxTotal') AS INT64), 0) AS tax_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.salesTotal') AS INT64), 0) AS sales_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.returnsTotal') AS INT64), 0) AS returns_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.netSalesTotal') AS INT64), 0) AS net_sales_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.netRevenueExVat') AS INT64), 0) AS net_revenue_ex_vat_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.costTotal') AS INT64), 0) AS cost_total_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.grossProfit') AS INT64), 0) AS gross_profit_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.expensesTotal') AS INT64), 0) AS expenses_total_piastres,
    COALESCE(
      SAFE_CAST(JSON_VALUE(data, '$.netProfit') AS INT64),
      COALESCE(SAFE_CAST(JSON_VALUE(data, '$.grossProfit') AS INT64), 0)
        - COALESCE(SAFE_CAST(JSON_VALUE(data, '$.expensesTotal') AS INT64), 0)
    ) AS net_profit_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.byPayment.cash') AS INT64), 0) AS payment_cash_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.byPayment.card') AS INT64), 0) AS payment_card_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.byPayment.wallet') AS INT64), 0) AS payment_wallet_piastres,
    COALESCE(SAFE_CAST(JSON_VALUE(data, '$.byPayment.credit') AS INT64), 0) AS payment_credit_piastres,
    timestamp AS synced_at
  FROM `${PROJECT_ID}.${RAW_DATASET}.daily_summaries_raw_latest`
  WHERE operation != 'DELETE'
)
SELECT
  s.company_id,
  s.branch_id,
  COALESCE(b.branch_name, s.branch_id) AS branch_name,
  b.branch_code,
  s.business_day,
  s.report_date,
  s.sales_count,
  s.returns_count,
  s.voids_count,
  s.partial_returns_count,
  s.gross_total_piastres,
  s.discounts_total_piastres,
  s.tax_total_piastres,
  s.sales_total_piastres,
  s.returns_total_piastres,
  s.net_sales_piastres,
  s.net_revenue_ex_vat_piastres,
  s.cost_total_piastres,
  s.gross_profit_piastres,
  s.expenses_total_piastres,
  s.net_profit_piastres,
  s.payment_cash_piastres,
  s.payment_card_piastres,
  s.payment_wallet_piastres,
  s.payment_credit_piastres,
  ROUND(CAST(s.net_sales_piastres AS NUMERIC) / 100, 2) AS net_sales_egp,
  ROUND(CAST(s.gross_profit_piastres AS NUMERIC) / 100, 2) AS gross_profit_egp,
  ROUND(CAST(s.expenses_total_piastres AS NUMERIC) / 100, 2) AS expenses_total_egp,
  ROUND(CAST(s.net_profit_piastres AS NUMERIC) / 100, 2) AS net_profit_egp,
  s.synced_at
FROM summaries AS s
LEFT JOIN branches AS b
  ON b.company_id = s.company_id
  AND b.branch_id = s.branch_id;
