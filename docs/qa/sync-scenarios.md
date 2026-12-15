# Step 06 · Sync Field Test Scenarios (`categories` & `units` + outbox)

- **Step:** `docs/plan/steps/06-sync-field-test.md`
- **Linear:** `TAS2-61` (`TAS2-9`, `TAS2-110`)
- **Automated coverage:** Scenarios **a, b, c, e** are automated with two independent Drift SQLite databases (`AppDatabase` A & B) in:
  - `test/integration/two_device_sync_integration_test.dart` (deterministic shared-cloud harness, runs in CI on every PR)
  - `test/integration/two_device_sync_emulator_test.dart` (live Auth + Firestore + Functions Emulators on Mac via `firebase emulators:exec`)
- **Manual owner checks:** Scenarios **d, f** and the two-device live field run (SUNMI V3 + second Android phone/emulator against `tashil-erp-dev`).

---

## Prerequisites (real-device run)
1. Install the **dev** flavor build (`com.tashil.erp.dev`) on two devices:
   - **Device A:** SUNMI V3 (Android 13 Go, 360dp RTL)
   - **Device B:** Second Android phone or Android emulator
2. Activate both devices under the **same company & branch** in `tashil-erp-dev` and sign in on both as a staff member with `products.edit` (Owner or Manager).
3. Verify the dev-only **Sync Inspector** (`فاحص المزامنة (Dev)`, icon `Icons.sync_alt_outlined` in the home AppBar) opens on both devices and shows:
   - `sync_outbox`: `0` pending, `0` poison, `0` failed
   - `sync_cursors`: populated for `categories` and `units`

---

## Scenario a — Create on Device A appears on Device B
**Automated:** Yes (`two_device_sync_integration_test.dart` + `two_device_sync_emulator_test.dart`)

### Steps
1. On **Device A**, open **التصنيفات والوحدات** (`CategoriesUnitsScreen`).
2. Tap **تصنيف جديد**, create category `مشروبات` (`sortOrder: 1`, `isActive: true`), and save.
3. Switch to **الوحدات**, tap **وحدة جديدة**, choose preset **كيلو** (`etaUnitCode: KGM`, `decimals: 3`), and save.
4. On **Device B**, wait for the periodic pull or open **فاحص المزامنة (Dev)** and tap **سحب الآن**.
5. Open **التصنيفات والوحدات** on **Device B**.

### Expected results
- **Device A UI:** Both `مشروبات` and `كيلو` (`يسمح بكمية عشرية (3 منازل) · ETA: KGM`) appear immediately after `upsertMaster` ACKs.
- **Device A Sync Inspector:** `sync_outbox` has **0** new rows (reference data never enters `sync_outbox`); `ulid_last_ms` is updated.
- **Firestore:** `companies/{cid}/categories/{catId}` and `companies/{cid}/units/{unitId}` exist with `revision: 1`, `deletedAt: null`, server `updatedAt`.
- **Device B UI & Sync Inspector:** Both records appear with identical names, `decimals: 3`, `etaUnitCode: KGM`, and `revision: 1`; `sync_cursors` for `categories` and `units` advance to the new `(updatedAt, docId)` and `last_pull_at` updates.

---

## Scenario b — Network cut mid-push (immutable document outbox)
**Automated:** Yes (`two_device_sync_integration_test.dart` + `two_device_sync_emulator_test.dart`)

### Steps
1. On **Device A**, disconnect Wi-Fi/cellular (Airplane mode) and commit 2–3 immutable documents (e.g., Manager PIN Override sensitive audit entries in **الأدوار والصلاحيات**).
2. Open **فاحص المزامنة (Dev)** on **Device A** and verify `pending` count equals the committed count (`next_seq` incremented monotonically).
3. Restore connectivity and cut the network mid-push (or simulate mid-batch drop after server commits item 1 before ACK returns).
4. Open **فاحص المزامنة (Dev)** while offline: confirm pending rows remain queued (not lost, `attempts` incremented, `lastError` populated, zero duplicate `seq` numbers).
5. Restore stable network and tap **إعادة محاولة الرفع** in **فاحص المزامنة (Dev)**.

### Expected results
- **Zero data loss & zero duplicates:** Every committed document uploads under its original `seq` and ULID. Items already written on the server before the cut receive ACK `duplicate` and transition cleanly to `synced`.
- **Device A Sync Inspector:** `pending: 0`, `in_flight: 0`, `poison: 0`, `failed: 0`, `synced` matches total committed docs, and `last_push_at` updates.
- **Firestore:** Exactly one document per ULID under `companies/{cid}/auditLogs/`, with `syncDeadLetters` count = `0`.

---

## Scenario c — Concurrent edit on two devices (revision wins, loser sees winner)
**Automated:** Yes (`two_device_sync_integration_test.dart` + `two_device_sync_emulator_test.dart`)

### Steps
1. Ensure both **Device A** and **Device B** display category `مشروبات` at `revision: 1`.
2. On **Device A**, edit `مشروبات` → `مشروبات باردة` and save. (Server increments `revision: 1 → 2`.)
3. Before **Device B** pulls, edit `مشروبات` on **Device B** → `مشروبات ساخنة` and save (`expectedRevision: 1`).
4. Close the edit dialog on **Device B** (after observing the conflict message) and check the category list.

