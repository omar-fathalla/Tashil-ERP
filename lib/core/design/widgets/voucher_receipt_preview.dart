import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';

/// Monochrome 58mm (`384 px`) thermal receipt preview & print layout for a
/// committed customer receipt or supplier payment voucher (`TAS2-46`).
class VoucherReceiptPreview extends StatelessWidget {
  const new({super.key, required this.document});

  static const double thermalWidthPx = 384;

  final VoucherPrintDocument document;

  @override
  Widget build(BuildContext context) {
    final v = document.voucher;
    final titleAr = v.isVoid
        ? (v.kind == VoucherKind.receipt ? 'إلغاء سند تحصيل' : 'إلغاء سند سداد')
        : (v.kind == VoucherKind.receipt
              ? 'إيصال تحصيل من عميل'
              : 'إيصال سداد لمورد');
    final partyLabelAr = v.kind == VoucherKind.receipt ? 'العميل' : 'المورد';
    final amountLabelAr = v.kind == VoucherKind.receipt
        ? 'المبلغ المحصّل'
        : 'المبلغ المسدّد';

    final timeUtc = DateTime.fromMillisecondsSinceEpoch(
      v.deviceTimeMs,
      isUtc: true,
    );
    final cairo = timeUtc.add(const Duration(hours: 2));
    final dateText =
        '${cairo.year.toString().padLeft(4, '0')}-'
        '${cairo.month.toString().padLeft(2, '0')}-'
        '${cairo.day.toString().padLeft(2, '0')} '
        '${cairo.hour.toString().padLeft(2, '0')}:'
        '${cairo.minute.toString().padLeft(2, '0')}';

    final baseStyle = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Colors.black, fontWeight: FontWeight.w500);
    final boldStyle = baseStyle?.copyWith(fontWeight: FontWeight.w700);
    final titleStyle = Theme.of(context).textTheme.titleMedium
        ?.copyWith(color: Colors.black, fontWeight: FontWeight.w700);
    final amountStyle = Theme.of(context).textTheme.headlineSmall?.copyWith(
      color: Colors.black,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const Key('voucher_receipt_preview'),
        width: thermalWidthPx,
        color: Colors.white,
        padding: const EdgeInsets.symmetric(
          horizontal: TashilSpacing.md,
          vertical: TashilSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.xs,
          children: [
            Text(
              document.storeName,
              style: titleStyle,
              textAlign: TextAlign.center,
            ),
            if (document.branchName != null &&
                document.branchName!.trim().isNotEmpty)
              Text(
                document.branchName!,
                style: baseStyle,
                textAlign: TextAlign.center,
              ),
            if (document.storePhone != null &&
                document.storePhone!.trim().isNotEmpty)
              Text(
                Bidi.ltr(document.storePhone!),
                style: baseStyle,
                textAlign: TextAlign.center,
              ),
            const Divider(color: Colors.black, thickness: 1),
            Text(
              document.isCopy ? '$titleAr (نسخة)' : titleAr,
              style: titleStyle,
              textAlign: TextAlign.center,
            ),
            const Divider(color: Colors.black, thickness: 1),
            _ThermalRow(
              label: 'رقم السند',
              value: Bidi.ltr(v.voucherNo),
              labelStyle: baseStyle,
              valueStyle: boldStyle,
            ),
            _ThermalRow(
              label: 'التاريخ',
              value: Bidi.ltr(dateText),
              labelStyle: baseStyle,
              valueStyle: baseStyle,
            ),
            _ThermalRow(
              label: partyLabelAr,
              value: v.partyName,
              labelStyle: baseStyle,
              valueStyle: boldStyle,
            ),
            _ThermalRow(
              label: 'طريقة الدفع',
              value: v.method.labelAr,
              labelStyle: baseStyle,
              valueStyle: baseStyle,
            ),
            if (v.reference != null && v.reference!.trim().isNotEmpty)
              _ThermalRow(
                label: 'المرجع',
                value: Bidi.ltr(v.reference!),
                labelStyle: baseStyle,
                valueStyle: baseStyle,
              ),
            const Divider(color: Colors.black, thickness: 1),
            Text(amountLabelAr, style: boldStyle, textAlign: TextAlign.center),
            Text(
              Bidi.ltr(Money.format(v.amount)),
              style: amountStyle,
              textAlign: TextAlign.center,
            ),
            const Divider(color: Colors.black, thickness: 1),
            _ThermalRow(
              label: 'الرصيد السابق',
              value: formatPartyBalanceSummaryAr(
                kind: v.kind.partyKind,
                balancePiastres: v.balanceBefore,
              ),
              labelStyle: baseStyle,
              valueStyle: baseStyle,
            ),
            _ThermalRow(
              label: 'الرصيد الحالي',
              value: formatPartyBalanceSummaryAr(
                kind: v.kind.partyKind,
                balancePiastres: v.balanceAfter,
              ),
              labelStyle: baseStyle,
              valueStyle: boldStyle,
            ),
            _ThermalRow(
              label: 'المسؤول',
              value: v.cashierName,
              labelStyle: baseStyle,
              valueStyle: baseStyle,
            ),
            if (v.note != null && v.note!.trim().isNotEmpty) ...[
              const Divider(color: Colors.black, thickness: 1),
              Text('ملاحظة: ${v.note!}', style: baseStyle),
            ],
            if (document.footer != null &&
                document.footer!.trim().isNotEmpty) ...[
              const Divider(color: Colors.black, thickness: 1),
              Text(
                document.footer!,
                style: baseStyle,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ThermalRow extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    required this.labelStyle,
    required this.valueStyle,
  });

  final String label;
  final String value;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label:', style: labelStyle),
        const SizedBox(width: TashilSpacing.xs),
        Expanded(
          child: Text(value, style: valueStyle, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}
