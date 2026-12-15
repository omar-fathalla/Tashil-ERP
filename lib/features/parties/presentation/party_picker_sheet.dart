import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/parties_provider.dart';
import 'package:tashil_erp/features/parties/presentation/party_form_screen.dart';

/// Reusable M3 RTL customer/supplier picker sheet for POS sales (Step 11) and
/// goods receiving (Step 10) (`docs/plan/steps/08-customers-suppliers.md`
/// Task 4, `TAS2-29`).
///
/// Supports instant offline search by normalized Arabic name or partial phone
/// digits, keeps Cash Customer (`عميل نقدي`) pinned at the top for POS, and
/// allows inline offline customer creation right from the picker.
class PartyPickerSheet extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.kind,
    this.selectedId,
    this.allowQuickCreate = true,
  });

  /// Opens a modal bottom sheet to pick an active [CustomerView].
  static Future<CustomerView?> pickCustomer(
    BuildContext context, {
    String? selectedId,
    bool allowQuickCreate = true,
  }) {
    return showModalBottomSheet<CustomerView>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PartyPickerSheet(
        kind: PartyKind.customer,
        selectedId: selectedId,
        allowQuickCreate: allowQuickCreate,
      ),
    );
  }

  /// Opens a modal bottom sheet to pick an active [SupplierView].
  static Future<SupplierView?> pickSupplier(
    BuildContext context, {
    String? selectedId,
    bool allowQuickCreate = true,
  }) {
    return showModalBottomSheet<SupplierView>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PartyPickerSheet(
        kind: PartyKind.supplier,
        selectedId: selectedId,
        allowQuickCreate: allowQuickCreate,
      ),
    );
  }

  final PartyKind kind;
  final String? selectedId;
  final bool allowQuickCreate;

  @override
  ConsumerState<PartyPickerSheet> createState() => _PartyPickerSheetState();
}

class _PartyPickerSheetState extends ConsumerState<PartyPickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  bool get _isCustomer => widget.kind == PartyKind.customer;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _quickCreate() async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => PartyFormScreen(kind: widget.kind),
      ),
    );
    if (!mounted || result == null) return;
    final repo = ref.read(partiesRepositoryProvider);
    if (_isCustomer && result is SavedCustomerResult) {
      final created = await repo.getCustomerById(result.customerId);
      if (mounted && created != null) {
        Navigator.of(context).pop(created);
      }
    } else if (!_isCustomer && result is SavedSupplierResult) {
      final created = await repo.getSupplierById(result.supplierId);
      if (mounted && created != null) {
        Navigator.of(context).pop(created);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(canEditPartiesProvider);
    final isOnline = ref.watch(isOnlineProvider);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final canQuickAdd =
        widget.allowQuickCreate && canEdit && (_isCustomer || isOnline);

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            0,
            TashilSpacing.page,
            TashilSpacing.md,
          ),
          child: Column(
            key: const Key('party_picker_sheet'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _isCustomer ? 'اختر عميلاً' : 'اختر مورداً',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  if (canQuickAdd)
                    FilledButton.tonalIcon(
                      key: const Key('party_picker_quick_add_button'),
                      onPressed: _quickCreate,
                      icon: const Icon(Icons.person_add_outlined, size: 18),
                      label: Text(_isCustomer ? 'عميل جديد' : 'مورد جديد'),
                    ),
                ],
              ),
              const SizedBox(height: TashilSpacing.sm),
              TashilTextField(
                key: const Key('party_picker_search_field'),
                controller: _searchController,
                label: 'ابحث بالاسم أو رقم الهاتف',
                leadingIcon: Icons.search,
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: TashilSpacing.sm),
              Expanded(
                child: _isCustomer
                    ? _buildCustomerList(scheme, textTheme)
                    : _buildSupplierList(scheme, textTheme),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerList(ColorScheme scheme, TextTheme textTheme) {
    final async = ref.watch(
      customersSearchStreamProvider((query: _query, includeInactive: false)),
    );
    return async.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (err, _) => Center(child: Text('$err')),
      data: (items) {
        if (items.isEmpty) {
          return Center(
            child: Text(
              'لا يوجد عملاء مطابقون للبحث.',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          );
        }
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final c = items[index];
            final isSelected = c.id == widget.selectedId;
            return ListTile(
              key: Key('party_picker_customer_${c.id}'),
              selected: isSelected,
              leading: Icon(
                c.isCashCustomer
                    ? Icons.payments_outlined
                    : Icons.person_outline,
              ),
              title: Text(c.name),
              subtitle: Text(
                c.isCashCustomer
                    ? 'العميل النقدي الافتراضي'
                    : (c.phone.isEmpty ? 'بدون رقم هاتف' : Bidi.ltr(c.phone)),
              ),
              trailing: isSelected
                  ? Icon(Icons.check_circle, color: scheme.primary)
                  : (c.balancePiastres != 0
                        ? MoneyText(
                            c.balancePiastres,
                            style: textTheme.labelLarge,
                          )
                        : null),
              onTap: () => Navigator.of(context).pop(c),
            );
          },
        );
      },
    );
  }

  Widget _buildSupplierList(ColorScheme scheme, TextTheme textTheme) {
    final async = ref.watch(
      suppliersSearchStreamProvider((query: _query, includeInactive: false)),
    );
    return async.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (err, _) => Center(child: Text('$err')),
      data: (items) {
        if (items.isEmpty) {
          return Center(
            child: Text(
              'لا يوجد موردون مطابقون للبحث.',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          );
        }
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final s = items[index];
            final isSelected = s.id == widget.selectedId;
            return ListTile(
              key: Key('party_picker_supplier_${s.id}'),
              selected: isSelected,
              leading: const Icon(Icons.local_shipping_outlined),
              title: Text(s.name),
              subtitle: Text(
                s.phone.isEmpty ? 'بدون رقم هاتف' : Bidi.ltr(s.phone),
              ),
              trailing: isSelected
                  ? Icon(Icons.check_circle, color: scheme.primary)
                  : (s.balancePiastres != 0
                        ? MoneyText(
                            s.balancePiastres,
                            style: textTheme.labelLarge,
                          )
                        : null),
              onTap: () => Navigator.of(context).pop(s),
            );
          },
        );
      },
    );
  }
}
