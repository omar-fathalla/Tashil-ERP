# Step 10 · Receiving

- **Linear:** TAS2-66.
- **Depends on:** 09.
- **Sources:** core-schema §5.1, §5.3, §1.4, §1.7.

## Tasks
1. Documents `purchases` (items inside, supplier, unit + `unitFactorMilli`
   snapshot, unit cost), `purchaseVoids`, `purchaseReturns`.
2. Device screen: pick supplier, scan/add lines, quantities in purchase unit,
   totals with rounding rules, post (draft stays local).
3. Projector: `PURCHASE` / `PURCHASE_RETURN` movements; weighted-average
   `costPrice` update (§5.3) via `upsertMaster`-like internal path with revision bump.
4. Void = new `purchaseVoids/{id}` → reverse movements.

## Acceptance criteria
- [ ] Weighted average cost matches hand-calculated vectors (incl. oldQty ≤ 0 case).
- [ ] Void restores stock exactly; second void of same purchase rejected.
- [ ] Carton purchase (factor 12) adds 12× base units.
