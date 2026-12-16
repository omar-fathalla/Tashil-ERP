import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/design/widgets/voucher_receipt_preview.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/parties/presentation/party_picker_sheet.dart';

/// Customer receipt (`تحصيل عميل`) & supplier payment (`سداد مورد`) vouchers
/// screen optimized for SUNMI V3 (`360×780` dp portrait, RTL, `TAS2-46`).
///
/// Guarantees:
/// - Defense-in-depth RBAC gate on [canCollectCreditProvider].
/// - Supports full and partial payments with 1-tap `سداد كامل` / `تحصيل كامل`.
/// - Cash vouchers automatically attach to the active open shift so expected
///   drawer cash reconciles immediately.
/// - Enforces `AGENTS.md` Rule #10 (**Commit, then print**) with safe receipt
///   preview & `إعادة طباعة` retry.
class VouchersScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.initialKind = VoucherKind.receipt,
    this.initialPartyId,
    this.initialPartyName,
  });

  final VoucherKind initialKind;
  final String? initialPartyId;
  final String? initialPartyName;

  @override
  ConsumerState<VouchersScreen> createState() => _VouchersScreenState();
}

class _VouchersScreenState extends ConsumerState<VouchersScreen> {
  late VoucherKind _kind;
  String? _partyId;
  String? _partyName;
  VoucherPaymentMethod _method = VoucherPaymentMethod.cash;

  final _amountController = TextEditingController();
  final _referenceController = TextEditingController();
  final _noteController = TextEditingController();

  bool _saving = false;
  bool _printing = false;
  String? _errorAr;
  CommittedVoucher? _lastCommitted;
  String? _printBannerAr;
  bool _printSucceeded = false;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
    _partyId = widget.initialPartyId;
    _partyName = widget.initialPartyName;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _selectKind(VoucherKind next) {
    if (next == _kind || _saving) return;
    setState(() {
      _kind = next;
      _partyId = null;
      _partyName = null;
      _amountController.clear();
      _errorAr = null;
      _lastCommitted = null;
      _printBannerAr = null;
    });
  }

  Future<void> _pickParty() async {
    if (_saving) return;
    if (_kind == VoucherKind.receipt) {
      final picked = await PartyPickerSheet.pickCustomer(
        context,
        selectedId: _partyId,
      );
      if (!mounted || picked == null) return;
      if (picked.isCashCustomer) {
        setState(() {
          _errorAr =
              'لا يمكن تسجيل سند تحصيل للعميل النقدي. اختر عميلاً مسجلاً.';
        });
        return;
      }
      setState(() {
        _partyId = picked.id;
        _partyName = picked.name;
        _errorAr = null;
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
        _errorAr = null;
      });
    }
  }

  void _fillFullOutstanding(int balancePiastres) {
    final outstanding = _kind == VoucherKind.receipt
        ? (balancePiastres > 0 ? balancePiastres : 0)
        : (balancePiastres < 0 ? -balancePiastres : 0);
    if (outstanding <= 0) return;
    final pounds = outstanding ~/ 100;
    final rem = outstanding % 100;
    final text = rem == 0
        ? '$pounds'
        : '$pounds.${rem.toString().padLeft(2, '0')}';
    setState(() {
      _amountController.text = text;
      _errorAr = null;
    });
  }

