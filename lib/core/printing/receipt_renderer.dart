import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';

/// Output of rasterizing a receipt widget into a thermal-ready PNG image.
class ReceiptRasterResult {
  const new({
    required this.pngBytes,
    required this.widthPx,
    required this.heightPx,
    required this.renderDuration,
  });

  final Uint8List pngBytes;
  final int widthPx;
  final int heightPx;
  final Duration renderDuration;
}

/// Converts a [ReceiptDocument] or mounted [RepaintBoundary] into a 384 px
/// wide PNG bitmap suitable for 58mm @ 203 dpi thermal printers.
class ReceiptRenderer {
  const new();

  /// Rasterizes a mounted [RepaintBoundary] identified by [boundaryKey].
  Future<ReceiptRasterResult> renderFromBoundaryKey(
    GlobalKey boundaryKey, {
    double pixelRatio = 1.0,
  }) {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      throw StateError(
        'boundaryKey is not attached to a mounted RenderRepaintBoundary.',
      );
    }
    return renderFromBoundary(renderObject, pixelRatio: pixelRatio);
  }

  /// Rasterizes an already laid-out [RenderRepaintBoundary] to PNG bytes.
  Future<ReceiptRasterResult> renderFromBoundary(
    RenderRepaintBoundary boundary, {
    double pixelRatio = 1.0,
  }) async {
    final stopwatch = Stopwatch()..start();
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode receipt bitmap as PNG.');
      }
      stopwatch.stop();
      return ReceiptRasterResult(
        pngBytes: byteData.buffer.asUint8List(),
        widthPx: image.width,
        heightPx: image.height,
        renderDuration: stopwatch.elapsed,
      );
    } finally {
      image.dispose();
    }
  }

  /// Renders [document] offscreen without needing a visible widget tree,
  /// enforcing `width = TashilSizes.receiptDots` (`384 px`, `pixelRatio = 1`).
  Future<ReceiptRasterResult> renderDocument(
    ReceiptDocument document, {
    double width = TashilSizes.receiptDots,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) => renderWidget(
    document.toWidget(),
    width: width,
    pixelRatio: pixelRatio,
    theme: theme,
  );

  /// Renders any receipt [widget] offscreen at exact [width] and [pixelRatio].
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = TashilSizes.receiptDots,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    final binding = WidgetsBinding.instance;
    final view = binding.platformDispatcher.views.first;
    final stopwatch = Stopwatch()..start();

    final repaintBoundary = RenderRepaintBoundary();
    final renderView = RenderView(
      view: view,
      configuration: ViewConfiguration(
        logicalConstraints: BoxConstraints.tightFor(width: width),
        physicalConstraints: BoxConstraints.tightFor(width: width * pixelRatio),
        devicePixelRatio: pixelRatio,
      ),
      child: RenderPositionedBox(
        alignment: Alignment.topCenter,
        child: repaintBoundary,
      ),
    );

    final pipelineOwner = PipelineOwner();
    final buildOwner = BuildOwner(focusManager: FocusManager());
    pipelineOwner.rootNode = renderView;
    renderView.prepareInitialFrame();

    final resolvedTheme = theme ?? TashilTheme.light();
    final rootElement = RenderObjectToWidgetAdapter<RenderBox>(
      container: repaintBoundary,
      child: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 2000),
          devicePixelRatio: pixelRatio,
        ),
        child: Localizations(
          locale: TashilLocale.arabic,
          delegates: TashilLocale.delegates,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Theme(
              data: resolvedTheme,
              child: SizedBox(width: width, child: widget),
            ),
          ),
        ),
      ),
    ).attachToRenderTree(buildOwner);

    try {
      buildOwner
        ..buildScope(rootElement)
        ..finalizeTree();
      pipelineOwner
        ..flushLayout()
        ..flushCompositingBits()
        ..flushPaint();

      final image = await repaintBoundary.toImage(pixelRatio: pixelRatio);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData == null) {
          throw StateError('Failed to encode offscreen receipt bitmap as PNG.');
        }
        stopwatch.stop();
        return ReceiptRasterResult(
          pngBytes: byteData.buffer.asUint8List(),
          widthPx: image.width,
          heightPx: image.height,
          renderDuration: stopwatch.elapsed,
        );
      } finally {
        image.dispose();
      }
    } finally {
      buildOwner
        ..buildScope(
          rootElement,
          () => rootElement.update(
            RenderObjectToWidgetAdapter<RenderBox>(container: repaintBoundary),
          ),
        )
        ..finalizeTree();
      pipelineOwner
        ..rootNode = null
        ..dispose();
      renderView.dispose();
    }
  }

  /// Expected thermal printhead width in pixels (58mm @ 203 dpi).
  static int get expectedWidthPx => TashilSizes.receiptDots.toInt();

  /// Rasterizes [document], sends it to [printer], feeds paper, and optionally
  /// cuts, enforcing [expectedWidthPx] and returning render + print timings.
  Future<PrintJobMetrics> renderAndPrint({
    required ReceiptDocument document,
    required ReceiptPrinter printer,
    int feedLines = 3,
    bool cutPaper = true,
  }) async {
    final raster = await renderDocument(document);
    if (raster.widthPx != expectedWidthPx) {
      throw StateError(
        'Expected ${expectedWidthPx}px receipt bitmap, '
        'got ${raster.widthPx}px.',
      );
    }
    final printWatch = Stopwatch()..start();
    await printer.printBitmap(raster.pngBytes);
    await printer.feed(lines: feedLines);
    if (cutPaper) {
      await printer.cut();
    }
    printWatch.stop();

    return PrintJobMetrics(
      renderDuration: raster.renderDuration,
      printDuration: printWatch.elapsed,
      bitmapBytes: raster.pngBytes.length,
      widthPx: raster.widthPx,
      heightPx: raster.heightPx,
    );
  }
}
