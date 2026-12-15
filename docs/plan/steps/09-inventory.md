# Step 09 · Inventory

- **Linear:** TAS2-65 (TAS2-41 multi-branch transfer may be deferred — ask owner).
- **Depends on:** 08.
- **Sources:** core-schema §5, §1.7; sync-strategy §5.

## Tasks
1. Documents: `openingBalances`, `stockCounts` (posted only, with items),
   `stockWaste` (reason). Optional if owner says yes: `stockTransfers` +
   `transferReceipts`.
2. Device: commit via `DocumentCommitter` (doc + local movements + outbox).
   Count screen (draft local only, scan to count, post → document with
   differences as `COUNT` movements — canonical per `core-schema §5.1`,
   superseding legacy `ADJUST` in older ticket titles).
3. Projector mappings for `OPENING`, `COUNT`, `WASTE` (+ transfers).
4. Screens: stock per product (available per §5.4), movement history (local +
   pulled), low-stock list (`minStockMilli`), `stockAlerts` from server flags.

## Acceptance criteria
- [ ] Opening balance → stockLevels correct after sync; device available matches before and after sync.
- [ ] Count posting creates movements only for differences; re-push is duplicate-safe.
- [ ] No code path changes stock without a document (grep test / review).
