import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';

/// Summary snapshot shown in [ReceivingReviewDialog] before committing an
/// immutable receiving invoice (`TAS2-19`).
@immutable
class ReceivingReviewSummary {
  const new({
    required this.supplierName,
    required this.paymentMethod,
    required this.lineCount,
    required this.totalBaseQuantityMilli,
    required this.subTotal,
    required this.discount,
    required this.tax,
    required this.total,
    required this.pricesIncludeVat,
    this.supplierInvoiceNo,
  });

  final String supplierName;
  final String? supplierInvoiceNo;
  final PurchasePaymentMethod paymentMethod;
  final int lineCount;
  final int totalBaseQuantityMilli;
  final int subTotal;
  final int discount;
  final int tax;
  final int total;
  final bool pricesIncludeVat;
}

/// M3 RTL totals review dialog shown before committing a receiving invoice
/// (`TAS2-19` AC: "مراجعة الإجمالي قبل الحفظ").
class ReceivingReviewDialog extends StatelessWidget {
  const new({super.key, required this.summary});

  final ReceivingReviewSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('receiving_review_dialog'),
      icon: Icon(Icons.fact_check_outlined, color: scheme.primary),
      title: const Text('مراجعة فاتورة الاستلام'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ReviewRow(label: 'المورد', value: summary.supplierName),
            if (summary.supplierInvoiceNo != null &&
                summary.supplierInvoiceNo!.isNotEmpty)
              _ReviewRow(
                label: 'فاتورة المورد',
                value: Bidi.ltr(summary.supplierInvoiceNo!),
              ),
            _ReviewRow(
              label: 'طريقة الدفع',
              value: summary.paymentMethod == PurchasePaymentMethod.credit
                  ? 'آجل'
                  : 'نقدي',
            ),
            _ReviewRow(label: 'عدد الأصناف', value: '${summary.lineCount}'),
            _ReviewRow(
              label: 'إجمالي الوحدات',
              value: Money.qty(summary.totalBaseQuantityMilli),
            ),
            const Divider(height: TashilSpacing.lg),
            _ReviewRow(
              label: 'الإجمالي قبل الخصم',
              value: Money.format(summary.subTotal),
            ),
            if (summary.discount > 0)
              _ReviewRow(
                label: 'الخصم',
                value: '-${Money.format(summary.discount)}',
                valueColor: scheme.error,
              ),
            if (summary.tax > 0)
              _ReviewRow(
                label: summary.pricesIncludeVat
                    ? 'ضريبة (شاملة)'
                    : 'الضريبة (مضافة)',
                value: Money.format(summary.tax),
              ),
            const SizedBox(height: TashilSpacing.sm),
            Container(
              padding: const EdgeInsets.all(TashilSpacing.sm),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'الصافي النهائي',
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        Money.format(summary.total),
                        key: const Key('receiving_review_total_value'),
                        style: textTheme.titleLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            Text(
              'بعد التأكيد تُحفظ الفاتورة بشكل نهائي وتُضاف الكميات للمخزون.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('receiving_review_cancel_button'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(
            'إلغاء',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          key: const Key('receiving_review_confirm_button'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(
            'تأكيد',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const new({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TashilSpacing.xs / 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: TashilSpacing.sm),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: textTheme.bodyMedium?.copyWith(
                color: valueColor ?? scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows [ReceivingReviewDialog] and returns `true` only when confirmed.
Future<bool> showReceivingReviewDialog(
  BuildContext context, {
  required ReceivingReviewSummary summary,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ReceivingReviewDialog(summary: summary),
  );
  return result ?? false;
}