### Expected results
- **Device A (winner):** Save succeeds at `revision: 2`; list shows `مشروبات باردة`.
- **Device B (loser):**
  - `upsertMaster` rejects with `failed-precondition` (revision conflict); Drift on Device B is **not** mutated with `مشروبات ساخنة`.
  - Form dialog stays open showing the clear Arabic conflict banner: `تم تعديل السجل من جهاز آخر. جاري تحديث البيانات — حاول مرة أخرى.`
  - `CatalogRepository` automatically triggers a fail-open background pull on conflict; after dismissing the dialog, **Device B** shows the winner (`مشروبات باردة`, `revision: 2`).
- **Firestore:** Single authoritative doc at `revision: 2` with `name: "مشروبات باردة"`.

---

## Scenario d — Device offline 24 hours then back online
**Automated:** Manual (owner real-device / clock-shift check)

### Steps
1. Leave **Device B** completely offline (Airplane mode) for ≥ 24 hours (or advance system clock / wait past `kFullSnapshotIntervalMs = 24h` while keeping Device A online).
2. While Device B is offline, make several changes on **Device A**: create 2 categories, edit 1 category, tombstone 1 unused unit, and commit 1 offline document on Device B.
3. Reconnect **Device B** to Wi-Fi/cellular.
4. Observe automatic reconnect drain (0–10s jitter) and pull recovery in **فاحص المزامنة (Dev)**.

### Expected results
- **Nightly full snapshot triggers cleanly:** Because `now - last_full_snapshot_at:<collection> >= 24h`, `PullWorker` performs a full snapshot per collection, catches every create/edit/tombstone made during the 24h gap, and updates `last_full_snapshot_at:<collection>` and `last_pull_at`.
- **Outbox drains with jitter:** Device B's offline document pushes automatically within ~10s of reconnect and becomes `synced`.
- **Clock skew check:** If the device clock drifted > 5 minutes from server time, `clock_skew` alert banner appears in Home & Sync Inspector without blocking sync.

---

## Scenario e — Delete (tombstone) propagates across devices
**Automated:** Yes (`two_device_sync_integration_test.dart` + `two_device_sync_emulator_test.dart`)

### Steps
1. Confirm an unused category (e.g. `مخبوزات`) and an unused unit (e.g. `علبة`) exist on both **Device A** and **Device B**.
2. On **Device A**, open each item's menu (`⋮`) → **حذف** and confirm deletion.
3. On **Device B**, trigger pull (**سحب الآن** in Sync Inspector or wait for background pull) and open **التصنيفات والوحدات**.

### Expected results
- **Device A:** Both items disappear immediately from the active lists after server ACK.
- **Firestore:** Neither document is hard-deleted; both keep `deletedAt != null` (server timestamp) and `revision` incremented by `1`.
- **Device B:** After pull, both rows have `deleted_at IS NOT NULL` in Drift (never hard-deleted), immediately disappear from `CategoriesUnitsScreen` and `CategoryFilterBar`, and `sync_cursors` advance cleanly.
- **Guard check (bonus):** Attempting to delete a category or unit referenced by an active product is blocked on both client and server (`unit_in_use` / `category_in_use`) and never tombstones the row.

---

## Scenario f — App force-killed during push
**Automated:** Manual (owner real-device check; unit-level stale `in_flight` lease recovery is covered in `test/core/sync/chaos_test.dart`)

### Steps
1. On **Device A**, commit 5+ offline documents while offline so `sync_outbox` has `pending >= 5`.
2. Reconnect network and immediately **force-stop** the app from Android App Info (or swipe away from Recents) while the push is in flight.
3. Reopen the app on **Device A** and open **فاحص المزامنة (Dev)**.
4. Wait for startup push (or tap **إعادة محاولة الرفع** after stale `in_flight` lease recovery).

### Expected results
- **No lost rows:** All 5+ documents remain intact in `sync_outbox` (and mirrored in `tashil_{companyId}_outbox_backup.sqlite`).
- **Stale `in_flight` recovery:** Any row stranded in `in_flight` resets to `pending` automatically and uploads using its original `seq` and ULID.
- **Idempotency:** Items already committed on the server before the kill receive `duplicate` ACKs; total Firestore docs = exact committed count, `syncDeadLetters = 0`, `pending = 0`.

---

## Execution Log

| Scenario | Mode | Result | Notes |
|---|---|---|---|
| **a** Create A → B | Automated (two-DB + live Emulators) | PASS | Verified `categories` & `units` creation, revision 1, zero outbox rows |
| **b** Network cut mid-push | Automated (two-DB + live Emulators) | PASS | Verified mid-batch drop after server write + retry idempotency (`duplicate` ACK, 0 duplicates) |
| **c** Concurrent edit conflict | Automated (two-DB + live Emulators) | PASS | Verified `failed-precondition` on loser + automatic background pull shows winner (`rev 2`) |
| **d** Offline 24 h then back | Manual (owner on real devices) | Pending owner check | Automated full-snapshot 24h threshold unit-tested in `pull_worker_test.dart` |
| **e** Delete (tombstone) propagates | Automated (two-DB + live Emulators) | PASS | Verified `deletedAt != null` soft delete on server & Device B without hard delete |
| **f** App force-killed during push | Manual (owner on real devices) | Pending owner check | Automated `in_flight` crash recovery unit-tested in `chaos_test.dart` |
