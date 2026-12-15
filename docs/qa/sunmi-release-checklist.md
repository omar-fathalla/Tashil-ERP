# SUNMI V3 Pre-Release Manual QA Checklist — Tashil ERP

> Reference: `TAS2-99` (Test Phase 3 · Device Lane).  
> Target hardware: **SUNMI V3** — Android 13 Go (API 33), 6.75" display (`360×780 dp @2x`), built-in **58mm thermal printer (`384 px` bitmap width)**, rear camera barcode scanner, optional Bluetooth/USB keyboard-wedge scanner.  
> Locked decisions: `docs/decisions.md` (#1 offline-first, #2 SUNMI V3, #10 commit-then-print, #13 bitmap Arabic thermal printing, #18 `com.tashil.erp.dev` / `com.tashil.erp`).

---

## Scope & Device Host Rule

- This checklist is a **repeatable manual hardware lane** run by the owner before every release candidate on a real **SUNMI V3**.
- **USB / ADB host:** The SUNMI V3 may be plugged into either **Mohamed's Mac** or the **Zeiad Windows laptop (ADB-only for manual device installation and log collection)**. All automated tests (`flutter test`, golden tests, `firebase emulators:exec`, and Android emulator tests) still run exclusively on the **Mac** and **GitHub Actions**.
- **Helper script:** Use [`tool/sunmi/adb_helper.sh`](../../tool/sunmi/adb_helper.sh) for repeatable APK install, permission grants, cold-start timing, `meminfo`, `logcat`, screen recording, and battery stats. All outputs default to the git-ignored directory `build/sunmi-qa/<timestamp>/`.

---

## 1. Run Metadata

Fill in before starting the checklist:

| Field | Value |
|---|---|
| Release / Tag / PR | |
| Git Commit SHA | |
| Build Flavor & Package | `[ ] dev (com.tashil.erp.dev)`  `[ ] prod (com.tashil.erp)` |
| APK Build Type | `[ ] debug`  `[ ] profile`  `[ ] release` |
| Tester | |
| Test Date (YYYY-MM-DD) | |
| SUNMI V3 Serial / OS Build | |
| ADB Host Machine | `[ ] Mac`  `[ ] Zeiad laptop (adb only)` |
| Evidence Folder (`--out-dir`) | `build/sunmi-qa/` |

Optional baseline setup before running checks:

```bash
./tool/sunmi/adb_helper.sh device-info
./tool/sunmi/adb_helper.sh battery --reset
```

---

## 2. Release Gate Checks

### Check 1 — Clean Install, Side-by-Side Safety & Permissions
- **Commands:**
  ```bash
  # Dev flavor (default: build/app/outputs/flutter-apk/app-dev-debug.apk)
  ./tool/sunmi/adb_helper.sh install
  ./tool/sunmi/adb_helper.sh grant-permissions
  ```
  *(For prod release APK, pass `--flavor prod` and the explicit APK path.)*
- **Verify:**
  1. APK installs without error (`Success`) and does not overwrite the opposite flavor (`com.tashil.erp.dev` and `com.tashil.erp` coexist cleanly on the home screen).
  2. Launcher label renders correctly (`تسهيل (Dev)` / `تسهيل`) and app icon is sharp.
  3. First launch opens cleanly in **Arabic RTL** with Western digits (`0-9`), Cairo font, and zero red error screen or startup crash in `logcat`.
- **Result:** `[ ] PASS`  `[ ] FAIL`
- **Notes / Log ref:**

---

### Check 2 — Cold Start Time (Android 13 Go)
- **Command:**
  ```bash
  ./tool/sunmi/adb_helper.sh cold-start --runs 3
  ```
- **Verify:**
  1. App is force-stopped before each launch (`am start -W -S`).
  2. Record `TotalTime` (ms) across 3 consecutive cold starts.
  3. **Target (provisional, to be calibrated on the first real SUNMI V3 run (`TAS2-7`)):** median `TotalTime <= 2500 ms` on SUNMI V3 Android 13 Go, first interactive frame responsive without ANR or jank.
- **Measurements:**
  - Run 1: `_____ ms` | Run 2: `_____ ms` | Run 3: `_____ ms` | Median: `_____ ms`
- **Result:** `[ ] PASS`  `[ ] FAIL`
- **Notes:**

---

### Check 3 — RAM Footprint with 5,000 Products
- **Setup:** Load/sync a test catalog of **5,000 products** into local Drift SQLite, open product search, scroll rapidly through results, and perform at least 5 Arabic name + barcode lookups.
- **Command:**
  ```bash
  ./tool/sunmi/adb_helper.sh meminfo
  ```
- **Verify:**
  1. Search returns results smoothly with no UI freeze or ANR.
  2. Capture `TOTAL PSS`, `Native Heap`, and `Dalvik Heap` from `meminfo-*.txt`.
  3. **Target (provisional, to be calibrated on the first real SUNMI V3 run (`TAS2-7`)):** `TOTAL PSS <= 250 MB` on SUNMI V3 Android 13 Go; zero OOM or LMK kills during 5 minutes of active browsing/checkout.
- **Measurements:**
  - `TOTAL PSS`: `_____ MB` | `Native Heap`: `_____ MB` | `Dalvik Heap`: `_____ MB`
- **Result:** `[ ] PASS`  `[ ] FAIL`
- **Notes:**

---

### Check 4 — Built-In Thermal Printer (58mm, 384 px Bitmap Width)
- **Setup:** Load a 58mm thermal paper roll. Print a full receipt containing store header (Arabic), cashier name, invoice number, 3+ line items (including weighted quantity & discount), VAT breakdown, total in EGP, and footer barcode/QR.
- **Verify:**
  1. Receipt bitmap renders at **384 px width** with zero left/right clipping or horizontal wrapping errors.
  2. Arabic text is properly shaped (connected glyphs, lam-alef, RTL alignment) and all prices/quantities/dates use clear Western digits (`0-9`).
  3. Paper feeds cleanly past the tear bar with legible print density.
  4. **Commit-then-print failure test (Decision #10):** Open the printer cover (simulate out-of-paper), complete a sale, confirm the sale is **committed once** in local SQLite, an Arabic retry prompt appears, close the cover, tap **Reprint**, and confirm the receipt prints **without duplicating** the sale or stock movement.
- **Result:** `[ ] PASS`  `[ ] FAIL`
- **Notes / Photo ref:**

---

### Check 5 — Camera Barcode (Google ML Kit) & External Scanner
- **Verify:**
  1. Open barcode scan from POS/Products and scan at least:
     - 1 × `EAN-13` retail package
     - 1 × `EAN-8` small package
     - 1 × `Code-128` internal/shelf label
     - 1 × low-light / slightly scuffed barcode
  2. Camera autofocuses and detects each barcode reliably (provisional target `< 500 ms` steady read, to be calibrated on the first real SUNMI V3 run (`TAS2-7`)), matching the right product without duplicate rapid-fire scans.
  3. *(Optional if Bluetooth/USB HID scanner is available):* Scan 3 items with external scanner and confirm focus stays stable and quantities increment cleanly.
- **Result:** `[ ] PASS`  `[ ] FAIL`
- **Notes:**

---

### Check 6 — Offline Sale & Reconnect Sync
- **Setup:** Switch SUNMI V3 to **Airplane Mode** (Wi-Fi and mobile data OFF).
- **Verify:**
  1. Complete a multi-item cash sale (including a fractional/weighted item and a line discount) while completely offline.
  2. Receipt prints normally, local stock balance decrements immediately, and pending outbox count increments by `1`.
  3. Disable Airplane Mode (reconnect Wi-Fi/4G).
  4. Outbox flushes automatically to Cloud Functions (`syncPush`), pending count returns to `0`, and Firestore shows **exactly one** sale document (same ULID, zero duplicates) with matching server-projected `stockLevels`.
- **Result:** `[ ] PASS`  `[ ] FAIL`
- **Notes:**

---

### Check 7 — Power-Off / Hard-Reboot Recovery
- **Setup:** Keep Airplane Mode ON so offline writes remain in the local `sync_outbox`.
  1. Complete and commit **1 offline sale** (verify pending outbox count = `1`).
  2. Start a **second draft cart** (add 2 items, do **not** tap Pay/Commit).
  3. Power off or hard-reboot the SUNMI V3 (hold power button → Power off / Restart).
- **Verify after reboot:**
  1. Launch Tashil ERP: SQLite database opens cleanly (WAL recovery succeeds, zero corruption or crash).
  2. The committed offline sale is still intact and still queued in `sync_outbox` (`pending = 1`).
  3. The uncommitted draft did **not** create a partial/phantom sale or stock movement.
  4. Reconnect to network and confirm the queued offline sale syncs once with zero duplicates.
- **Result:** `[ ] PASS`  `[ ] FAIL`
- **Notes:**

---

## 3. Evidence Collection

Before disconnecting the SUNMI V3, collect the diagnostic bundle:

```bash
# Capture logcat snapshot and battery stats after the test pass
./tool/sunmi/adb_helper.sh logcat
./tool/sunmi/adb_helper.sh battery

# Optional: record a short video of a repro or print/scan flow (Ctrl+C or max duration)
./tool/sunmi/adb_helper.sh screenrecord --duration 45
```

---

## 4. Where to Record Results & Final Sign-Off

1. **Do NOT commit raw logs, APKs, or screenshots containing customer/merchant PII to this public repository.**
2. Copy this filled-in checklist (sections 1–2 and the sign-off table below) into:
   - The **Linear release ticket** (team `TAS2`, e.g., the milestone / release verification issue for that build), **and**
   - The corresponding **GitHub Release notes** or release PR comment.
3. Attach non-PII artifacts (`device-info.txt`, `meminfo-*.txt`, `battery-*.txt`, receipt photo, and redacted `logcat` excerpts if any failure occurred) directly to the Linear ticket (never to Git).

| Field | Value |
|---|---|
| Overall Verdict | `[ ] APPROVED FOR RELEASE`  `[ ] BLOCKED (open follow-up TAS2 issue)` |
| Signed By | |
| Date | |
| Linear Ticket URL | |
| GitHub Release / PR URL | |
