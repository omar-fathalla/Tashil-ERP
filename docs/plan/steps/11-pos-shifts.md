# Step 11 · POS + shifts + printing

- **Linear:** TAS2-67 (TAS2-38 scheduled offers may be deferred).
- **Depends on:** 10 and 04b.
- **Sources:** sync-strategy §2, §3.3, §6; core-schema §1.4, §1.7; multi-tenant-plan §3.3, §3.5.
- **Checkpoint: plan review**, then real-device test by owner.

## Split into PRs
**A · Shifts:** `shifts/{id}` (open with float), `shiftCloses/{shiftId}`
(counted cash), `cashMovements` (deposit/withdraw). No sale-type cash
movement. Close works offline (`pending_sync`). Can't open a new shift when
last pull > `maxOfflineHours`. Z report printed.

**B · Sale:** cart screen (scan/search, qty, unit, line discount, invoice
discount distributed per §1.4), customer picker (cash default), payments
(cash/card/credit placeholder), change due. Checkout = one transaction:
ULID, invoice number `{prefix}-{yyyyMMdd}-{seq}`, snapshots, local movements,
outbox → **commit, then print**; reprint from history. Held carts local only.

**C · Returns/void:** `saleReturns` (type `void` or partial, `restock` flag),
return number, linked to sale, refund to drawer.

**D · Server:** projector `SALE`, `SALE_RETURN`; `documentNumbers` claim;
flags `oversold`, `price_below_cost`, `device_revoked`; `expected_cash` per shift.
Note: on the device, `StockReader` (`lib/core/database/stock_reader.dart`)
excludes `local_stock_movements` rows whose `device_seq` maps to a
`failed`/`poison` `sync_outbox` row across all document types (`sales`,
`saleReturns`, `purchases`, etc.) so server-rejected docs never double-count
local stock on retry while keeping immutable movements untouched.

## Acceptance criteria
- [ ] Rounding vectors (VAT-inclusive, multi-line, invoice discount) identical on device and server.
- [ ] Power-off right after commit → sale exists, reprint works, no duplicate after sync.
- [ ] 100 offline sales then reconnect → all synced in order, stock and expected cash match.
- [ ] Partial return of 1 of 3 items restocks 1 and refunds the right amount.
- [ ] Owner completes the device checklist (scan, sell, print, return, close shift, Z report).
