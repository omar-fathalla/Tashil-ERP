import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/printing/barcode_encoder.dart';

/// On-screen preview and offscreen raster source for a 58mm (`384 px`) thermal
/// product barcode label (`TAS2-13`).
///
/// Drawn in crisp monochrome black-on-white regardless of app theme so the
/// on-screen preview and the bitmap sent to the SUNMI thermal printer are
/// pixel-identical.
class BarcodeLabelPreview extends StatelessWidget {
  const new({
    super.key,
    required this.productName,
    required this.barcode,
    required this.pricePiastres,
    this.unitName,
    this.storeName,
    this.showPrice = true,
  });

  final String productName;
  final String barcode;

  /// Selling price in integer piastres (`1250` = `12.50 ج.م`).
  final int pricePiastres;
  final String? unitName;
  final String? storeName;
  final bool showPrice;

  @override
  Widget build(BuildContext context) {
    const ink = Colors.black;
    const baseStyle = TextStyle(
      fontFamily: 'Cairo',
      color: ink,
      fontSize: 18,
      height: 1.25,
    );
    final encoded = encodeBarcodeModules(barcode);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: TashilSizes.receiptDots,
        color: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: DefaultTextStyle(
          style: baseStyle,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (storeName != null && storeName!.trim().isNotEmpty) ...[
                Text(
                  storeName!.trim(),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: baseStyle.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    fontVariations: const [FontVariation.weight(600)],
                  ),
                ),
                const SizedBox(height: 2),
              ],
              Text(
                productName,
                key: const Key('barcode_label_product_name'),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: baseStyle.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  fontVariations: const [FontVariation.weight(700)],
                ),
              ),
              if (unitName != null && unitName!.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  unitName!.trim(),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: baseStyle.copyWith(fontSize: 15),
                ),
              ],
              if (showPrice) ...[
                const SizedBox(height: 4),
                Text(
                  Money.format(pricePiastres),
                  key: const Key('barcode_label_price'),
                  textAlign: TextAlign.center,
                  style: baseStyle.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    fontVariations: const [FontVariation.weight(700)],
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              if (encoded != null)
                SizedBox(
                  height: 88,
                  child: CustomPaint(
                    key: const Key('barcode_label_bars'),
                    painter: _ThermalBarcodePainter(encoded: encoded),
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'باركود غير صالح للطباعة',
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                Bidi.ltr(encoded?.data ?? barcode),
                key: const Key('barcode_label_code_text'),
                textAlign: TextAlign.center,
                style: baseStyle.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  fontVariations: const [FontVariation.weight(600)],
                  letterSpacing: 1.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paints crisp integer-dot-width 1D bars with anti-aliasing disabled so
/// 203 dpi thermal printheads produce clean, scanner-readable edges.
class _ThermalBarcodePainter extends CustomPainter {
  const new({required this.encoded});

  final EncodedBarcode encoded;

  @override
  void paint(Canvas canvas, Size size) {
    final modules = encoded.modules;
    if (modules.isEmpty || size.width <= 0 || size.height <= 0) return;

    // Reserve at least 10-module quiet zones on both sides when space allows,
    // snapping bar width to whole thermal printer dots.
    const quietModulesEachSide = 10;
    final totalModulesWithQuiet = modules.length + quietModulesEachSide * 2;
    var dotWidth = (size.width / totalModulesWithQuiet).floor();
    if (dotWidth < 1) {
      // Fallback: fit bars without full quiet-zone padding, minimum 1 dot.
      dotWidth = (size.width / modules.length).floor();
      if (dotWidth < 1) dotWidth = 1;
    }

    final barcodeWidth = modules.length * dotWidth;
    final startX = ((size.width - barcodeWidth) / 2).floorToDouble();

    final barPaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    var i = 0;
    while (i < modules.length) {
      if (!modules[i]) {
        i++;
        continue;
      }
      final runStart = i;
      while (i < modules.length && modules[i]) {
        i++;
      }
      final rect = Rect.fromLTWH(
        startX + runStart * dotWidth,
        0,
        (i - runStart) * dotWidth.toDouble(),
        size.height,
      );
      canvas.drawRect(rect, barPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ThermalBarcodePainter oldDelegate) =>
      oldDelegate.encoded.data != encoded.data ||
      oldDelegate.encoded.symbology != encoded.symbology;
}
