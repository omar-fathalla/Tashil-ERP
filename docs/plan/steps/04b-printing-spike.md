# Step 04b · Spike: Arabic thermal printing on SUNMI V3

- **Linear:** TAS2-59.
- **Depends on:** 02. **Parallel with:** 04. **Unblocks:** 11.
- **Checkpoint:** needs the real SUNMI V3. The agent builds the APK and a test
  checklist; the owner runs it on the device and reports results.

## Goal
Prove a full Arabic receipt prints as a bitmap on the 58mm printer, fast and
sharp enough, and record the chosen library.

## Tasks
1. Research current packages (check pub.dev dates): `sunmi_printer_plus`
   and alternatives; note license and last release. Record in the PR.
2. `lib/core/printing/`: `ReceiptPrinter` interface (`printBitmap`,
   `status`, `cut/feed`), `SunmiReceiptPrinter`, `FakeReceiptPrinter`.
3. `ReceiptRenderer`: builds the receipt with Flutter widgets (reuse
   `receipt_preview.dart` from the design system) and rasterizes to a
   384-px-wide 1-bit/grayscale image (58mm @ 203 dpi). Cairo font, RTL,
   Western digits, logo, QR (`qr_flutter`), totals table, footer.
4. Debug screen (dev flavor only): sample short/long receipts, print 1 and 20
   copies, shows render ms and print ms.
5. Also check on device: camera scanning with `mobile_scanner` (ML Kit)
   speed, and a Bluetooth keyboard-wedge scanner typing into a field.
6. Write results to `docs/decisions.md` (#13) and `docs/spikes/printing.md`:
   library, render/print time, quality photos, issues.

## Acceptance criteria
- [ ] Owner prints the sample receipt on SUNMI V3: Arabic shaped correctly, RTL, numbers aligned, QR scannable.
- [ ] Render + print of a 15-line receipt < 2 s (measured, recorded).
- [ ] Printer errors (no paper, overheat) show a clear message; sale flow can retry printing.
- [ ] Decision recorded; if bitmap fails, a written alternative before step 11.

## Tests
Golden test of the rendered receipt image (`test/core/printing/receipt_golden_test.dart`),
unit test of width/scaling, fake printer test of retry.
