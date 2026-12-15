# Step 04b · SUNMI V3 58mm Arabic Bitmap Printing Spike

- **References:** `TAS2-4` · `TAS2-59` · [`docs/plan/steps/04b-printing-spike.md`](../plan/steps/04b-printing-spike.md) · [`docs/decisions.md`](../decisions.md) (#13, #10)
- **Date:** 2026-12-15

## 1. Selected Libraries

| Purpose | Package | License | Version Constraint | Rationale |
|---|---|---|---|---|
| SUNMI PrinterX thermal image printing & status | `sunmi_printer_plus` | BSD-3-Clause | `^4.2.0` | Wraps `com.sunmi.printerx.PrinterSdk` (`SunmiPrinter.printImage`, `SunmiPrinter.lineWrap`, `SunmiPrinter.cutPaper`, `SunmiConfig.getStatus`) supporting bitmap dithering on SUNMI V3 Android 13 Go |
| Receipt QR generation | `qr_flutter` | BSD-3-Clause | `^4.1.0` | Renders crisp monochrome square-module QR codes directly inside the Flutter receipt widget tree offline (`QrErrorCorrectLevel.M`) |

### Alternatives Considered
- **Native ESC/POS Arabic text commands (`printText` / CP864 / CP1256):** Rejected. 58mm thermal firmware varies across units, often breaks Arabic contextual shaping, lam-alef ligatures, tashkeel, and mixed RTL/LTR numbers.
- **Pre-rendering raw raster via `image` package:** Unnecessary extra binary/CPU dependency; Flutter's Skia/Impeller `RepaintBoundary.toImage` renders bundled `Cairo-Variable.ttf` and vector icons natively into PNG bytes accepted directly by `BitmapFactory.decodeByteArray` in `sunmi_printer_plus`.

## 2. Architecture (`lib/core/printing/` + `lib/core/design/`)

- **`ReceiptPreview`** (`lib/core/design/widgets/receipt_preview.dart`): Monochrome black-on-white thermal widget fixed to `384 px` (`TashilSizes.receiptDots`, 58mm @ 203 dpi), using bundled `Cairo` RTL layout, tabular Western numerals (`0-9`), vector store logo (`ReceiptStoreEmblem`), long-name wrapping (`softWrap: true`), VAT/totals breakdown, `QrImageView`, and Arabic footer.
- **`ReceiptDocument`** (`lib/core/printing/receipt_document.dart`): Structured payload using integer piastres & `quantityMilli` (`core-schema §1.2-§1.4`) with `shortSample()` (3 items) and `longSample()` (10 items).
- **`ReceiptPrinter`** (`lib/core/printing/receipt_printer.dart`): Hardware-agnostic interface (`status()`, `printBitmap(Uint8List)`, `feed()`, `cut()`) with typed `ReceiptPrinterStatus` (`ready`, `outOfPaper`, `overheat`, `coverOpen`, `offline`, `error`, `unknown`) and `PrinterException`.
- **`SunmiReceiptPrinter`** (`lib/core/printing/sunmi_receipt_printer.dart`): Production adapter mapping `PrinterSdk` statuses and surfacing `PlatformException` / `MissingPluginException` cleanly as `PrinterException`.
- **`FakeReceiptPrinter`** (`lib/core/printing/fake_receipt_printer.dart`): Deterministic test & emulator double supporting `simulatedStatus` overrides and one-shot `failOnceWith(...)` retry scenarios without violating the commit-before-print rule (`docs/decisions.md` #10).
- **`ReceiptRenderer`** (`lib/core/printing/receipt_renderer.dart`): Rasterizes either a mounted `RepaintBoundary` (`renderFromBoundaryKey`) or any offscreen `ReceiptDocument` (`renderDocument`) into exact `384 px` PNG bytes while measuring `renderDuration`, plus `renderAndPrint(...)` for `PrintJobMetrics`.
- **`PrintingSpikeScreen`** (`lib/features/printing/presentation/printing_spike_screen.dart`): Dev-only (`kDebugMode`) benchmark screen reachable from `HomeScreen` to test short/long receipts, 1 and 20 copies, simulated `outOfPaper` / `overheat` retries, live render/print timing vs the `< 3 s` budget, and real SUNMI V3 output.

## 3. Offscreen & Mac Verification

- `ReceiptRenderer.renderDocument` generates exact `384 px` PNG bitmaps with bundled Cairo Arabic shaping, Western digits, vector emblem, and `qr_flutter` QR code cleanly under 200 ms offscreen (budget: `< 3000 ms` per 10-item receipt).
- Goldens under `test/goldens/receipt_golden_test.dart` lock both Mac platform Cairo rendering (`goldens/macos/receipt_58mm_arabic.png`) and Linux CI baselines (`goldens/ci/receipt_58mm_arabic.png`) at strict `0.0` pixel tolerance.
- Real SUNMI V3 hardware verification (`10` items `< 3 s`, 20 consecutive prints, paper cut, Arabic legibility, QR scan) is tracked for the owner on physical hardware in `TAS2-7`.
