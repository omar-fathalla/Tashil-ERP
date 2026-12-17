import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/role.dart' show cairoBusinessDay;
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/party_statement_preview.dart';
import 'package:tashil_erp/features/credit/domain/account_statement_models.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/party_picker_sheet.dart';

/// Which tab is active in [AccountStatementScreen].
enum CreditReportTab { aging, statement }

/// Quick date range presets for a party statement.
enum _StatementRangePreset { last30Days, thisMonth, last90Days, all }

/// Account statement & debt aging screen (`TAS2-47`, `docs/plan/steps/13-credit.md`).
///
/// Optimized for SUNMI V3 (`360×780` dp portrait, RTL, Material 3):
/// - **Aging tab (`أعمار الديون`)**: total receivable (`إجمالي المستحق لنا`),
///   total payable (`إجمالي المستحق علينا`), 4-bucket breakdown
///   (`0–30`, `31–60`, `61–90`, `+90` days), filter chips, and per-party list.
/// - **Statement tab (`كشف حساب`)**: customer/supplier selector, date range
///   selection, opening balance, chronological debit/credit/running balance,
///   and 58mm thermal statement preview & printing.
/// - Defense-in-depth RBAC gate on [canViewCreditStatementsProvider].
class AccountStatementScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.initialTab,
    this.initialPartyKind = PartyKind.customer,
    this.initialPartyId,
    this.initialPartyName,
    this.asOfBusinessDayOverride,
  });

  final CreditReportTab? initialTab;
  final PartyKind initialPartyKind;
  final String? initialPartyId;
  final String? initialPartyName;

  /// Optional fixed `yyyyMMdd` date for deterministic tests & goldens.
  final String? asOfBusinessDayOverride;

  @override
  ConsumerState<AccountStatementScreen> createState() =>
      _AccountStatementScreenState();
}

