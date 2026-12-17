import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/credit/presentation/account_statement_screen.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/credit/presentation/vouchers_screen.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/parties_provider.dart';
import 'package:tashil_erp/features/parties/presentation/party_form_screen.dart';

/// Customers & Suppliers directory screen (`core-schema §4`,
/// `docs/plan/steps/08-customers-suppliers.md`, `TAS2-29`).
///
/// Works 100% offline for search and new-customer creation (`customer_create`
/// outbox), displays cached `party_balances` (read-only), and enforces online
/// gating for edits and supplier management.
class PartiesScreen extends ConsumerStatefulWidget {
  const new({super.key, this.initialKind = PartyKind.customer});

  final PartyKind initialKind;

  @override
  ConsumerState<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends ConsumerState<PartiesScreen> {
  final _searchController = TextEditingController();
  late PartyKind _kind;
  String _query = '';
  bool _showInactive = false;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openForm({
    CustomerView? existingCustomer,
    SupplierView? existingSupplier,
  }) async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => PartyFormScreen(
          kind: _kind,
          existingCustomer: existingCustomer,
          existingSupplier: existingSupplier,
        ),
      ),
    );
    if (!mounted || result == null) return;

    if (result is SavedCustomerResult) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.queuedOffline
                ? 'تم حفظ العميل محلياً وجارٍ مزامنته عند عودة الاتصال.'
                : 'تم حفظ بيانات العميل بنجاح.',
          ),
        ),
      );
    } else if (result is SavedSupplierResult) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ بيانات المورد بنجاح.')),
      );
    }
  }

  Future<void> _showCustomerDetails(
    CustomerView customer, {
    required bool canEdit,
    required bool isOnline,
  }) async {
    final canCollect = ref.read(canCollectCreditProvider);
    final canViewStatements = ref.read(canViewCreditStatementsProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            0,
            TashilSpacing.page,
            TashilSpacing.xl,
          ),
          child: SingleChildScrollView(
            key: const Key('customer_details_sheet'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(customer.name, style: textTheme.titleLarge),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  customer.isCashCustomer
                      ? 'العميل النقدي الافتراضي (لا يمكن حذفه أو تعطيله)'
                      : (customer.phone.isEmpty
                            ? 'بدون رقم هاتف'
                            : Bidi.ltr(customer.phone)),
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TashilSpacing.md),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DetailRow(
                          label: 'الرصيد الحالي',
                          trailing: Text(
                            formatPartyBalanceSummaryAr(
                              kind: PartyKind.customer,
                              balancePiastres: customer.balancePiastres,
                            ),
                            key: const Key('customer_details_balance'),
                            style: textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        _DetailRow(
                          label: 'حد الآجل',
                          trailing: customer.creditLimit == 0
                              ? Text('نقدي فقط', style: textTheme.titleSmall)
                              : MoneyText(
                                  customer.creditLimit,
                                  style: textTheme.titleSmall,
                                ),
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        _DetailRow(
                          label: 'نوع المستلم (ETA)',
                          trailing: Text(
                            customer.buyerType.labelAr,
                            style: textTheme.titleSmall,
                          ),
                        ),
                        if (customer.taxId != null) ...[
                          const SizedBox(height: TashilSpacing.xs),
                          _DetailRow(
                            label: 'الرقم الضريبي',
                            trailing: Text(Bidi.ltr(customer.taxId!)),
                          ),
                        ],
                        if (customer.nationalId != null) ...[
                          const SizedBox(height: TashilSpacing.xs),
                          _DetailRow(
                            label: 'الرقم القومي',
                            trailing: Text(Bidi.ltr(customer.nationalId!)),
                          ),
                        ],
                        if (customer.address != null &&
                            !customer.address!.isEmpty) ...[
                          const SizedBox(height: TashilSpacing.xs),
                          Text(
                            'العنوان: ${customer.address!.formattedAr()}',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (canCollect && !customer.isCashCustomer) ...[
                  const SizedBox(height: TashilSpacing.md),
                  FilledButton.icon(
                    key: const Key('party_details_collect_button'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => VouchersScreen(
                            initialPartyId: customer.id,
                            initialPartyName: customer.name,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text(
                      'تحصيل',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                if (canViewStatements && !customer.isCashCustomer) ...[
                  const SizedBox(height: TashilSpacing.sm),
                  OutlinedButton.icon(
                    key: const Key('party_details_statement_button'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => AccountStatementScreen(
                            initialTab: CreditReportTab.statement,
                            initialPartyId: customer.id,
                            initialPartyName: customer.name,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.request_quote_outlined),
                    label: const Text(
                      'كشف حساب',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                if (canEdit && !customer.isPendingSync) ...[
                  const SizedBox(height: TashilSpacing.md),
                  FilledButton.tonalIcon(
                    key: const Key('party_details_edit_button'),
                    onPressed: isOnline
                        ? () {
                            Navigator.of(sheetContext).pop();
                            unawaited(_openForm(existingCustomer: customer));
                          }
                        : null,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('تعديل العميل'),
                  ),
                  if (!isOnline) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      'تعديل البيانات يتطلب اتصالاً بالإنترنت.',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSupplierDetails(
    SupplierView supplier, {
    required bool canEdit,
    required bool isOnline,
  }) async {
    final canCollect = ref.read(canCollectCreditProvider);
    final canViewStatements = ref.read(canViewCreditStatementsProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            0,
            TashilSpacing.page,
            TashilSpacing.xl,
          ),
          child: SingleChildScrollView(
            key: const Key('supplier_details_sheet'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(supplier.name, style: textTheme.titleLarge),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  supplier.phone.isEmpty
                      ? 'بدون رقم هاتف'
                      : Bidi.ltr(supplier.phone),
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TashilSpacing.md),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DetailRow(
                          label: 'الرصيد الحالي',
                          trailing: Text(
                            formatPartyBalanceSummaryAr(
                              kind: PartyKind.supplier,
                              balancePiastres: supplier.balancePiastres,
                            ),
                            key: const Key('supplier_details_balance'),
                            style: textTheme.titleMedium,
                          ),
                        ),
                        if (supplier.taxId != null) ...[
                          const SizedBox(height: TashilSpacing.xs),
                          _DetailRow(
                            label: 'الرقم الضريبي',
                            trailing: Text(Bidi.ltr(supplier.taxId!)),
                          ),
                        ],
                        if (supplier.address != null &&
                            !supplier.address!.isEmpty) ...[
                          const SizedBox(height: TashilSpacing.xs),
                          Text(
                            'العنوان: ${supplier.address!.formattedAr()}',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (canCollect) ...[
                  const SizedBox(height: TashilSpacing.md),
                  FilledButton.icon(
                    key: const Key('party_details_pay_button'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => VouchersScreen(
                            initialKind: VoucherKind.payment,
                            initialPartyId: supplier.id,
                            initialPartyName: supplier.name,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text(
                      'سداد',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                if (canViewStatements) ...[
                  const SizedBox(height: TashilSpacing.sm),
                  OutlinedButton.icon(
                    key: const Key('supplier_details_statement_button'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => AccountStatementScreen(
                            initialTab: CreditReportTab.statement,
                            initialPartyKind: PartyKind.supplier,
                            initialPartyId: supplier.id,
                            initialPartyName: supplier.name,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.request_quote_outlined),
                    label: const Text(
                      'كشف حساب',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                if (canEdit) ...[
                  const SizedBox(height: TashilSpacing.md),
                  FilledButton.tonalIcon(
                    key: const Key('party_details_edit_button'),
                    onPressed: isOnline
                        ? () {
                            Navigator.of(sheetContext).pop();
                            unawaited(_openForm(existingSupplier: supplier));
                          }
                        : null,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('تعديل المورد'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(canEditPartiesProvider);
    final isOnline = ref.watch(isOnlineProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final isCustomerTab = _kind == PartyKind.customer;
    // New customer creation works offline; suppliers are online-only.
    final canAddNow = canEdit && (isCustomerTab || isOnline);

    return Scaffold(
      appBar: AppBar(
        title: const Text('العملاء والموردون'),
        actions: [
          if (canEdit)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: TashilSpacing.sm),
              child: FilledButton.tonalIcon(
                key: const Key('parties_add_button'),
                onPressed: canAddNow ? _openForm : null,
                icon: const Icon(Icons.person_add_outlined),
                label: Text(isCustomerTab ? 'إضافة عميل' : 'إضافة مورد'),
              ),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.page,
              TashilSpacing.sm,
              TashilSpacing.page,
              TashilSpacing.xs,
            ),
            child: ButtonGroup<PartyKind>(
              key: const Key('parties_kind_toggle'),
              variant: ButtonGroupVariant.connected,
              expand: true,
              selected: {_kind},
              onSelectionChanged: (v) => setState(() => _kind = v.first),
              items: [
                for (final k in PartyKind.values)
                  ButtonGroupItem<PartyKind>(
                    value: k,
                    label: k.pluralLabelAr,
                    icon: k == PartyKind.customer
                        ? Icons.people_outline
                        : Icons.local_shipping_outlined,
                  ),
              ],
            ),
          ),
          if (!isOnline && !isCustomerTab && canEdit)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.page,
                vertical: TashilSpacing.xs,
              ),
              child: Card(
                key: const Key('parties_supplier_offline_banner'),
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Text(
                    'إضافة وتعديل الموردين متاحة عند الاتصال بالإنترنت فقط — '
                    'البحث يعمل بدون إنترنت.',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.page,
              vertical: TashilSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TashilTextField(
                    key: const Key('parties_search_field'),
                    controller: _searchController,
                    label: 'ابحث بالاسم أو جزء من رقم الهاتف',
                    leadingIcon: Icons.search,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                const SizedBox(width: TashilSpacing.xs),
                FilterChip(
                  key: const Key('parties_show_inactive_chip'),
                  label: const Text('المعطّلون'),
                  selected: _showInactive,
                  onSelected: (v) => setState(() => _showInactive = v),
                ),
              ],
            ),
          ),
          Expanded(
            child: isCustomerTab
                ? _buildCustomersBody(
                    canEdit: canEdit,
                    isOnline: isOnline,
                    scheme: scheme,
                    textTheme: textTheme,
                  )
                : _buildSuppliersBody(
                    canEdit: canEdit,
                    isOnline: isOnline,
                    scheme: scheme,
                    textTheme: textTheme,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomersBody({
    required bool canEdit,
    required bool isOnline,
    required ColorScheme scheme,
    required TextTheme textTheme,
  }) {
    final async = ref.watch(
      customersSearchStreamProvider((
        query: _query,
        includeInactive: _showInactive,
      )),
    );
    return async.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (err, _) => Center(child: Text('$err')),
      data: (items) {
        if (items.isEmpty) {
          return Center(
            child: Text(
              _query.trim().isEmpty
                  ? 'لا يوجد عملاء بعد.'
                  : 'لا توجد نتائج مطابقة للبحث.',
              key: const Key('parties_empty_state'),
              style: textTheme.titleMedium,
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            TashilSpacing.xs,
            TashilSpacing.page,
            TashilSpacing.xl,
          ),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: TashilSpacing.xs),
          itemBuilder: (context, index) {
            final c = items[index];
            return Card(
              key: Key('customer_card_${c.id}'),
              child: ListTile(
                leading: Icon(
                  c.isCashCustomer
                      ? Icons.payments_outlined
                      : Icons.person_outline,
                  color: c.isActive ? scheme.primary : scheme.onSurfaceVariant,
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (c.isCashCustomer)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: TashilSpacing.xs,
                        ),
                        child: Chip(
                          label: const Text('افتراضي'),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          labelStyle: textTheme.labelSmall,
                        ),
                      )
                    else if (c.isPendingSync)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: TashilSpacing.xs,
                        ),
                        child: Chip(
                          label: const Text('قيد المزامنة'),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          labelStyle: textTheme.labelSmall,
                        ),
                      ),
                  ],
                ),
                subtitle: Text(
                  c.phone.isEmpty
                      ? (c.isCashCustomer ? 'بيع نقدي مباشر' : 'بدون رقم هاتف')
                      : Bidi.ltr(c.phone),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(c.balancePiastres, style: textTheme.titleSmall),
                    if (!c.isActive)
                      Text(
                        'معطّل',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                  ],
                ),
                onTap: () => _showCustomerDetails(
                  c,
                  canEdit: canEdit,
                  isOnline: isOnline,
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSuppliersBody({
    required bool canEdit,
    required bool isOnline,
    required ColorScheme scheme,
    required TextTheme textTheme,
  }) {
    final async = ref.watch(
      suppliersSearchStreamProvider((
        query: _query,
        includeInactive: _showInactive,
      )),
    );
    return async.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (err, _) => Center(child: Text('$err')),
      data: (items) {
        if (items.isEmpty) {
          return Center(
            child: Text(
              _query.trim().isEmpty
                  ? 'لا يوجد موردون بعد.'
                  : 'لا توجد نتائج مطابقة للبحث.',
              key: const Key('parties_empty_state'),
              style: textTheme.titleMedium,
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            TashilSpacing.xs,
            TashilSpacing.page,
            TashilSpacing.xl,
          ),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: TashilSpacing.xs),
          itemBuilder: (context, index) {
            final s = items[index];
            return Card(
              key: Key('supplier_card_${s.id}'),
              child: ListTile(
                leading: Icon(
                  Icons.local_shipping_outlined,
                  color: s.isActive ? scheme.primary : scheme.onSurfaceVariant,
                ),
                title: Text(
                  s.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  s.phone.isEmpty ? 'بدون رقم هاتف' : Bidi.ltr(s.phone),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(s.balancePiastres, style: textTheme.titleSmall),
                    if (!s.isActive)
                      Text(
                        'معطّل',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                  ],
                ),
                onTap: () => _showSupplierDetails(
                  s,
                  canEdit: canEdit,
                  isOnline: isOnline,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _DetailRow extends StatelessWidget {
  const new({required this.label, required this.trailing});

  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        trailing,
      ],
    );
  }
}
