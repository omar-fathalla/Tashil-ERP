import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/printing/sunmi_receipt_printer.dart';

/// True only when the app is bootstrapped with [AppFlavor.dev].
///
/// Works in debug, profile, and release builds of `--flavor dev` so AOT
/// printer benchmarks can run on hardware without leaking into `prod`, while
/// returning `false` cleanly if `appConfigProvider` is unoverridden in unit
/// tests.
final isDevFlavorProvider = Provider<bool>((ref) {
  try {
    return ref.watch(appConfigProvider).flavor == AppFlavor.dev;
  } on Object {
    return false;
  }
});

/// Provides the 58mm thermal bitmap renderer.
final receiptRendererProvider = Provider<ReceiptRenderer>(
  (ref) => const ReceiptRenderer(),
);

/// Provides the active [ReceiptPrinter] implementation (SUNMI PrinterX on
/// hardware; overridden with `FakeReceiptPrinter` in tests and emulators).
final receiptPrinterProvider = Provider<ReceiptPrinter>(
  (ref) => SunmiReceiptPrinter(),
);
