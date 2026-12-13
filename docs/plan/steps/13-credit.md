# Step 13 · Credit and vouchers

- **Linear:** TAS2-69.
- **Depends on:** 12.
- **Sources:** multi-tenant-plan §3.4; core-schema §4, §7.

## Tasks
1. Credit sale (payment type `credit`) and credit purchase, limit check
   offline against cached `party_balances` + unsynced local docs.
2. `vouchers` documents: receipt from customer, payment to supplier (cash
   affects shift drawer).
3. Projector: `accountEntries` + `partyBalances`.
4. Screens: statement of account, aging (0-30/31-60/61-90/90+), print statement.

## Acceptance criteria
- [ ] Balance after sales, returns and vouchers matches a hand-made ledger (vectors).
- [ ] Over-limit credit sale warns (blocks if setting says so).
