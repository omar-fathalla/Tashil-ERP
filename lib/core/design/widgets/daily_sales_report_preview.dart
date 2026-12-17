import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';

/// On-screen preview and offscreen 384px thermal raster source for the 58mm
/// Daily Sales Report slip (`TAS2-26`, Step 12).
///
/// Drawn in high-contrast monochrome black-on-white at `384 px` width so the
/// on-screen preview and the printed SUNMI V3 58mm slip are pixel-identical.
class DailySalesReportPreview extends StatelessWidget {
  const new({super.key, required this.document, this.showLogo = true});

  final DailySalesPrintDocument document;
  final bool showLogo;

  @override
  Widget build(BuildContext context) {
    const ink = Colors.black;
    const base = TextStyle(
      fontFamily: 'Cairo',
      color: ink,
      fontSize: 18,
      height: 1.35,
      fontVariations: [FontVariation.weight(500)],
    );
    final bold = base.copyWith(
      fontWeight: FontWeight.w700,
      fontVariations: const [FontVariation.weight(700)],
    );
    final small = base.copyWith(fontSize: 15);
    final sectionTitle = bold.copyWith(fontSize: 19);

    Widget row(String label, String value, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style ?? base)),
          const SizedBox(width: 8),
          Text(value, style: style ?? base, textDirection: TextDirection.ltr),
        ],
      ),
    );

    const rule = Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Divider(height: 1, thickness: 1, color: ink),
    );

    final report = document.report;
    final periodLabel = report.isSingleDay
        ? formatBusinessDayDisplay(report.fromBusinessDay)
        : '${formatBusinessDayDisplay(report.fromBusinessDay)} — '
              '${formatBusinessDayDisplay(report.toBusinessDay)}';

    return SizedBox(
      width: TashilSizes.receiptDots,
      child: ColoredBox(
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: Column(
            key: const Key('daily_sales_report_preview_root'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showLogo) ...[
                const ReceiptStoreEmblem(),
                const SizedBox(height: 8),
              ],
              Text(
                document.storeName,
                textAlign: TextAlign.center,
                style: bold.copyWith(fontSize: 24),
              ),
              if (document.storeSubtitle != null &&
                  document.storeSubtitle!.isNotEmpty)
                Text(
                  document.storeSubtitle!,
                  textAlign: TextAlign.center,
                  style: small,
                ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(width: 2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'تقرير مبيعات اليوم',
                  textAlign: TextAlign.center,
                  style: bold.copyWith(fontSize: 19),
                ),
              ),
              const SizedBox(height: 6),
              row('الفترة', Bidi.ltr(periodLabel), style: small),
              if (document.branchName != null &&
                  document.branchName!.isNotEmpty)
                row('الفرع', document.branchName!, style: small),
              if (document.printedByName != null &&
                  document.printedByName!.isNotEmpty)
                row('بواسطة', document.printedByName!, style: small),
              row(
                'وقت الطباعة',
                Bidi.ltr(document.printedAtLabel),
                style: small,
              ),
              rule,
              Text('ملخص المبيعات', style: sectionTitle),
              row('عدد الفواتير', '${report.salesCount}'),
              row('إجمالي قبل الخصم', Money.amount(report.grossTotal)),
              if (report.discountsTotal > 0)
                row(
                  'إجمالي الخصومات',
                  '-${Money.amount(report.discountsTotal)}',
                ),
              if (report.taxTotal != 0)
                row('صافي الضريبة', Money.amount(report.taxTotal)),
              row('إجمالي المبيعات', Money.amount(report.salesTotal)),
              row(
                'الملغي (${report.voidsCount})',
                '-${Money.amount(report.voidsTotal)}',
              ),
              row(
                'المرتجعات (${report.partialReturnsCount})',
                '-${Money.amount(report.partialReturnsTotal)}',
              ),
              row(
                'صافي المبيعات',
                Money.format(report.netSalesTotal),
                style: bold.copyWith(fontSize: 20),
              ),
              if (document.includeProfit) ...[
                rule,
                Text('الربح التقريبي', style: sectionTitle),
                row(
                  'صافي الإيراد بدون ضريبة',
                  Money.amount(report.netRevenueExVat),
                ),
                row('التكلفة (Snapshot)', Money.amount(report.costTotal)),
                row('الربح التقريبي', Money.format(report.grossProfit)),
                row(
                  'المصروفات',
                  report.expensesTotal > 0
                      ? '-${Money.amount(report.expensesTotal)}'
                      : Money.amount(report.expensesTotal),
                ),
                row('صافي الربح', Money.format(report.netProfit), style: bold),
              ],
              rule,
              Text('حسب طريقة الدفع (صافي)', style: sectionTitle),
              row('نقدي', Money.amount(report.byPayment.cash)),
              row('بطاقة', Money.amount(report.byPayment.card)),
              row('محفظة', Money.amount(report.byPayment.wallet)),
              row('آجل', Money.amount(report.byPayment.credit)),
              if (report.byCashier.isNotEmpty) ...[
                rule,
                Text('حسب الكاشير', style: sectionTitle),
                for (final c in report.byCashier) ...[
                  row(
                    '${c.memberName} (${c.salesCount})',
                    Money.amount(c.netSalesTotal),
                    style: small,
                  ),
                ],
              ],
              rule,
              Text(
                'تسهيل ERP — تقرير محلي',
                textAlign: TextAlign.center,
                style: small,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
