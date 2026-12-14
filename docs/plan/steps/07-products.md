# Step 07 · Products

- **Linear:** TAS2-62 (and its sub-issues).
- **Depends on:** 06.
- **Sources:** core-schema §3 (all), §1.4.

## Tasks
1. Firestore shape + `upsertMaster` validation for `products` (with `units[]`),
   `productBarcodes`, `productBranchPrices`; barcode uniqueness checked in the
   callable; `priceChangeLogs` audit.
2. Device: product list (FTS search by name, instant barcode lookup), product
   details, add/edit form (online only — no offline new product in v1; show
   a clear message offline). Units with factors, extra barcodes, branch price.
3. Price resolution function (§3.6 order) in `lib/core/pricing/` + TS twin, shared vectors.
4. Scanning: `ScannerInput` interface — camera (`mobile_scanner`, ML Kit) and
   keyboard-wedge (global key listener with inter-key timing). Scale barcodes
   (prefix 20/21, settings §3.5) parsed to weight or price.
5. Low-stock flag uses `minStockMilli` (display only here; alerts in 09).

## Acceptance criteria
- [ ] Product created on admin/device A appears on device B with units and barcodes.
- [ ] Barcode lookup < 50 ms on 20k products (benchmark test on in-memory DB with seed).
- [ ] Scale barcode `2012345015008` → item `12345`, 1.500 kg (per configured layout).
- [ ] Price resolution vectors pass in Dart and TS.
- [ ] Offline: add product is disabled with an explanation; search still works.
