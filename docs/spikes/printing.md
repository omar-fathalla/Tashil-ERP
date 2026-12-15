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
- **`ReceiptDocument`** (`lib/core/printing/receipt_document.dart`): Structured payload using integer piastres & `quantityMilli` (`core-schema §1.2-§1.4`) with `shortSample()` (3 items) and `longSample()` (15 items).
- **`ReceiptPrinter`** (`lib/core/printing/receipt_printer.dart`): Hardware-agnostic interface (`status()`, `printBitmap(Uint8List)`, `feed()`, `cut()`) with typed `ReceiptPrinterStatus` (`ready`, `outOfPaper`, `overheat`, `coverOpen`, `offline`, `error`, `unknown`) and `PrinterException`.
- **`SunmiReceiptPrinter`** (`lib/core/printing/sunmi_receipt_printer.dart`): Production adapter mapping `PrinterSdk` statuses and surfacing `PlatformException` / `MissingPluginException` cleanly as `PrinterException`. Note: Flutter encodes RGBA PNG bytes which `SunmiPrinterClass.printImage` decodes and prints using `ImageAlgorithm.DITHERING`; thermal contrast and dithering quality must be confirmed on physical SUNMI V3 hardware in `TAS2-7`.
- **`FakeReceiptPrinter`** (`lib/core/printing/fake_receipt_printer.dart`): Deterministic test & emulator double supporting `simulatedStatus` overrides and one-shot `failOnceWith(...)` retry scenarios without violating the commit-before-print rule (`docs/decisions.md` #10).
- **`ReceiptRenderer`** (`lib/core/printing/receipt_renderer.dart`): Always rasterizes via offscreen `renderDocument(...)` / `renderAndPrint(...)` at enforced `384 px` width (independent of device viewport scaling) while measuring `renderDuration` and `printDuration`.
- **`PrintingSpikeScreen`** (`lib/features/printing/presentation/printing_spike_screen.dart`): Gated on `AppFlavor.dev` (`isDevFlavorProvider` — available in debug, profile, and release dev builds for realistic AOT timings, hidden in `prod`). Benchmarks short (3 items) and long (15 items) receipts, 1 copy and 20 consecutive copies (`render + print` per copy), simulated fault retries, and status inspection.

## 3. Offscreen & Mac Verification

- `ReceiptRenderer.renderDocument` generates exact `384 px` PNG bitmaps for a 15-item Arabic receipt with bundled Cairo Arabic shaping, Western digits, vector emblem, and `qr_flutter` QR code well under `2000 ms` (`< 2 s` Step 04b acceptance criterion).
- Goldens under `test/goldens/receipt_golden_test.dart` lock both Mac platform Cairo rendering (`goldens/macos/receipt_58mm_arabic.png`) and Linux CI baselines (`goldens/ci/receipt_58mm_arabic.png`) at strict `0.0` pixel tolerance.
- Physical SUNMI V3 verification (`TAS2-7`, using `flutter run --profile --flavor dev -t lib/main_dev.dart`): 15-item `< 2 s` timing, `ImageAlgorithm.DITHERING` contrast check, 20 consecutive copies, paper cut, `ERR_PAPER_OUT` handling, plus Step 04b task 5 camera/Bluetooth wedge barcode scanner speed checks.
