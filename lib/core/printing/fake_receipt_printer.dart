import 'dart:collection';
import 'dart:typed_data';

import 'package:tashil_erp/core/printing/receipt_printer.dart';

/// In-memory [ReceiptPrinter] double for Android emulator testing and unit
/// verification (`TAS2-4` / `TAS2-101`).
///
/// Supports persistent [simulatedStatus] overrides as well as one-shot
/// [failOnceWith] faults so retry flows after `outOfPaper` or `overheat` can
/// be exercised deterministically.
class FakeReceiptPrinter implements ReceiptPrinter {
  new({
    this.simulatedStatus = ReceiptPrinterStatus.ready,
    this.printDelay = Duration.zero,
  });

  /// Persistent status reported until changed by caller or consumed by retry.
  ReceiptPrinterStatus simulatedStatus;

  /// Optional simulated hardware latency per [printBitmap] call.
  final Duration printDelay;

  ReceiptPrinterStatus? _pendingFault;
  final List<Uint8List> _printedBitmaps = <Uint8List>[];
  final List<int> _feedCalls = <int>[];
  int _cutCount = 0;

  /// Unmodifiable list of PNG bitmaps successfully sent to the fake printer.
  List<Uint8List> get printedBitmaps =>
      UnmodifiableListView<Uint8List>(_printedBitmaps);

  /// Line counts passed to [feed].
  List<int> get feedCalls => UnmodifiableListView<int>(_feedCalls);

  /// Number of [cut] calls executed.
  int get cutCount => _cutCount;

  /// Schedules a single-attempt failure with [faultStatus] (for example,
  /// [ReceiptPrinterStatus.outOfPaper] or [ReceiptPrinterStatus.overheat])
  /// that clears automatically after failing once so a retry succeeds.
  void failOnceWith(ReceiptPrinterStatus faultStatus) {
    assert(
      faultStatus != ReceiptPrinterStatus.ready,
      'failOnceWith requires a non-ready fault status.',
    );
    _pendingFault = faultStatus;
  }

  /// Clears recorded jobs and restores [ReceiptPrinterStatus.ready].
  void reset() {
    simulatedStatus = ReceiptPrinterStatus.ready;
    _pendingFault = null;
    _printedBitmaps.clear();
    _feedCalls.clear();
    _cutCount = 0;
  }

  @override
  Future<ReceiptPrinterStatus> status() async =>
      _pendingFault ?? simulatedStatus;

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {
    if (printDelay > Duration.zero) {
      await Future<void>.delayed(printDelay);
    }

    final oneShotFault = _pendingFault;
    if (oneShotFault != null) {
      _pendingFault = null;
      throw PrinterException(
        status: oneShotFault,
        messageAr: oneShotFault.labelAr,
      );
    }

    if (simulatedStatus != ReceiptPrinterStatus.ready) {
      throw PrinterException(
        status: simulatedStatus,
        messageAr: simulatedStatus.labelAr,
      );
    }

    _printedBitmaps.add(Uint8List.fromList(pngBytes));
  }

  @override
  Future<void> feed({int lines = 3}) async {
    if (simulatedStatus != ReceiptPrinterStatus.ready) {
      throw PrinterException(
        status: simulatedStatus,
        messageAr: simulatedStatus.labelAr,
      );
    }
    _feedCalls.add(lines);
  }

  @override
  Future<void> cut() async {
    if (simulatedStatus != ReceiptPrinterStatus.ready) {
      throw PrinterException(
        status: simulatedStatus,
        messageAr: simulatedStatus.labelAr,
      );
    }
    _cutCount += 1;
  }
}
