import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';

/// Display data for one line on [ReceiptPreview].
///
/// Quantities are integer thousandths (`quantityMilli`) and all monetary
/// values (`unitPricePiastres`, `lineTotalPiastres`) are pre-computed by the
/// caller using the canonical rounding implementation.
class ReceiptLine {
  const new({
    required this.name,
    required this.quantityMilli,
    required this.unitPricePiastres,
    required this.lineTotalPiastres,
    this.subtitle,
  });

  final String name;
  final int quantityMilli;
  final int unitPricePiastres;
  final int lineTotalPiastres;
  final String? subtitle;
}

/// Monochrome thermal-printer-safe vector emblem rendered at the top of a
/// receipt when no custom store logo widget is supplied.
class ReceiptStoreEmblem extends StatelessWidget {
  const new({super.key, this.label = 'تسهيل'});

  final String label;

  @override
  Widget build(BuildContext context) {
    const ink = Colors.black;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(width: 2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.storefront_outlined, color: ink, size: 22),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: ink,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                fontVariations: [FontVariation.weight(700)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// On-screen preview and raster source of the 58mm thermal receipt.
///
/// It is drawn at the printer's real width (384 dots) in black on white,
/// whatever the app theme, because the same widget is rasterised to a bitmap
/// for the SUNMI printer (Arabic text cannot be sent as printer text).
///
/// Display only: [subtotalPiastres] and [totalPiastres] are supplied by the
/// caller rather than computed inside the UI.
class ReceiptPreview extends StatelessWidget {
  const new({
    super.key,
    required this.storeName,
    required this.invoiceNo,
    required this.dateTime,
    required this.lines,
    required this.subtotalPiastres,
    required this.totalPiastres,
    this.discountPiastres = 0,
    this.footer = 'شكراً لزيارتكم',
    this.showLogo = false,
    this.logo,
    this.storeSubtitle,
    this.cashierName,
    this.vatPiastres,
    this.vatLabel = 'يشمل ضريبة ق.م',
    this.paidPiastres,
    this.changePiastres,
    this.bannerText,
    this.qrData,
    this.qrCaption = 'امسح للتحقق من الفاتورة',
  });

  final String storeName;
  final String invoiceNo;
  final String dateTime;
  final List<ReceiptLine> lines;
  final int subtotalPiastres;
  final int discountPiastres;
  final int totalPiastres;
  final String footer;
  final bool showLogo;
  final Widget? logo;
  final String? storeSubtitle;
  final String? cashierName;
  final int? vatPiastres;
  final String vatLabel;
  final int? paidPiastres;
  final int? changePiastres;
  final String? bannerText;
  final String? qrData;
  final String qrCaption;

  @override
  Widget build(BuildContext context) {
    const ink = Colors.black;
    const base = TextStyle(
      fontFamily: 'Cairo',
      color: ink,
      fontSize: 18,
      height: 1.3,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final bold = base.copyWith(
      fontWeight: FontWeight.w700,
      fontVariations: const [FontVariation.weight(700)],
    );
    final small = base.copyWith(fontSize: 15);

    Widget row(String a, String b, {TextStyle? style}) => Row(
      children: [
        Expanded(child: Text(a, style: style ?? base)),
        Text(b, style: style ?? base, textDirection: TextDirection.ltr),
      ],
    );

    const rule = Divider(color: ink, thickness: 1, height: 12);
    final hasQr = qrData != null && qrData!.isNotEmpty;

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        width: TashilSizes.receiptDots,
        color: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (logo != null) ...[
              logo!,
              const SizedBox(height: 8),
            ] else if (showLogo) ...[
              const ReceiptStoreEmblem(),
              const SizedBox(height: 8),
            ],
            Text(
              storeName,
              textAlign: TextAlign.center,
              style: bold.copyWith(fontSize: 26),
            ),
            if (storeSubtitle != null && storeSubtitle!.isNotEmpty)
              Text(storeSubtitle!, textAlign: TextAlign.center, style: small),
            if (bannerText != null && bannerText!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                key: const Key('receipt_copy_banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  border: Border.all(width: 2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '*** ${bannerText!.trim()} ***',
                  textAlign: TextAlign.center,
                  style: bold.copyWith(fontSize: 20),
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              'فاتورة ${Bidi.ltr(invoiceNo)}',
              textAlign: TextAlign.center,
              style: base,
            ),
            Text(dateTime, textAlign: TextAlign.center, style: base),
            if (cashierName != null && cashierName!.isNotEmpty)
              Text(
                'الكاشير: $cashierName',
                textAlign: TextAlign.center,
                style: small,
              ),
            rule,
            for (final l in lines) ...[
              Text(l.name, style: bold, softWrap: true),
              row(
                Bidi.ltr(
                  '${Money.qty(l.quantityMilli)} × '
                  '${Money.amount(l.unitPricePiastres)}',
                ),
                Money.amount(l.lineTotalPiastres),
              ),
              if (l.subtitle != null && l.subtitle!.trim().isNotEmpty)
                Text(l.subtitle!.trim(), style: small, softWrap: true),
            ],
            rule,
            row('الإجمالي الفرعي', Money.amount(subtotalPiastres)),
            if (discountPiastres != 0)
              row('خصم', '-${Money.amount(discountPiastres)}'),
            if (vatPiastres != null)
              row(vatLabel, Money.amount(vatPiastres!), style: small),
            row(
              'الإجمالي',
              Money.format(totalPiastres),
              style: bold.copyWith(fontSize: 22),
            ),
            if (paidPiastres != null)
              row('المدفوع', Money.amount(paidPiastres!)),
            if (changePiastres != null)
              row('الباقي', Money.amount(changePiastres!)),
            rule,
            if (hasQr) ...[
              const SizedBox(height: 6),
              Center(
                child: Semantics(
                  label: qrData,
                  child: ColoredBox(
                    key: const Key('receipt_qr_code'),
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: CustomPaint(
                        size: const Size.square(156),
                        painter: QrPainter(
                          data: qrData!,
                          version: QrVersions.auto,
                          errorCorrectionLevel: QrErrorCorrectLevel.M,
                          gapless: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (qrCaption.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(qrCaption, textAlign: TextAlign.center, style: small),
              ],
              rule,
            ],
            Text(footer, textAlign: TextAlign.center, style: base),
          ],
        ),
      ),
    );
  }
}
