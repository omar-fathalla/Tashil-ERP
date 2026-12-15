import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/printing/sunmi_receipt_printer.dart';

/// Provides the 58mm thermal bitmap renderer.
final receiptRendererProvider = Provider<ReceiptRenderer>(
  (ref) => const ReceiptRenderer(),
);

/// Provides the active [ReceiptPrinter] implementation (SUNMI PrinterX on
/// hardware; overridden with `FakeReceiptPrinter` in tests and emulators).
final receiptPrinterProvider = Provider<ReceiptPrinter>(
  (ref) => SunmiReceiptPrinter(),
);
