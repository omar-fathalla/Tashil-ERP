# Step 12 · Simple daily report (end-to-end check)

- **Linear:** TAS2-68.
- **Depends on:** 11.

## Tasks
1. Projector writes `dailySummaries/{branchId}_{yyyyMMdd}`: invoice count,
   gross, discounts, tax, net, returns, by payment method; by `businessDay`
   of `deviceTime`.
2. Device "today's sales" screen from local documents (works offline), with a
   "server figures" row when online.
3. Admin: simple daily table per branch.

## Acceptance criteria
- [ ] After a day with an offline period, server summary == sum of the device's sales for that business day (automated emulator test + owner check).
- [ ] Sales made at 23:59 and 00:01 Cairo time land on different days.
