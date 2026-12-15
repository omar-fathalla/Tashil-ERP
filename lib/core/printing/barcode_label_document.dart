import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/widgets/barcode_label_preview.dart';

/// Structured payload for a printable 58mm (`384 px`) product barcode label
/// (`TAS2-13`).
@immutable
class BarcodeLabelDocument {
  const new({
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

  /// Builds the exact 384 px monochrome [BarcodeLabelPreview] widget used for
  /// both on-screen preview and thermal bitmap rasterization.
  Widget toWidget() => BarcodeLabelPreview(
    productName: productName,
    barcode: barcode,
    pricePiastres: pricePiastres,
    unitName: unitName,
    storeName: storeName,
    showPrice: showPrice,
  );
}
