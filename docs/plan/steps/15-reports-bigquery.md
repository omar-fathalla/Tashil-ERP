# Step 15 · Full reports + BigQuery

- **Linear:** TAS2-71, TAS2-80.
- **Depends on:** 14.
- **Checkpoint:** owner installs the Firebase "Stream Firestore to BigQuery" extension (agent writes steps; billing).

## Tasks
1. Reports from projections: stock value, shortages, best sellers, profit by
   product/category, expenses by category.
2. BigQuery export for long periods; SQL views in `infra/bigquery/` (versioned).
3. Admin report pages with date ranges and CSV export.

## Acceptance criteria
- [ ] Report numbers equal Firestore projections for the same range (test dataset).
- [ ] BigQuery views documented and reproducible from the repo.

## Notes
- **Stagnant stock `lastSaleAt` semantics (`TAS2-27`):** The Cloud Functions
  projector updates `stockLevels.lastSaleAt` monotonically on every `SALE`
  movement (even if that sale is later voided) to keep the stock projector
  O(1) without reverse-scanning historical sales on void. On the POS,
  `StockReportService` combines `stock_snapshot.last_sale_at_ms` (pulled from
  `stockLevels.lastSaleAt`) with local non-voided sales inside the stagnant
  window (`device_time >= asOfMs - stagnantDays * 86400000`).
