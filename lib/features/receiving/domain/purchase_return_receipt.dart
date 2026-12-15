import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';

/// Builds the 58mm thermal [ReceiptDocument] for a committed supplier purchase
/// return (`إذن مرتجع مشتريات`, `TAS2-43` AC #4).
///
/// Always invoked AFTER [CommittedPurchaseReturn] is committed to Drift
/// (`AGENTS.md` Rule #10: Commit, then print).
ReceiptDocument buildPurchaseReturnReceipt(
  CommittedPurchaseReturn ret, {
  required String storeName,
  String? storeSubtitle,
  String? operatorName,
}) {
  final dateTime = formatCairoTimestamp(ret.deviceTimeMs);

  final paymentLabel = ret.paymentMethod == PurchasePaymentMethod.credit
      ? 'آجل (خصم من حساب المورد)'
      : 'نقدي';
  final subtitleParts = <String>[
    'إذن مرتجع مشتريات',
    if (storeSubtitle != null && storeSubtitle.trim().isNotEmpty)
      storeSubtitle.trim(),
    'المورد: ${ret.supplierName} · $paymentLabel',
    'فاتورة أصلية: ${ret.purchaseNo}',
  ];

  final receiptLines = <ReceiptLine>[
    for (final line in ret.lines)
      ReceiptLine(
        name: '${line.productName} (${line.unitName})',
        quantityMilli: line.quantityMilli,
        unitPricePiastres: roundMulDiv(line.lineNet, 1000, line.quantityMilli),
        lineTotalPiastres: line.lineTotal,
      ),
  ];

  final cleanReason = ret.reason.trim();
  final footerLines = <String>[
    'السبب: $cleanReason',
    if (ret.paymentMethod == PurchasePaymentMethod.credit)
      'يُخصم مبلغ ${Money.format(ret.total)} من مستحقات المورد',
    'توقيع المستلم: ________________',
  ];

  return ReceiptDocument(
    storeName: storeName.trim().isEmpty ? 'تسهيل' : storeName.trim(),
    storeSubtitle: subtitleParts.join('\n'),
    invoiceNo: ret.returnNo,
    dateTime: dateTime,
    cashierName: operatorName,
    lines: receiptLines,
    subtotalPiastres: ret.subTotal,
    vatPiastres: ret.tax > 0 ? ret.tax : null,
    totalPiastres: ret.total,
    qrData:
        'tashil://prn/${ret.returnNo}'
        '?purchase=${ret.purchaseNo}&total=${ret.total}',
    qrCaption: 'إذن مرتجع مشتريات',
    footer: footerLines.join('\n'),
    showLogo: false,
  );
}

/// Renders and prints the 58mm thermal return slip for [ret] (`TAS2-43`).
///
/// Propagates [PrinterException] or rendering errors to the caller so the UI
/// can offer a safe `"إعادة طباعة"` retry without losing or duplicating the
/// already-committed return document (`AGENTS.md` Rule #10).
Future<void> printPurchaseReturnSlip({
  required CommittedPurchaseReturn ret,
  required ReceiptRenderer renderer,
  required ReceiptPrinter printer,
  required String storeName,
  String? storeSubtitle,
  String? operatorName,
}) async {
  final doc = buildPurchaseReturnReceipt(
    ret,
    storeName: storeName,
    storeSubtitle: storeSubtitle,
    operatorName: operatorName,
  );
  final raster = await renderer.renderDocument(doc);
  await printer.printBitmap(raster.pngBytes);
  await printer.feed();
  await printer.cut();
}
