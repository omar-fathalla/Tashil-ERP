import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/credit/domain/account_statement_models.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Renderable 58mm thermal account statement payload (`TAS2-47`).
@immutable
class PartyStatementPrintDocument {
  const new({
    required this.statement,
    required this.storeName,
    required this.printedAtMs,
    this.branchName,
    this.storePhone,
    this.footer,
  });

  final PartyAccountStatement statement;
  final String storeName;
  final String? branchName;
  final String? storePhone;
  final String? footer;
  final int printedAtMs;
}

/// Monochrome 58mm (`384 px`) thermal statement of account preview & print
/// layout for any customer or supplier (`TAS2-47`, `docs/plan/steps/13-credit.md`).
class PartyStatementPreview extends StatelessWidget {
  const new({super.key, required this.document});

  static const double thermalWidthPx = 384;

  final PartyStatementPrintDocument document;

  @override
  Widget build(BuildContext context) {
    final s = document.statement;
    final titleAr = s.partyKind == PartyKind.customer
        ? 'كشف حساب عميل'
        : 'كشف حساب مورد';
    final partyLabelAr = s.partyKind == PartyKind.customer
        ? 'العميل'
        : 'المورد';

    final printedUtc = DateTime.fromMillisecondsSinceEpoch(
      document.printedAtMs,
      isUtc: true,
    );
    final cairo = printedUtc.add(const Duration(hours: 2));
    final printedText =
        '${cairo.year.toString().padLeft(4, '0')}-'
        '${cairo.month.toString().padLeft(2, '0')}-'
        '${cairo.day.toString().padLeft(2, '0')} '
        '${cairo.hour.toString().padLeft(2, '0')}:'
        '${cairo.minute.toString().padLeft(2, '0')}';

    final baseStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Colors.black, fontWeight: FontWeight.w500);
    final boldStyle = baseStyle?.copyWith(fontWeight: FontWeight.w700);
    final titleStyle = Theme.of(context).textTheme.titleMedium
        ?.copyWith(color: Colors.black, fontWeight: FontWeight.w700);
    final tabularBold = boldStyle?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const Key('party_statement_preview'),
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
              s.isBranchScoped ? '$titleAr (حركات الفرع)' : titleAr,
              style: titleStyle,
              textAlign: TextAlign.center,
            ),
            const Divider(color: Colors.black, thickness: 1),
            _StatementThermalRow(
              label: partyLabelAr,
              value: s.partyName,
              labelStyle: baseStyle,
              valueStyle: boldStyle,
            ),
            if (s.partyPhone.trim().isNotEmpty)
              _StatementThermalRow(
                label: 'الهاتف',
                value: Bidi.ltr(s.partyPhone),
                labelStyle: baseStyle,
                valueStyle: baseStyle,
              ),
            _StatementThermalRow(
              label: 'الفترة',
              value:
                  '${Bidi.ltr(formatBusinessDayDisplay(s.fromBusinessDay))} '
                  'إلى '
                  '${Bidi.ltr(formatBusinessDayDisplay(s.toBusinessDay))}',
              labelStyle: baseStyle,
              valueStyle: baseStyle,
            ),
            _StatementThermalRow(
              label: 'تاريخ الطباعة',
              value: Bidi.ltr(printedText),
              labelStyle: baseStyle,
              valueStyle: baseStyle,
            ),
            const Divider(color: Colors.black, thickness: 1),
            _StatementThermalRow(
              label: 'رصيد أول المدة',
              value: formatPartyBalanceSummaryAr(
                kind: s.partyKind,
                balancePiastres: s.openingBalance,
              ),
              labelStyle: boldStyle,
              valueStyle: tabularBold,
            ),
            const Divider(color: Colors.black, thickness: 1),
            if (s.rows.isEmpty)
              Text(
                'لا توجد حركات خلال هذه الفترة.',
                style: baseStyle,
                textAlign: TextAlign.center,
              )
            else
              for (final row in s.rows) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.entry.descriptionAr,
                        style: boldStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      Bidi.ltr(formatBusinessDayDisplay(row.entry.businessDay)),
                      style: baseStyle,
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        Bidi.ltr(row.entry.referenceNo),
                        style: baseStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      row.entry.debit > 0
                          ? 'مدين ${Bidi.ltr(Money.format(row.entry.debit))}'
                          : 'دائن ${Bidi.ltr(Money.format(row.entry.credit))}',
                      style: tabularBold,
                    ),
                  ],
                ),
                _StatementThermalRow(
                  label: 'الرصيد بعد الحركة',
                  value: formatPartyBalanceSummaryAr(
                    kind: s.partyKind,
                    balancePiastres: row.runningBalance,
                  ),
                  labelStyle: baseStyle,
                  valueStyle: baseStyle,
                ),
                const Divider(color: Colors.black, thickness: 0.5),
              ],
            _StatementThermalRow(
              label: 'إجمالي المدين',
              value: Bidi.ltr(Money.format(s.totalDebit)),
              labelStyle: baseStyle,
              valueStyle: tabularBold,
            ),
            _StatementThermalRow(
              label: 'إجمالي الدائن',
              value: Bidi.ltr(Money.format(s.totalCredit)),
              labelStyle: baseStyle,
              valueStyle: tabularBold,
            ),
            const Divider(color: Colors.black, thickness: 1),
            _StatementThermalRow(
              label: 'رصيد آخر المدة',
              value: formatPartyBalanceSummaryAr(
                kind: s.partyKind,
                balancePiastres: s.closingBalance,
              ),
              labelStyle: titleStyle,
              valueStyle: titleStyle,
            ),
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

class _StatementThermalRow extends StatelessWidget {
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
