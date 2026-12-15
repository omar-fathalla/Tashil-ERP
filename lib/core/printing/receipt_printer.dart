import 'dart:typed_data';

/// Hardware state reported by a [ReceiptPrinter].
enum ReceiptPrinterStatus {
  /// Printer is bound and ready to print bitmaps.
  ready('جاهزة للطباعة'),

  /// Paper roll is empty or not detected.
  outOfPaper('نفاد الورق — أدخل بكرة ورق جديدة'),

  /// Print head or motor is overheated.
  overheat('الطابعة ساخنة — انتظر قليلاً ثم أعد المحاولة'),

  /// Paper compartment cover is open or unlatched.
  coverOpen('غطاء الطابعة مفتوح'),

  /// Printer service is disconnected or offline.
  offline('الطابعة غير متصلة'),

  /// Other hardware error condition (e.g., paper jam or cutter issue).
  error('خطأ في الطابعة'),

  /// Printer status is unavailable (e.g., non-SUNMI emulator without SDK).
  unknown('حالة الطابعة غير معروفة');

  new(this.labelAr);

  /// User-facing Arabic description of the status.
  final String labelAr;

  /// Whether a print attempt is expected to succeed without user intervention.
  bool get isPrintable => this == ReceiptPrinterStatus.ready;
}

/// Exception thrown when a thermal printer cannot complete a print operation.
///
/// The POS rule (`docs/decisions.md` #10) commits the sale locally before
/// printing, so callers catch [PrinterException] to prompt retry without ever
/// duplicating or rolling back a committed sale.
class PrinterException implements Exception {
  const new({
    required this.status,
    required this.messageAr,
    this.retryable = true,
    this.cause,
  });

  final ReceiptPrinterStatus status;
  final String messageAr;
  final bool retryable;
  final Object? cause;

  @override
  String toString() => 'PrinterException($status): $messageAr';
}

/// Timing and payload telemetry for a single receipt render + print cycle.
class PrintJobMetrics {
  const new({
    required this.renderDuration,
    required this.printDuration,
    required this.bitmapBytes,
    required this.widthPx,
    required this.heightPx,
  });

  final Duration renderDuration;
  final Duration printDuration;
  final int bitmapBytes;
  final int widthPx;
  final int heightPx;

  /// Combined render + printer transfer time.
  Duration get totalDuration => renderDuration + printDuration;
}

/// Hardware-agnostic interface for 58mm thermal bitmap receipt printers.
///
/// Production builds use `SunmiReceiptPrinter`, while tests and standard
/// Android emulators use `FakeReceiptPrinter` via `sunmi_receipt_printer.dart`
/// and `fake_receipt_printer.dart`.
abstract interface class ReceiptPrinter {
  /// Reads the current hardware status.
  Future<ReceiptPrinterStatus> status();

  /// Sends a pre-rendered PNG bitmap (expected 384 px wide for 58mm @ 203 dpi).
  Future<void> printBitmap(Uint8List pngBytes);

  /// Advances paper by [lines] blank text rows.
  Future<void> feed({int lines = 3});

  /// Executes the paper cutter when supported by the hardware.
  Future<void> cut();
}
