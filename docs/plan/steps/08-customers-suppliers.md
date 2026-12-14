# Step 08 · Customers and suppliers (tables + screens)

- **Linear:** TAS2-64.
- **Depends on:** 07.
- **Sources:** core-schema §4. Credit/vouchers stay in step 13.

## Tasks
1. `customers`, `suppliers` reference collections via `upsertMaster`;
   phone normalized `01xxxxxxxxx`; ETA buyer fields.
2. Default "cash customer" (`عميل نقدي`) created by `createCompany` (and a
   migration callable for existing companies).
3. Offline new customer: device creates customer + outbox doc
   `customer_create`; function converts to reference `revision = 1`.
4. Device screens: list/search (name, phone), add/edit (edit online only),
   picker widget reused by POS and receiving. Admin screens for both.
5. `partyBalances` pulled as cache (values written in step 13).

## Acceptance criteria
- [ ] Customer created offline on device appears in admin after sync, with the same id.
- [ ] Cash customer exists for every company and cannot be deleted.
- [ ] Search by partial phone and Arabic name (normalized).
