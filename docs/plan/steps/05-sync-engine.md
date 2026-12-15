# Step 05 · Sync engine: push, pull, cursor, projector

- **Linear:** TAS2-60 (step), TAS2-78 (pull with cursor + conflicts).
- **Depends on:** 04.
- **Sources:** sync-strategy (all), core-schema §1.6, §1.7, §5, §6.3.
- **Checkpoint: plan review.** This is the most important step; split into the 3 PRs below.

## PR A · Push (`Refs TAS2-60`)
- Callable `syncPush` (functions/src/callables/syncPush.ts): input = device
  claims + ordered batch ≤ 20 `{seq, collection, docId, payload, hash, prevHash, deviceTime}`.
  Per doc, own transaction: verify hash → create if absent (+ `serverReceivedAt`,
  `flags`, claim `documentNumbers/{number}`) → `created`; same hash →
  `duplicate`; different → `syncDeadLetters/{deviceId}_{seq}` + `conflict`.
  Invalid body → `failed` with reason. Update `devices/{did}.lastAckedSeq`,
  `clockOffsetMs` (flag `clock_skew` > 5 min).
- Collection allow-list per module (only known doc types accepted).
- Device `PushWorker`: runs after each commit and on connectivity change /
  timer; sends `pending` rows in `seq` order; marks `in_flight`; applies
  per-row result (`synced` / `poison` / `failed` with backoff); timeouts retry
  the same seq. Poison/failed never block later rows. Mirrors status into the
  document's `sync_status`. (Note: rows marked `failed` locally before send
  due to corrupted local JSON never leave the device and may surface as a
  server-side `seq_gap`; a future follow-up may send a lightweight `skipped`
  marker for those seqs.)

## PR B · Pull (`Refs TAS2-78`)
- Device `PullWorker` per reference collection with cursor
  `(updated_at, doc_id)` in `sync_cursors`, start at `cursor − 2 min`, page
  size 500, apply only if `revision` newer, tombstones set `deleted_at`,
  `product_units` replaced per product. Resumes after network loss.
- Full snapshot nightly or on revision gap.
- Callable `upsertMaster(collection, id, data, expectedRevision?)` with
  permission check, `revision + 1`, server `updatedAt`. Reference writes
  only through it.
- Projection caches pulled: `stock_snapshot` (rebase, not replace — §5.4),
  `party_balances`.

## PR C · Projector (`Refs TAS2-60`)
- Firestore trigger on document collections → per-device in-order apply
  (sync-strategy §11.4, §12.5): write `stockMovements/{SOURCE}_{id}_{line}`,
  update `stockLevels` + `lastSeqByDevice`, idempotent; after N retries write
  `projectionFailures`; scheduled sweeper re-runs stuck items.
- Generic so each later system registers its doc type → movements mapping.

## Acceptance criteria
- [ ] Emulator tests: duplicate push → `duplicate`; same id different body → `conflict` + dead letter; batch of 20 with one bad doc → others succeed.
- [ ] Kill network mid-batch → retry yields no duplicates (test with fake transport).
- [ ] Pull resumes from cursor; a write committed "late" inside the 2-min window is not lost (test).
- [ ] Two devices offline sell the same item → both accepted, stock goes negative, alert flag written.
- [ ] Projector replays from scratch to identical `stockLevels`.
- [ ] Unit tests for outbox state machine and cursor logic on device.

## Tests
`functions/test/sync/*.test.ts` (emulator), `test/core/sync/*_test.dart` (fake transport, in-memory Drift).
