---
trigger: model_decision
description: Read when touching Drift tables, the outbox, syncPush/upsertMaster, pull cursors, stock, money rounding, or any Firestore document shape.
---

# Data and sync rules (summary — the full spec is in docs/database/)

Read `docs/database/core-schema.md` §1, §5, §6 and `docs/database/sync-strategy.md`
§2–§5, §10–§11 before changing anything here.

- Reference tables: columns from `ReferenceColumns` mixin (`id, revision,
  created_at, updated_at, deleted_at`). Pulled with a per-collection cursor
  `(updated_at, doc_id)` starting at `cursor − 2 min`; apply only if incoming
  `revision` > local. Tombstones, never hard delete.
- Document tables: `DocumentColumns` mixin (`id, branch_id, device_id,
  device_seq, device_time, business_day, created_by, payload_hash,
  sync_status, synced_at`). Immutable.
- `sync_outbox`: `seq` from `sync_state.next_seq` (never reused), unique
  `(collection, doc_id)`, `payload_json` canonical, `payload_hash`, `prev_hash`
  chain. Status `pending | in_flight | synced | poison | failed`. A poison or
  failed row never blocks later rows.
- Canonical JSON (hash_v1): sorted keys, integers only, timestamps ISO-8601 UTC
  with ms, no server fields. Dart and TS implementations share
  `shared/test-vectors/canonical-json.json`.
- `syncPush`: batch ≤ 20 ordered docs; per doc: verify hash → create if absent
  (+ claim `documentNumbers`) → ACK `created`; same hash → ACK `duplicate`;
  different hash → `syncDeadLetters/{deviceId}_{seq}` + `CONFLICT`.
  Projections are NOT in this transaction.
- Projector: Firestore-triggered, idempotent, applies each device's docs in
  `deviceSeq` order, maintains `stockLevels.lastSeqByDevice`, writes
  `projectionFailures` after retries.
- Device stock: `available = stock_snapshot.quantity_milli + Σ local movements
  with device_seq > snapshot.applied_seq`.
- Never add an `operation`/UPDATE concept to the outbox.
