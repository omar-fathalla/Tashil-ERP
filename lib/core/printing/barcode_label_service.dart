import 'dart:math' show Random;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/printing/barcode_encoder.dart';
import 'package:tashil_erp/core/printing/barcode_label_document.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';

/// Maximum labels allowed in a single print job to prevent accidental roll
/// depletion on 58mm thermal printers (`TAS2-13`).
const int kMaxBarcodeLabelCopies = 100;

/// Result telemetry returned after printing one or more product barcode labels.
@immutable
class BarcodeLabelPrintResult {
  const new({
    required this.copiesPrinted,
    required this.barcode,
    required this.metrics,
  });

  final int copiesPrinted;
  final String barcode;
  final PrintJobMetrics metrics;
}

/// Generates a unique in-store EAN-13 internal barcode (`29...`) that does not
/// collide with any active barcode in Drift `product_barcodes` or [exclude]
/// (`TAS2-13` AC #1).
Future<String> generateUniqueInternalBarcode(
  AppDatabase db, {
  Set<String> exclude = const <String>{},
  String prefix = kInternalBarcodePrefix,
  Random? random,
  int maxAttempts = 50,
}) async {
  for (var attempt = 0; attempt < maxAttempts; attempt++) {
    final candidate = generateInternalEan13(prefix: prefix, random: random);
    if (exclude.contains(candidate)) continue;

    final existing =
        await (db.select(db.productBarcodes)
              ..where((b) => b.barcode.equals(candidate) & b.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (existing == null) {
      return candidate;
    }
  }
  throw StateError('Unable to generate a unique internal barcode.');
}

/// Renders a [BarcodeLabelDocument] once at 384 px width and prints copies
/// onto the configured [ReceiptPrinter] (`TAS2-13` AC #2 & #3).
class BarcodeLabelPrinter {
  const new({required this.renderer, required this.printer});

  final ReceiptRenderer renderer;
  final ReceiptPrinter printer;

  Future<BarcodeLabelPrintResult> printLabels({
    required BarcodeLabelDocument label,
    required int copies,
    int feedLinesBetweenCopies = 2,
    int finalFeedLines = 3,
    bool cutPaper = false,
  }) async {
    if (copies < 1 || copies > kMaxBarcodeLabelCopies) {
      throw ArgumentError.value(
        copies,
        'copies',
        'Copies must be between 1 and $kMaxBarcodeLabelCopies.',
      );
    }

    final encoded = encodeBarcodeModules(label.barcode);
    if (encoded == null) {
      throw ArgumentError.value(
        label.barcode,
        'label.barcode',
        'Barcode cannot be encoded as EAN-13 or Code128B.',
      );
    }

    final raster = await renderer.renderWidget(label.toWidget());
    if (raster.widthPx != ReceiptRenderer.expectedWidthPx) {
      throw StateError(
        'Expected ${ReceiptRenderer.expectedWidthPx}px barcode label bitmap, '
        'got ${raster.widthPx}px.',
      );
    }

    final printWatch = Stopwatch()..start();
    for (var i = 0; i < copies; i++) {
      await printer.printBitmap(raster.pngBytes);
      final isLast = i == copies - 1;
      await printer.feed(
        lines: isLast ? finalFeedLines : feedLinesBetweenCopies,
      );
    }
    if (cutPaper) {
      await printer.cut();
    }
    printWatch.stop();

    return BarcodeLabelPrintResult(
      copiesPrinted: copies,
      barcode: encoded.data,
      metrics: PrintJobMetrics(
        renderDuration: raster.renderDuration,
        printDuration: printWatch.elapsed,
        bitmapBytes: raster.pngBytes.length,
        widthPx: raster.widthPx,
        heightPx: raster.heightPx,
      ),
    );
  }
}

/// Riverpod provider wiring [BarcodeLabelPrinter] to [receiptRendererProvider]
/// and [receiptPrinterProvider].
final barcodeLabelPrinterProvider = Provider<BarcodeLabelPrinter>(
  (ref) => BarcodeLabelPrinter(
    renderer: ref.watch(receiptRendererProvider),
    printer: ref.watch(receiptPrinterProvider),
  ),
);
