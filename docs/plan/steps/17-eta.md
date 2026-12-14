# Step 17 · ETA e-receipt

- **Linear:** TAS2-72.
- **Depends on:** 16.
- **Checkpoint: plan review** + owner provides ETA registration and credentials (Secret Manager).

## Tasks
1. Research the current ETA e-receipt spec (submission deadline, signing,
   UUID, QR) and write `docs/eta.md`; confirm open points with owner.
2. `eta/settings`, `etaDocuments` queue: Function after sale ACK builds the
   receipt from sale snapshots, signs, submits with retry/backoff, stores result.
3. Device prints UUID + QR when available (reprint later otherwise); dashboard
   warns before the submission deadline for offline devices.

## Acceptance criteria
- [ ] Sandbox submission succeeds for cash, card, return.
- [ ] Sale is never blocked by ETA; failures are retried and visible.
- [ ] No credential in the repo.