  Future<void> _commitAndPrint() async {
    if (_saving) return;
    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) {
      setState(() {
        _errorAr = 'يجب تفعيل الجهاز وتسجيل الدخول أولاً.';
      });
      return;
    }
    if (_partyId == null || _partyId!.isEmpty) {
      setState(() {
        _errorAr = _kind == VoucherKind.receipt
            ? 'اختر عميلاً مسجلاً أولاً.'
            : 'اختر مورداً مسجلاً أولاً.';
      });
      return;
    }
    final amountPiastres = Money.parsePiastres(_amountController.text.trim());
    if (amountPiastres == null || amountPiastres <= 0) {
      setState(() {
        _errorAr = 'أدخل مبلغاً صحيحاً أكبر من صفر.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorAr = null;
      _printBannerAr = null;
    });

    final CommittedVoucher committed;
    try {
      committed = await ref
          .read(voucherServiceProvider)
          .commitVoucher(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: actor.id,
            kind: _kind,
            partyId: _partyId!,
            amount: amountPiastres,
            method: _method,
            reference: _referenceController.text,
            note: _noteController.text,
          );
    } on VoucherException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = e.messageAr;
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = 'تعذّر حفظ السند. حاول مرة أخرى.';
      });
      return;
    }

    // Committed atomically — clear form immediately so it can never duplicate.
    if (!mounted) return;
    setState(() {
      _saving = false;
      _lastCommitted = committed;
      _amountController.clear();
      _referenceController.clear();
      _noteController.clear();
    });

    await _printVoucher(committed, isCopy: false);
  }

  Future<void> _printVoucher(
    CommittedVoucher voucher, {
    required bool isCopy,
  }) async {
    if (_printing) return;
    setState(() {
      _printing = true;
      _printBannerAr = null;
    });
    final res = await ref
        .read(voucherPrinterServiceProvider)
        .printVoucher(voucher, isCopy: isCopy);
    if (!mounted) return;
    setState(() {
      _printing = false;
      _printSucceeded = res.succeeded;
      _printBannerAr = res.succeeded
          ? 'تم حفظ السند ${voucher.voucherNo} وطباعة الإيصال بنجاح.'
          : 'تم حفظ السند ${voucher.voucherNo}، ولكن تعذّرت الطباعة: '
                '${res.errorMessageAr ?? 'خطأ بالطابعة'}';
    });
  }

  Future<void> _previewVoucher(
    CommittedVoucher voucher, {
    bool alreadyVoided = false,
  }) async {
    final doc = await ref
        .read(voucherPrinterServiceProvider)
        .buildDocument(voucher, isCopy: true);
    if (!mounted) return;
    final canVoid = !voucher.isVoid && !alreadyVoided;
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
                      child: VoucherReceiptPreview(document: doc),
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
                      key: const Key('voucher_preview_reprint_button'),
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        unawaited(_printVoucher(voucher, isCopy: true));
                      },
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text(
                        'إعادة طباعة',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              if (canVoid)
                OutlinedButton.icon(
                  key: const Key('voucher_preview_void_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(sheetCtx).colorScheme.error,
                    side: BorderSide(
                      color: Theme.of(sheetCtx).colorScheme.error,
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_promptVoidVoucher(voucher));
                  },
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: const Text(
                    'إلغاء السند',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _promptVoidVoucher(CommittedVoucher voucher) async {
    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) return;

    final voided = await showDialog<CommittedVoucher>(
      context: context,
      builder: (_) => _VoidVoucherDialog(
        voucher: voucher,
        onConfirm: (reason) => ref
            .read(voucherServiceProvider)
            .voidVoucher(
              voucherId: voucher.id,
              branchId: identity.branchId,
              deviceId: identity.deviceId,
              createdBy: actor.id,
              reason: reason,
            ),
      ),
    );
    if (voided != null && mounted) {
      setState(() {
        _lastCommitted = voided;
        _printSucceeded = true;
        _printBannerAr = 'تم إلغاء السند بنجاح (${voided.voucherNo}).';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCollect = ref.watch(canCollectCreditProvider);
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    if (!canCollect) {
      return Scaffold(
        appBar: AppBar(title: const Text('السندات والتحصيل')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية تسجيل سندات التحصيل والسداد.',
              key: const Key('vouchers_forbidden_message'),
              style: text.titleMedium?.copyWith(color: scheme.error),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final identity = ref.watch(deviceActivationProvider).identity;
    final currentBalance = _partyId == null
        ? 0
        : (ref
                  .watch(
                    partyEffectiveBalanceProvider((_kind.partyKind, _partyId!)),
                  )
                  .value ??
              0);
    final parsedAmount =
        Money.parsePiastres(_amountController.text.trim()) ?? 0;
    final projectedBalance = parsedAmount > 0
        ? currentBalance +
              (_kind == VoucherKind.receipt ? -parsedAmount : parsedAmount)
        : currentBalance;
    final hasOutstanding = _kind == VoucherKind.receipt
        ? currentBalance > 0
        : currentBalance < 0;

    final recentAsync = identity == null
        ? const AsyncValue<List<CommittedVoucher>>.data(<CommittedVoucher>[])
        : ref.watch(
            recentVouchersProvider((branchId: identity.branchId, kind: _kind)),
          );

    return Scaffold(
      key: const Key('vouchers_screen'),
      appBar: AppBar(title: const Text('السندات والتحصيل')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(TashilSpacing.page),
          children: [
            ButtonGroup<VoucherKind>(
              key: const Key('voucher_kind_selector'),
              variant: ButtonGroupVariant.connected,
              expand: true,
              selected: <VoucherKind>{_kind},
              onSelectionChanged: (next) {
                if (next.isNotEmpty) _selectKind(next.first);
              },
              items: const <ButtonGroupItem<VoucherKind>>[
                ButtonGroupItem(
                  value: VoucherKind.receipt,
                  label: 'تحصيل عميل',
                ),
                ButtonGroupItem(value: VoucherKind.payment, label: 'سداد مورد'),
              ],
            ),
            const SizedBox(height: TashilSpacing.md),

            // Party selector card
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.sm,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _kind == VoucherKind.receipt
                              ? Icons.person_outline
                              : Icons.local_shipping_outlined,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _partyName ??
                                    (_kind == VoucherKind.receipt
                                        ? 'لم يتم اختيار عميل'
                                        : 'لم يتم اختيار مورد'),
                                key: const Key('voucher_selected_party_name'),
                                style: text.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (_partyId != null)
                                Text(
                                  () {
                                    final bal = formatPartyBalanceSummaryAr(
                                      kind: _kind.partyKind,
                                      balancePiastres: currentBalance,
                                    );
                                    return 'الرصيد الحالي: $bal';
                                  }(),
                                  key: const Key('voucher_party_balance_text'),
                                  style: text.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        FilledButton.tonal(
                          key: const Key('voucher_pick_party_button'),
                          onPressed: _saving ? null : _pickParty,
                          child: Text(
                            _kind == VoucherKind.receipt
                                ? 'اختيار عميل'
                                : 'اختيار مورد',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (_partyId != null && hasOutstanding)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: OutlinedButton(
                          key: const Key('voucher_fill_full_balance_button'),
                          onPressed: _saving
                              ? null
                              : () => _fillFullOutstanding(currentBalance),
                          child: Text(
                            _kind == VoucherKind.receipt
                                ? 'تحصيل كامل'
                                : 'سداد كامل',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),

            // Amount & payment method card
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.sm,
                  children: [
                    TashilTextField(
                      key: const Key('voucher_amount_field'),
                      controller: _amountController,
                      label: 'المبلغ (ج.م)',
                      isRequired: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textDirection: TextDirection.ltr,
                      enabled: !_saving,
                      onChanged: (_) => setState(() => _errorAr = null),
                    ),
                    Text('طريقة الدفع', style: text.labelLarge),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final showIcons = constraints.maxWidth >= 420;
                        return ButtonGroup<VoucherPaymentMethod>(
                          key: const Key('voucher_method_selector'),
                          variant: ButtonGroupVariant.connected,
                          expand: true,
                          selected: <VoucherPaymentMethod>{_method},
                          onSelectionChanged: _saving
                              ? null
                              : (next) {
                                  if (next.isNotEmpty) {
                                    setState(() {
                                      _method = next.first;
                                      _errorAr = null;
                                    });
                                  }
                                },
                          items: <ButtonGroupItem<VoucherPaymentMethod>>[
                            ButtonGroupItem(
                              value: VoucherPaymentMethod.cash,
                              label: 'نقدي',
                              icon: showIcons ? Icons.payments_outlined : null,
                            ),
                            ButtonGroupItem(
                              value: VoucherPaymentMethod.card,
                              label: 'بطاقة',
                              icon: showIcons
                                  ? Icons.credit_card_outlined
                                  : null,
                            ),
                            ButtonGroupItem(
                              value: VoucherPaymentMethod.wallet,
                              label: 'محفظة',
                              icon: showIcons
                                  ? Icons.account_balance_wallet_outlined
                                  : null,
                            ),
                            ButtonGroupItem(
                              value: VoucherPaymentMethod.bank,
                              label: 'بنك',
                              icon: showIcons
                                  ? Icons.account_balance_outlined
                                  : null,
                            ),
                          ],
                        );
                      },
                    ),
                    if (_method == VoucherPaymentMethod.cash)
                      Text(
                        'السند النقدي يضاف/يخصم تلقائياً من درج الوردية المفتوحة.',
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    if (_method != VoucherPaymentMethod.cash)
                      TashilTextField(
                        key: const Key('voucher_reference_field'),
                        controller: _referenceController,
                        label: 'رقم التحويل / المرجع (اختياري)',
                        textDirection: TextDirection.ltr,
                        enabled: !_saving,
                        clearable: true,
                      ),
                    TashilTextField(
                      key: const Key('voucher_note_field'),
                      controller: _noteController,
                      label: 'ملاحظة (اختياري)',
                      enabled: !_saving,
                      clearable: true,
                    ),
                    if (_partyId != null && parsedAmount > 0)
                      Container(
                        key: const Key('voucher_projected_balance_banner'),
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(
                            TashilRadius.small,
                          ),
                        ),
                        child: Text(() {
                          final bal = formatPartyBalanceSummaryAr(
                            kind: _kind.partyKind,
                            balancePiastres: projectedBalance,
                          );
                          return 'الرصيد بعد السند: $bal';
                        }(), style: text.titleSmall),
                      ),
                    if (_errorAr != null)
                      Container(
                        key: const Key('voucher_error_banner'),
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: BorderRadius.circular(
                            TashilRadius.small,
                          ),
                        ),
                        child: Text(
                          _errorAr!,
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    FilledButton.icon(
                      key: const Key('voucher_commit_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          TashilSizes.posButtonHeight,
                        ),
                      ),
                      onPressed: _saving ? null : _commitAndPrint,
                      icon: _saving
                          ? const LoadingIndicator(size: 24)
                          : const Icon(Icons.print_outlined),
                      label: Text(
                        _saving ? 'جارٍ الحفظ' : 'حفظ وطباعة',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (_lastCommitted != null && _printBannerAr != null) ...[
              const SizedBox(height: TashilSpacing.md),
              Card(
                key: const Key('voucher_result_banner'),
                margin: EdgeInsets.zero,
                color: _printSucceeded
                    ? sem.successContainer
                    : sem.warningContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TashilSpacing.sm,
                    children: [
                      Text(
                        _printBannerAr!,
                        style: text.bodyMedium?.copyWith(
                          color: _printSucceeded
                              ? sem.onSuccessContainer
                              : sem.onWarningContainer,
                        ),
                      ),
                      Row(
                        spacing: TashilSpacing.sm,
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const Key('voucher_result_preview_button'),
                              onPressed: () =>
                                  unawaited(_previewVoucher(_lastCommitted!)),
                              child: const Text(
                                'معاينة',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          Expanded(
                            child: FilledButton.tonal(
                              key: const Key('voucher_result_reprint_button'),
                              onPressed: _printing
                                  ? null
                                  : () => unawaited(
                                      _printVoucher(
                                        _lastCommitted!,
                                        isCopy: true,
                                      ),
                                    ),
                              child: const Text(
                                'إعادة طباعة',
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
            ],

            const SizedBox(height: TashilSpacing.lg),
            Text(
              _kind == VoucherKind.receipt
                  ? 'آخر سندات التحصيل'
                  : 'آخر سندات السداد',
              style: text.titleMedium,
            ),
            const SizedBox(height: TashilSpacing.sm),
            recentAsync.when(
              loading: () => const Center(child: DelayedLoadingIndicator()),
              error: (err, _) => Text('$err'),
              data: (items) {
                if (items.isEmpty) {
                  return Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Text(
                        'لا توجد سندات مسجلة بعد.',
                        key: const Key('vouchers_empty_list'),
                        style: text.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  );
                }
                final voidedIds = <String>{
                  for (final v in items)
                    if (v.voidOfId != null && v.voidOfId!.trim().isNotEmpty)
                      v.voidOfId!,
                };
                return Column(
                  spacing: TashilSpacing.xs,
                  children: [
                    for (final item in items)
                      Card(
                        key: Key('voucher_row_${item.id}'),
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          onTap: () => unawaited(
                            _previewVoucher(
                              item,
                              alreadyVoided: voidedIds.contains(item.id),
                            ),
                          ),
                          leading: Icon(
                            item.kind == VoucherKind.receipt
                                ? Icons.south_west_outlined
                                : Icons.north_east_outlined,
                            color: item.isVoid ? scheme.error : scheme.primary,
                          ),
                          title: Text(
                            item.partyName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            () {
                              final no = Bidi.ltr(item.voucherNo);
                              final voidTag = item.isVoid ? ' · ملغي' : '';
                              return '$no · ${item.method.labelAr}$voidTag';
                            }(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: TashilSpacing.xs,
                            children: [
                              Text(
                                Money.format(item.amount),
                                style: text.titleSmall,
                              ),
                              IconButton(
                                key: Key('voucher_row_print_${item.id}'),
                                tooltip: 'طباعة الإيصال',
                                icon: const Icon(
                                  Icons.print_outlined,
                                  size: 20,
                                ),
                                onPressed: () => unawaited(
                                  _previewVoucher(
                                    item,
                                    alreadyVoided: voidedIds.contains(item.id),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _VoidVoucherDialog extends StatefulWidget {
  const new({required this.voucher, required this.onConfirm});

  final CommittedVoucher voucher;
  final Future<CommittedVoucher> Function(String reason) onConfirm;

  @override
  State<_VoidVoucherDialog> createState() => _VoidVoucherDialogState();
}

class _VoidVoucherDialogState extends State<_VoidVoucherDialog> {
  final _reasonController = TextEditingController();
  String? _errorAr;
  bool _submitting = false;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _errorAr = 'سبب إلغاء السند مطلوب.');
      return;
    }
    setState(() {
      _submitting = true;
      _errorAr = null;
    });
    try {
      final reversal = await widget.onConfirm(reason);
      if (mounted) {
        Navigator.of(context).pop(reversal);
      }
    } on VoucherException catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorAr = e.messageAr;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('إلغاء السند'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TashilSpacing.sm,
        children: [
          Text(
            'سيتم إنشاء سند عكسي غير قابل للتعديل بمبلغ '
            '${Money.format(widget.voucher.amount)}.',
          ),
          TashilTextField(
            key: const Key('voucher_void_reason_field'),
            controller: _reasonController,
            label: 'سبب الإلغاء',
            isRequired: true,
            enabled: !_submitting,
            onChanged: (_) {
              if (_errorAr != null) setState(() => _errorAr = null);
            },
          ),
          if (_errorAr != null)
            Text(
              _errorAr!,
              key: const Key('voucher_void_error_text'),
              style: text.bodySmall?.copyWith(color: scheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text(
            'تراجع',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          key: const Key('voucher_void_confirm_button'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _submitting ? null : _submit,
          child: const Text(
            'إلغاء السند',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
