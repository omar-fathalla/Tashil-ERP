import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';

/// Display line for one manual cash-drawer movement printed on a 58mm Z-Report
/// (`TAS2-45`).
class ZReportMovementLine {
  const new({
    required this.isCashOut,
    required this.reason,
    required this.amountPiastres,
  });

  final bool isCashOut;
  final String reason;
  final int amountPiastres;
}

/// Display line for one Egyptian banknote denomination count on a 58mm
/// Z-Report (`TAS2-45`).
class ZReportDenominationLine {
  const new({required this.denominationPiastres, required this.count});

  final int denominationPiastres;
  final int count;

  int get subtotalPiastres => denominationPiastres * count;
}

/// On-screen preview and offscreen 384px thermal raster source for the 58mm
/// end-of-shift Z-Report (`TAS2-45`).
///
/// Drawn in high-contrast monochrome black-on-white at `384 px` width so the
/// on-screen preview and the printed SUNMI V3 58mm slip are pixel-identical.
class ShiftZReportPreview extends StatelessWidget {
  const new({
    super.key,
    required this.storeName,
    required this.reportNo,
    required this.cashierName,
    required this.openedAtLabel,
    required this.closedAtLabel,
    required this.salesCount,
    required this.cashSalesNetPiastres,
    required this.cardSalesPiastres,
    required this.walletSalesPiastres,
    required this.creditSalesPiastres,
    required this.grossSalesPiastres,
    required this.discountsTotalPiastres,
    required this.returnsCount,
    required this.cashRefundsPiastres,
    required this.cardRefundsPiastres,
    required this.walletRefundsPiastres,
    required this.creditRefundsPiastres,
    required this.totalRefundsPiastres,
    required this.netSalesPiastres,
    required this.cashExpensesPiastres,
    required this.cashInPiastres,
    required this.cashOutPiastres,
    required this.openingCashPiastres,
    required this.expectedCashPiastres,
    required this.countedCashPiastres,
    required this.differencePiastres,
    this.storeSubtitle,
    this.closedByName,
    this.taxTotalPiastres = 0,
    this.cashInCount = 0,
    this.cashOutCount = 0,
    this.movements = const <ZReportMovementLine>[],
    this.denominations = const <ZReportDenominationLine>[],
    this.notes,
    this.isCopy = false,
    this.showLogo = true,
  });

  final String storeName;
  final String? storeSubtitle;
  final String reportNo;
  final String cashierName;
  final String? closedByName;
  final String openedAtLabel;
  final String closedAtLabel;
  final int salesCount;
  final int cashSalesNetPiastres;
  final int cardSalesPiastres;
  final int walletSalesPiastres;
  final int creditSalesPiastres;
  final int grossSalesPiastres;
  final int discountsTotalPiastres;
  final int returnsCount;
  final int cashRefundsPiastres;
  final int cardRefundsPiastres;
  final int walletRefundsPiastres;
  final int creditRefundsPiastres;
  final int totalRefundsPiastres;
  final int netSalesPiastres;
  final int taxTotalPiastres;
  final int cashExpensesPiastres;
  final int cashInPiastres;
  final int cashOutPiastres;
  final int cashInCount;
  final int cashOutCount;
  final int openingCashPiastres;
  final int expectedCashPiastres;
  final int countedCashPiastres;
  final int differencePiastres;
  final List<ZReportMovementLine> movements;
  final List<ZReportDenominationLine> denominations;
  final String? notes;
  final bool isCopy;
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

    final String varianceLabel;
    if (differencePiastres == 0) {
      varianceLabel = 'الفرق (مطابق)';
    } else if (differencePiastres < 0) {
      varianceLabel = 'الفرق (عجز)';
    } else {
      varianceLabel = 'الفرق (زيادة)';
    }