class _AccountStatementScreenState
    extends ConsumerState<AccountStatementScreen> {
  late CreditReportTab _tab;
  late PartyKind _agingKind;
  AgingBucketFilter _bucketFilter = AgingBucketFilter.all;

  late PartyKind _statementKind;
  String? _partyId;
  String? _partyName;
  late String _todayDay;
  late String _fromDay;
  late String _toDay;
  _StatementRangePreset _preset = _StatementRangePreset.last30Days;

  bool _printing = false;
  String? _printBannerAr;
  bool _printSucceeded = false;

  @override
  void initState() {
    super.initState();
    _todayDay =
        widget.asOfBusinessDayOverride ??
        cairoBusinessDay(DateTime.now().toUtc());
    _toDay = _todayDay;
    _fromDay = shiftBusinessDay(_todayDay, -30);

    _statementKind = widget.initialPartyKind;
    _agingKind = widget.initialPartyKind;
    _partyId = widget.initialPartyId;
    _partyName = widget.initialPartyName;
    _tab =
        widget.initialTab ??
        (widget.initialPartyId != null
            ? CreditReportTab.statement
            : CreditReportTab.aging);
  }

  void _applyPreset(_StatementRangePreset preset) {
    final todayDate = parseBusinessDayUtc(_todayDay) ?? DateTime.now().toUtc();
    final String nextFrom;
    switch (preset) {
      case _StatementRangePreset.last30Days:
        nextFrom = shiftBusinessDay(_todayDay, -30);
      case _StatementRangePreset.thisMonth:
        nextFrom = formatBusinessDayCompact(
          DateTime.utc(todayDate.year, todayDate.month),
        );
      case _StatementRangePreset.last90Days:
        nextFrom = shiftBusinessDay(_todayDay, -90);
      case _StatementRangePreset.all:
        nextFrom = '20200101';
    }
    setState(() {
      _preset = preset;
      _fromDay = nextFrom;
      _toDay = _todayDay;
      _printBannerAr = null;
    });
  }

  Future<void> _pickCustomDateRange() async {
    final initialStart =
        parseBusinessDayUtc(_fromDay) ??
        DateTime.now().toUtc().subtract(const Duration(days: 30));
    final initialEnd = parseBusinessDayUtc(_toDay) ?? DateTime.now().toUtc();
    final todayDate = parseBusinessDayUtc(_todayDay) ?? DateTime.now().toUtc();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.utc(2020),
      lastDate: todayDate.add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(
        start: initialStart.isAfter(initialEnd) ? initialEnd : initialStart,
        end: initialEnd,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _fromDay = formatBusinessDayCompact(picked.start);
      _toDay = formatBusinessDayCompact(picked.end);
      _printBannerAr = null;
    });
  }

  Future<void> _pickParty() async {
    if (_statementKind == PartyKind.customer) {
      final picked = await PartyPickerSheet.pickCustomer(
        context,
        selectedId: _partyId,
      );
      if (!mounted || picked == null || picked.isCashCustomer) return;
      setState(() {
        _partyId = picked.id;
        _partyName = picked.name;
        _printBannerAr = null;
      });
    } else {
      final picked = await PartyPickerSheet.pickSupplier(
        context,
        selectedId: _partyId,
      );
      if (!mounted || picked == null) return;
      setState(() {
        _partyId = picked.id;
        _partyName = picked.name;
        _printBannerAr = null;
      });
    }
  }

  void _openPartyStatement(PartyAgingItem item) {
    setState(() {
      _statementKind = item.partyKind;
      _partyId = item.partyId;
      _partyName = item.partyName;
      _tab = CreditReportTab.statement;
      _printBannerAr = null;
    });
  }

  Future<void> _printStatement(PartyAccountStatement statement) async {
    if (_printing) return;
    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    setState(() {
      _printing = true;
      _printBannerAr = null;
    });
    final res = await ref
        .read(partyStatementPrinterServiceProvider)
        .printStatement(statement, branchId: branchId);
    if (!mounted) return;
    setState(() {
      _printing = false;
      _printSucceeded = res.succeeded;
      _printBannerAr = res.succeeded
          ? 'تمت طباعة كشف الحساب بنجاح.'
          : 'تعذّرت الطباعة: ${res.errorMessageAr ?? 'خطأ بالطابعة'}';
    });
  }

  Future<void> _previewStatement(PartyAccountStatement statement) async {
    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    final doc = await ref
        .read(partyStatementPrinterServiceProvider)
        .buildDocument(statement, branchId: branchId);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TashilSpacing.md,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(sheetCtx).colorScheme.outlineVariant,
                        ),
                      ),
                      child: PartyStatementPreview(document: doc),
                    ),
                  ),
                ),
              ),
              Row(
                spacing: TashilSpacing.sm,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                      child: const Text(
                        'إغلاق',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('statement_preview_print_button'),
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        unawaited(_printStatement(statement));
                      },
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text(
                        'طباعة',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewCreditStatementsProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('كشف الحساب والديون')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية عرض كشوف الحسابات وأعمار الديون.',
              key: const Key('credit_statements_forbidden_message'),
              style: text.titleMedium?.copyWith(color: scheme.error),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      key: const Key('account_statement_screen'),
      appBar: AppBar(title: const Text('كشف الحساب والديون')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TashilSpacing.page,
                TashilSpacing.sm,
                TashilSpacing.page,
                TashilSpacing.sm,
              ),
              child: ButtonGroup<CreditReportTab>(
                key: const Key('credit_report_tab_selector'),
                variant: ButtonGroupVariant.connected,
                expand: true,
                selected: <CreditReportTab>{_tab},
                onSelectionChanged: (next) {
                  if (next.isNotEmpty) {
                    setState(() {
                      _tab = next.first;
                      _printBannerAr = null;
                    });
                  }
                },
                items: const <ButtonGroupItem<CreditReportTab>>[
                  ButtonGroupItem(
                    value: CreditReportTab.aging,
                    label: 'أعمار الديون',
                  ),
                  ButtonGroupItem(
                    value: CreditReportTab.statement,
                    label: 'كشف حساب',
                  ),
                ],
              ),
            ),
            Expanded(
              child: _tab == CreditReportTab.aging
                  ? _buildAgingTab(context)
                  : _buildStatementTab(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAgingTab(BuildContext context) {
    final reportAsync = ref.watch(debtAgingReportProvider(_todayDay));
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    return reportAsync.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (err, _) {
        debugPrint('AccountStatementScreen aging load error: $err');
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'تعذّر تحميل بيانات أعمار الديون. حاول مرة أخرى.',
              key: const Key('aging_error_message'),
              style: text.bodyMedium?.copyWith(color: scheme.error),
              textAlign: TextAlign.center,
            ),
          ),
        );
      },
      data: (report) {
        final items = _agingKind == PartyKind.customer
            ? report.customerItems
            : report.supplierItems;
        final totals = _agingKind == PartyKind.customer
            ? report.customerTotals
            : report.supplierTotals;
        final filteredItems = _bucketFilter == AgingBucketFilter.all
            ? items
            : items
                  .where((i) => i.buckets.amountForFilter(_bucketFilter) > 0)
                  .toList(growable: false);

        return ListView(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            0,
            TashilSpacing.page,
            TashilSpacing.xl,
          ),
          children: [
            // Total Receivable vs Total Payable KPI summary (`TAS2-47` AC #3)
            Row(
              spacing: TashilSpacing.sm,
              children: [
                Expanded(
                  child: Card(
                    key: const Key('aging_total_receivable_card'),
                    margin: EdgeInsets.zero,
                    color: sem.successContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: TashilSpacing.xs,
                        children: [
                          Text(
                            'إجمالي المستحق لنا',
                            style: text.labelMedium?.copyWith(
                              color: sem.onSuccessContainer,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            Bidi.ltr(
                              Money.format(report.totalReceivablePiastres),
                            ),
                            key: const Key('aging_total_receivable_value'),
                            style: text.titleMedium?.copyWith(
                              color: sem.onSuccessContainer,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            '${report.customerItems.length} عملاء',
                            style: text.bodySmall?.copyWith(
                              color: sem.onSuccessContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Card(
                    key: const Key('aging_total_payable_card'),
                    margin: EdgeInsets.zero,
                    color: sem.warningContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: TashilSpacing.xs,
                        children: [
                          Text(
                            'إجمالي المستحق علينا',
                            style: text.labelMedium?.copyWith(
                              color: sem.onWarningContainer,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            Bidi.ltr(Money.format(report.totalPayablePiastres)),
                            key: const Key('aging_total_payable_value'),
                            style: text.titleMedium?.copyWith(
                              color: sem.onWarningContainer,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            '${report.supplierItems.length} موردين',
                            style: text.bodySmall?.copyWith(
                              color: sem.onWarningContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.md),

            // Customers / Suppliers aging switch
            ButtonGroup<PartyKind>(
              key: const Key('aging_party_kind_selector'),
              variant: ButtonGroupVariant.connected,
              expand: true,
              selected: <PartyKind>{_agingKind},
              onSelectionChanged: (next) {
                if (next.isNotEmpty) {
                  setState(() {
                    _agingKind = next.first;
                    _bucketFilter = AgingBucketFilter.all;
                  });
                }
              },
              items: const <ButtonGroupItem<PartyKind>>[
                ButtonGroupItem(value: PartyKind.customer, label: 'العملاء'),
                ButtonGroupItem(value: PartyKind.supplier, label: 'الموردون'),
              ],
            ),
            const SizedBox(height: TashilSpacing.md),

            // 4-bucket aging totals (`0-30`, `31-60`, `61-90`, `90+`)
            Card(
              key: const Key('aging_buckets_summary_card'),
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.xs,
                  children: [
                    Text(() {
                      final day = formatBusinessDayDisplay(
                        report.asOfBusinessDay,
                      );
                      return 'توزيع المديونيات حسب العمر '
                          '(حتى ${Bidi.ltr(day)})';
                    }(), style: text.titleSmall),
                    Row(
                      spacing: TashilSpacing.xs,
                      children: [
                        Expanded(
                          child: _BucketMetricTile(
                            key: const Key('aging_bucket_0_30'),
                            label: '0–30 يوم',
                            amount: totals.days0to30,
                          ),
                        ),
                        Expanded(
                          child: _BucketMetricTile(
                            key: const Key('aging_bucket_31_60'),
                            label: '31–60 يوم',
                            amount: totals.days31to60,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      spacing: TashilSpacing.xs,
                      children: [
                        Expanded(
                          child: _BucketMetricTile(
                            key: const Key('aging_bucket_61_90'),
                            label: '61–90 يوم',
                            amount: totals.days61to90,
                            emphasize: totals.days61to90 > 0,
                          ),
                        ),
                        Expanded(
                          child: _BucketMetricTile(
                            key: const Key('aging_bucket_over_90'),
                            label: '+90 يوم',
                            amount: totals.over90,
                            emphasize: totals.over90 > 0,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),

            // Bucket filter chips
            Wrap(
              spacing: TashilSpacing.xs,
              runSpacing: TashilSpacing.xs,
              children: [
                for (final filter in AgingBucketFilter.values)
                  ChoiceChip(
                    key: Key('aging_filter_${filter.name}'),
                    label: Text(filter.labelAr),
                    selected: _bucketFilter == filter,
                    onSelected: (_) => setState(() => _bucketFilter = filter),
                  ),
              ],
            ),
            const SizedBox(height: TashilSpacing.sm),

            if (filteredItems.isEmpty)
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Text(
                    _agingKind == PartyKind.customer
                        ? 'لا توجد مديونيات مستحقة على العملاء في هذا التصنيف.'
                        : 'لا توجد مستحقات للموردين في هذا التصنيف.',
                    key: const Key('aging_empty_list'),
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              for (final item in filteredItems) ...[
                Card(
                  key: Key('aging_party_card_${item.partyId}'),
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                    onTap: () => _openPartyStatement(item),
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: TashilSpacing.xs,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.partyName,
                                  style: text.titleMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                Bidi.ltr(Money.format(item.outstandingDebt)),
                                style: text.titleSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'أقدم دين غير مسدد: ${item.oldestUnpaidDays} يوم · '
                            'اضغط لعرض كشف الحساب',
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (item.unclassifiedPiastres > 0)
                            Text(
                              () {
                                final amt = Bidi.ltr(
                                  Money.format(item.unclassifiedPiastres),
                                );
                                return 'يشمل رصيد غير مصنّف: $amt';
                              }(),
                              key: Key('aging_unclassified_${item.partyId}'),
                              style: text.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          Wrap(
                            spacing: TashilSpacing.sm,
                            runSpacing: TashilSpacing.xs,
                            children: [
                              if (item.buckets.days0to30 > 0)
                                Text(() {
                                  final v = Bidi.ltr(
                                    Money.format(item.buckets.days0to30),
                                  );
                                  return '0–30: $v';
                                }(), style: text.labelSmall),
                              if (item.buckets.days31to60 > 0)
                                Text(() {
                                  final v = Bidi.ltr(
                                    Money.format(item.buckets.days31to60),
                                  );
                                  return '31–60: $v';
                                }(), style: text.labelSmall),
                              if (item.buckets.days61to90 > 0)
                                Text(
                                  () {
                                    final v = Bidi.ltr(
                                      Money.format(item.buckets.days61to90),
                                    );
                                    return '61–90: $v';
                                  }(),
                                  style: text.labelSmall?.copyWith(
                                    color: scheme.error,
                                  ),
                                ),
                              if (item.buckets.over90 > 0)
                                Text(
                                  () {
                                    final v = Bidi.ltr(
                                      Money.format(item.buckets.over90),
                                    );
                                    return '+90: $v';
                                  }(),
                                  style: text.labelSmall?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: TashilSpacing.xs),
              ],
          ],
        );
      },
    );
  }

  Widget _buildStatementTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    final statementAsync = _partyId == null
        ? null
        : ref.watch(
            partyAccountStatementProvider((
              kind: _statementKind,
              partyId: _partyId!,
              fromBusinessDay: _fromDay,
              toBusinessDay: _toDay,
            )),
          );

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TashilSpacing.page,
        0,
        TashilSpacing.page,
        TashilSpacing.xl,
      ),
      children: [
        // Party kind & party selector card
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.sm,
              children: [
                ButtonGroup<PartyKind>(
                  key: const Key('statement_party_kind_selector'),
                  variant: ButtonGroupVariant.connected,
                  expand: true,
                  selected: <PartyKind>{_statementKind},
                  onSelectionChanged: (next) {
                    if (next.isNotEmpty && next.first != _statementKind) {
                      setState(() {
                        _statementKind = next.first;
                        _partyId = null;
                        _partyName = null;
                        _printBannerAr = null;
                      });
                    }
                  },
                  items: const <ButtonGroupItem<PartyKind>>[
                    ButtonGroupItem(value: PartyKind.customer, label: 'عميل'),
                    ButtonGroupItem(value: PartyKind.supplier, label: 'مورد'),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      _statementKind == PartyKind.customer
                          ? Icons.person_outline
                          : Icons.local_shipping_outlined,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: TashilSpacing.xs),
                    Expanded(
                      child: Text(
                        _partyName ??
                            (_statementKind == PartyKind.customer
                                ? 'اختر عميلاً لعرض كشف حسابه'
                                : 'اختر مورداً لعرض كشف حسابه'),
                        key: const Key('statement_selected_party_name'),
                        style: text.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    FilledButton.tonal(
                      key: const Key('statement_pick_party_button'),
                      onPressed: _pickParty,
                      child: Text(
                        _statementKind == PartyKind.customer
                            ? 'اختيار عميل'
                            : 'اختيار مورد',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                // Date range presets + custom range picker
                Wrap(
                  spacing: TashilSpacing.xs,
                  runSpacing: TashilSpacing.xs,
                  children: [
                    ChoiceChip(
                      key: const Key('statement_preset_30'),
                      label: const Text('30 يوم'),
                      selected: _preset == _StatementRangePreset.last30Days,
                      onSelected: (_) =>
                          _applyPreset(_StatementRangePreset.last30Days),
                    ),
                    ChoiceChip(
                      key: const Key('statement_preset_month'),
                      label: const Text('هذا الشهر'),
                      selected: _preset == _StatementRangePreset.thisMonth,
                      onSelected: (_) =>
                          _applyPreset(_StatementRangePreset.thisMonth),
                    ),
                    ChoiceChip(
                      key: const Key('statement_preset_90'),
                      label: const Text('90 يوم'),
                      selected: _preset == _StatementRangePreset.last90Days,
                      onSelected: (_) =>
                          _applyPreset(_StatementRangePreset.last90Days),
                    ),
                    ChoiceChip(
                      key: const Key('statement_preset_all'),
                      label: const Text('الكل'),
                      selected: _preset == _StatementRangePreset.all,
                      onSelected: (_) =>
                          _applyPreset(_StatementRangePreset.all),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الفترة: '
                        '${Bidi.ltr(formatBusinessDayDisplay(_fromDay))} إلى '
                        '${Bidi.ltr(formatBusinessDayDisplay(_toDay))}',
                        key: const Key('statement_date_range_text'),
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    OutlinedButton(
                      key: const Key('statement_change_range_button'),
                      onPressed: _pickCustomDateRange,
                      child: const Text(
                        'تغيير الفترة',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: TashilSpacing.md),

        if (statementAsync == null)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.lg),
              child: Text(
                'اختر عميلاً أو مورداً لاستعراض كشف الحساب المفصل وطباعته.',
                key: const Key('statement_no_party_hint'),
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          statementAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(TashilSpacing.lg),
              child: Center(child: DelayedLoadingIndicator()),
            ),
            error: (err, _) {
              debugPrint('AccountStatementScreen statement load error: $err');
              return Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Text(
                    'تعذّر تحميل كشف الحساب. حاول مرة أخرى.',
                    key: const Key('statement_error_message'),
                    style: text.bodyMedium?.copyWith(color: scheme.error),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            },
            data: (statement) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.sm,
              children: [
                if (statement.isHistoryIncomplete)
                  Container(
                    key: const Key('statement_incomplete_history_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: sem.warningContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.small),
                    ),
                    child: Text(
                      'سجل الحركات السحابي غير مكتمل لهذه الفترة؛ قد لا يكون '
                      'رصيد أول المدة دقيقاً. اختر فترة أقصر لعرض جميع الحركات '
                      'بدقة.',
                      style: text.bodySmall?.copyWith(
                        color: sem.onWarningContainer,
                      ),
                    ),
                  ),
                if (statement.isBranchScoped)
                  Container(
                    key: const Key('statement_branch_scope_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(TashilRadius.small),
                    ),
                    child: Text(
                      () {
                        final companyBal = formatPartyBalanceSummaryAr(
                          kind: statement.partyKind,
                          balancePiastres: statement.currentEffectiveBalance,
                        );
                        return 'كشف حركات الفرع فقط · '
                            'الرصيد الإجمالي بالشركة: $companyBal';
                      }(),
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                // Summary metrics card
                Card(
                  key: const Key('statement_summary_card'),
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: TashilSpacing.xs,
                      children: [
                        _SummaryLine(
                          label: 'رصيد أول المدة',
                          value: formatPartyBalanceSummaryAr(
                            kind: statement.partyKind,
                            balancePiastres: statement.openingBalance,
                          ),
                          valueKey: const Key('statement_opening_balance'),
                        ),
                        _SummaryLine(
                          label: 'إجمالي المدين',
                          value: Bidi.ltr(Money.format(statement.totalDebit)),
                          valueKey: const Key('statement_total_debit'),
                        ),
                        _SummaryLine(
                          label: 'إجمالي الدائن',
                          value: Bidi.ltr(Money.format(statement.totalCredit)),
                          valueKey: const Key('statement_total_credit'),
                        ),
                        const Divider(),
                        _SummaryLine(
                          label: 'رصيد آخر المدة',
                          value: formatPartyBalanceSummaryAr(
                            kind: statement.partyKind,
                            balancePiastres: statement.closingBalance,
                          ),
                          valueKey: const Key('statement_closing_balance'),
                          emphasize: true,
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Row(
                          spacing: TashilSpacing.sm,
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const Key('statement_preview_button'),
                                onPressed: () =>
                                    unawaited(_previewStatement(statement)),
                                icon: const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 18,
                                ),
                                label: const Text(
                                  'معاينة',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            Expanded(
                              child: FilledButton.icon(
                                key: const Key('statement_print_button'),
                                onPressed: _printing
                                    ? null
                                    : () =>
                                          unawaited(_printStatement(statement)),
                                icon: _printing
                                    ? const LoadingIndicator(size: 24)
                                    : const Icon(
                                        Icons.print_outlined,
                                        size: 18,
                                      ),
                                label: const Text(
                                  'طباعة',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                if (_printBannerAr != null)
                  Container(
                    key: const Key('statement_print_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: _printSucceeded
                          ? sem.successContainer
                          : sem.warningContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.small),
                    ),
                    child: Text(
                      _printBannerAr!,
                      style: text.bodyMedium?.copyWith(
                        color: _printSucceeded
                            ? sem.onSuccessContainer
                            : sem.onWarningContainer,
                      ),
                    ),
                  ),

                Text(
                  'حركات الفترة (${statement.rows.length})',
                  style: text.titleSmall,
                ),
                if (statement.rows.isEmpty)
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Text(
                        'لا توجد حركات مسجلة في هذه الفترة.',
                        key: const Key('statement_empty_rows'),
                        style: text.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  for (final row in statement.rows)
                    Card(
                      key: Key('statement_row_${row.entry.entryId}'),
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: TashilSpacing.xs,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    row.entry.descriptionAr,
                                    style: text.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  Bidi.ltr(
                                    formatBusinessDayDisplay(
                                      row.entry.businessDay,
                                    ),
                                  ),
                                  style: text.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    Bidi.ltr(row.entry.referenceNo),
                                    style: text.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  () {
                                    final amt = row.entry.debit > 0
                                        ? row.entry.debit
                                        : row.entry.credit;
                                    final prefix = row.entry.debit > 0
                                        ? 'مدين'
                                        : 'دائن';
                                    final fmt = Bidi.ltr(Money.format(amt));
                                    return '$prefix $fmt';
                                  }(),
                                  style: text.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              () {
                                final bal = formatPartyBalanceSummaryAr(
                                  kind: statement.partyKind,
                                  balancePiastres: row.runningBalance,
                                );
                                return 'الرصيد بعد الحركة: $bal';
                              }(),
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BucketMetricTile extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.amount,
    this.emphasize = false,
  });

  final String label;
  final int amount;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(TashilSpacing.sm),
      decoration: BoxDecoration(
        color: emphasize
            ? scheme.errorContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(TashilRadius.small),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TashilSpacing.xs,
        children: [
          Text(
            label,
            style: text.labelSmall?.copyWith(
              color: emphasize
                  ? scheme.onErrorContainer
                  : scheme.onSurfaceVariant,
            ),
          ),
          Text(
            Bidi.ltr(Money.format(amount)),
            style: text.titleSmall?.copyWith(
              color: emphasize ? scheme.onErrorContainer : scheme.onSurface,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    this.valueKey,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final Key? valueKey;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: emphasize
                ? text.titleSmall?.copyWith(fontWeight: FontWeight.w700)
                : text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        Text(
          value,
          key: valueKey,
          style:
              (emphasize
                      ? text.titleMedium?.copyWith(fontWeight: FontWeight.w700)
                      : text.titleSmall)
                  ?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
        ),
      ],
    );
  }
}
