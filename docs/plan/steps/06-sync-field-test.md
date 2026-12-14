# Step 06 · Sync field test on categories and units

- **Linear:** TAS2-61.
- **Depends on:** 05.
- **Checkpoint:** two real devices (SUNMI + a phone/emulator) and the owner run the scenarios.

## Goal
Exercise the engine on two small reference collections before products.

## Tasks
1. Minimal screens: categories list/add/edit (via `upsertMaster`), units
   list/add/edit (name, `etaUnitCode`, `decimals`). M3, RTL.
2. A dev-only "Sync inspector" screen: outbox rows by status, cursors, last
   push/pull time, retry button, dead-letter count.
3. Scenario script `docs/qa/sync-scenarios.md` with expected results:
   a) create on device A, appears on B; b) network cut mid-push; c) same
   record edited on two devices (revision wins, loser sees the winner);
   d) device offline 24 h then back; e) delete (tombstone) propagates;
   f) app killed during push.
4. Integration test (emulator) automating a, b, c, e with two app DB instances.
5. Record results and any bug fixed in the PR and as a Linear comment.

## Acceptance criteria
- [ ] All 6 scenarios pass on real devices (owner confirms) and a–e automated.
- [ ] Any engine bug found is fixed in this PR with a regression test.
