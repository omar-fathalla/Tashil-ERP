# Step 04 · Device database (Drift) on the final schema

- **Linear:** TAS2-58.
- **Depends on:** 03. **Parallel with:** 04b.
- **Sources:** core-schema §1.5, §1.6, §5.4, §6 (all of it). Supersedes PR #1 tables.
- **Checkpoint: plan review** (table list + migration approach).

## Goal
Replace PR #1's Drift schema with the core-schema v1 tables, one database file
per company, with the outbox writer and settings screen.

## Tasks
1. Delete old tables (`catalog_tables.dart`, `inventory_tables.dart`,
   `purchase_tables.dart`, `sales_tables.dart`, `sync_columns.dart`,
   `sync_outbox_table.dart`) and their services/tests that no longer fit.
   Keep what is reusable (transaction patterns) and port it.
2. Mixins `ReferenceColumns`, `DocumentColumns` exactly as core-schema §6.2.
3. Tables (§6.1): `company`, `branches`, `roles`, `members`, `categories`,
   `units`, `products`, `product_units`, `product_barcodes`,
   `product_branch_prices`, `customers`, `suppliers`, `party_balances`,
   `stock_snapshot`, `local_stock_movements`, `sync_outbox` (§6.3),
   `sync_cursors`, `sync_state` (key/value), `local_settings` (key/value),
   `products_fts` (FTS5, normalized Arabic text: strip tashkeel, أ/إ/آ→ا, ة→ه, ى→ي).
4. DB file `tashil_{companyId}.sqlite`; `schemaVersion = 1`; `drift_schemas/` dump;
   `SchemaVerifier` test harness ready for v2.
5. `OutboxWriter`: allocates `seq` from `sync_state.next_seq`, builds canonical
   JSON, SHA-256, `prev_hash` chain, inserts row; must be called inside the
   caller's transaction. `DocumentCommitter` helper = ULID + seq + device time
   + business day + outbox in one transaction.
6. `StockReader.available(productId)` per §5.4.
7. Backup of unsynced outbox rows to a second SQLite file (sync-strategy §8.6).
8. Local settings screen (M3): shop info (read-only from `company`), printer
   (paper 58mm, test print button wired to the printing interface from 04b
   or a fake), VAT info display (read-only, from company), sound on scan.

## Acceptance criteria
- [ ] All tables match core-schema §6 names and types (ints for money/qty/time).
- [ ] A test document commit writes doc + local movements + one outbox row atomically; a forced failure rolls back all three.
- [ ] `seq` strictly increases and is never reused across app restarts.
- [ ] Hash chain verifies over 1,000 rows; canonical JSON matches shared vectors.
- [ ] `available()` math matches §5.4 examples (snapshot + unsynced local).
- [ ] FTS search finds "احمد" for "أحمد" and "مكرونه" for "مكرونة".
- [ ] Settings screen widget test (RTL, 360 dp).

## Tests
`test/core/database/*_test.dart` (outbox, committer, stock reader, fts, migration harness).