    return SizedBox(
      width: TashilSizes.receiptDots,
      child: ColoredBox(
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: Column(
            key: const Key('z_report_preview_root'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showLogo) ...[
                const ReceiptStoreEmblem(),
                const SizedBox(height: 8),
              ],
              Text(
                storeName,
                textAlign: TextAlign.center,
                style: bold.copyWith(fontSize: 24),
              ),
              if (storeSubtitle != null && storeSubtitle!.isNotEmpty)
                Text(storeSubtitle!, textAlign: TextAlign.center, style: small),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(width: 2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'تقرير نهاية الوردية (Z-Report)',
                  textAlign: TextAlign.center,
                  style: bold.copyWith(fontSize: 19),
                ),
              ),
              if (isCopy) ...[
                const SizedBox(height: 6),
                Container(
                  key: const Key('z_report_copy_banner'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(width: 2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '*** نسخة ***',
                    textAlign: TextAlign.center,
                    style: bold.copyWith(fontSize: 19),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                'رقم التقرير: ${Bidi.ltr(reportNo)}',
                textAlign: TextAlign.center,
                style: small,
              ),
              Text(
                'الكاشير: $cashierName',
                textAlign: TextAlign.center,
                style: small,
              ),
              if (closedByName != null &&
                  closedByName!.isNotEmpty &&
                  closedByName != cashierName)
                Text(
                  'قُفلت بواسطة: $closedByName',
                  textAlign: TextAlign.center,
                  style: small,
                ),
              row('الفتح', openedAtLabel, style: small),
              row('القفل', closedAtLabel, style: small),
              rule,

              // 1. Sales by payment method
              Text('المبيعات بطرق الدفع', style: sectionTitle),
              row('نقدي', Money.amount(cashSalesNetPiastres)),
              row('بطاقة', Money.amount(cardSalesPiastres)),
              row('محفظة إلكترونية', Money.amount(walletSalesPiastres)),
              row('آجل', Money.amount(creditSalesPiastres)),
              row(
                'إجمالي المبيعات ($salesCount)',
                Money.format(grossSalesPiastres),
                style: bold,
              ),
              rule,

              // 2. Discounts & returns
              Text('الخصومات والمرتجعات', style: sectionTitle),
              row('الخصومات', Money.amount(discountsTotalPiastres)),
              row(
                'المرتجعات ($returnsCount)',
                totalRefundsPiastres > 0
                    ? '-${Money.amount(totalRefundsPiastres)}'
                    : Money.amount(0),
              ),
              if (cashRefundsPiastres > 0)
                row(
                  '  مرتجع نقدي',
                  '-${Money.amount(cashRefundsPiastres)}',
                  style: small,
                ),
              if (cardRefundsPiastres > 0)
                row(
                  '  مرتجع بطاقة',
                  '-${Money.amount(cardRefundsPiastres)}',
                  style: small,
                ),
              if (walletRefundsPiastres > 0)
                row(
                  '  مرتجع محفظة',
                  '-${Money.amount(walletRefundsPiastres)}',
                  style: small,
                ),
              if (creditRefundsPiastres > 0)
                row(
                  '  مرتجع آجل',
                  '-${Money.amount(creditRefundsPiastres)}',
                  style: small,
                ),
              row('صافي المبيعات', Money.format(netSalesPiastres), style: bold),
              if (taxTotalPiastres != 0)
                row('ضريبة ق.م', Money.amount(taxTotalPiastres), style: small),
              rule,

              // 3. Expenses & manual cash drawer movements
              Text('المصروفات وحركات الدرج', style: sectionTitle),
              row(
                'المصروفات',
                cashExpensesPiastres > 0
                    ? '-${Money.amount(cashExpensesPiastres)}'
                    : Money.amount(0),
              ),
              row(
                cashInCount > 0
                    ? 'إيداعات الدرج ($cashInCount)'
                    : 'إيداعات الدرج',
                Money.amount(cashInPiastres),
              ),
              row(
                cashOutCount > 0
                    ? 'مسحوبات الدرج ($cashOutCount)'
                    : 'مسحوبات الدرج',
                cashOutPiastres > 0
                    ? '-${Money.amount(cashOutPiastres)}'
                    : Money.amount(0),
              ),
              for (final m in movements)
                row(
                  '  ${m.isCashOut ? 'سحب' : 'إيداع'}: ${m.reason}',
                  m.isCashOut
                      ? '-${Money.amount(m.amountPiastres)}'
                      : '+${Money.amount(m.amountPiastres)}',
                  style: small,
                ),
              rule,

              // 4. Drawer reconciliation
              Text('جرد الدرج والفرق', style: sectionTitle),
              row('الرصيد الافتتاحي', Money.amount(openingCashPiastres)),
              row('الكاش المتوقع', Money.format(expectedCashPiastres)),
              row('الكاش الفعلي', Money.format(countedCashPiastres)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  border: Border.all(width: 2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: row(
                  varianceLabel,
                  Money.format(differencePiastres),
                  style: bold.copyWith(fontSize: 20),
                ),
              ),
              if (denominations.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('تفصيل الفئات النقدية', style: small),
                for (final d in denominations)
                  row(
                    '  ${d.denominationPiastres ~/ 100} ج.م × ${d.count}',
                    Money.amount(d.subtotalPiastres),
                    style: small,
                  ),
              ],
              if (notes != null && notes!.trim().isNotEmpty) ...[
                rule,
                Text('ملاحظات: ${notes!.trim()}', style: small),
              ],
              rule,
              Text(
                'تسهيل ERP — تقرير نهاية الوردية',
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
