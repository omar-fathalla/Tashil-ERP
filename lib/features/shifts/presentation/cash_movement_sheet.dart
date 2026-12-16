import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';
import 'package:tashil_erp/features/pos/domain/payment_models.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';

/// M3 RTL bottom sheet to record a manual cash-drawer deposit (`cash_in`) or
/// withdrawal (`cash_out`) during an open shift (`TAS2-44`).
///
/// Enforces:
/// - Positive integer piastre amount and mandatory reason.
/// - `shifts.cash_in` / `shifts.cash_out` authorization via
///   [authorizeSensitiveAction] (Manager PIN Override for cashier withdrawals)
///   and logs EVERY movement in `sensitive_audit_logs`.
class CashMovementSheet extends ConsumerStatefulWidget {
  const new({super.key, required this.shift, required this.type});

  final ShiftView shift;
  final CashMovementType type;

  /// Presents [CashMovementSheet] and returns the committed [CashMovementView],
  /// or `null` when dismissed.
  static Future<CashMovementView?> show(
    BuildContext context, {
    required ShiftView shift,
    required CashMovementType type,
  }) {
    return showModalBottomSheet<CashMovementView>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CashMovementSheet(shift: shift, type: type),
    );
  }

  @override
  ConsumerState<CashMovementSheet> createState() => _CashMovementSheetState();
}

class _CashMovementSheetState extends ConsumerState<CashMovementSheet> {
  static const List<String> _cashInReasons = <String>[
    'فكة للدرج',
    'زيادة عهدة',
    'تغطية نقدية',
  ];
  static const List<String> _cashOutReasons = <String>[
    'توريد للمالك',
    'إيداع خزنة',
    'سحب نقدي',
  ];

  final TextEditingController _reasonController = TextEditingController();
  String _rawInput = '';
  bool _isSubmitting = false;
  String? _reasonErrorAr;
  String? _submitErrorAr;

  bool get _isCashOut => widget.type == CashMovementType.cashOut;
  int get _amountPiastres => PosPaymentKeypadBuffer.toPiastres(_rawInput);

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _onKeypad(KeypadKey key) {
    if (_isSubmitting) return;
    setState(() {
      _submitErrorAr = null;
      _rawInput = PosPaymentKeypadBuffer.applyKey(_rawInput, key);
    });
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    final amount = _amountPiastres;
    if (amount <= 0) {
      setState(() {
        _submitErrorAr = 'أدخل مبلغاً أكبر من صفر.';
      });
      return;
    }

    final cleanReason = _reasonController.text.trim();
    if (cleanReason.isEmpty) {
      setState(() {
        _reasonErrorAr = 'السبب مطلوب.';
      });
      return;
    }

    final identity = ref.read(deviceActivationProvider).identity;
    final member = ref.read(memberSessionProvider).activeMember;
    if (identity == null || member == null) {
      setState(() {
        _submitErrorAr = 'يرجى التأكد من تفعيل الجهاز وتسجيل الدخول أولاً.';
      });
      return;
    }

    final permission = _isCashOut
        ? AppPermission.shiftsCashOut
        : AppPermission.shiftsCashIn;
    final action = _isCashOut ? 'shift.cash_out' : 'shift.cash_in';
    final labelAr = _isCashOut
        ? 'سحب نقدي من الدرج (${Money.amount(amount)})'
        : 'إيداع نقدي في الدرج (${Money.amount(amount)})';

    // Verify permission / Manager PIN Override WITHOUT writing a premature
    // audit row. `ShiftService.recordCashMovement` commits the audit row and
    // cash movement atomically in ONE Drift transaction so a failed save can
    // never leave a phantom audit entry (`TAS2-44`).
    final decision = await authorizeSensitiveAction(
      context,
      ref,
      permission: permission,
      action: action,
      actionLabelAr: labelAr,
      entityType: 'shift',
      entityId: widget.shift.id,
      details: <String, Object?>{
        'type': widget.type.code,
        'amount': amount,
        'reason': cleanReason,
      },
      logIfAllowed: false,
      recordAuditOnOverride: false,
    );
    if (!mounted || !decision.isAllowed) return;

    setState(() {
      _isSubmitting = true;
      _reasonErrorAr = null;
      _submitErrorAr = null;
    });

    try {
      final movement = await ref
          .read(shiftServiceProvider)
          .recordCashMovement(
            shiftId: widget.shift.id,
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: member.id,
            type: widget.type,
            amount: amount,
            reason: cleanReason,
            approvedBy: decision.approvedBy?.id,
            managerApproval: decision.pinVerification,
            actionLabelAr: labelAr,
          );
      if (!mounted) return;
      ref.read(rolesAuditRefreshCounterProvider.notifier).bump();
      unawaited(HapticFeedback.mediumImpact());
      Navigator.of(context).pop<CashMovementView>(movement);
    } on ShiftException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitErrorAr = e.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitErrorAr = 'تعذّر حفظ حركة الدرج. حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final canDirect = _isCashOut
        ? ref.watch(canCashOutShiftProvider)
        : ref.watch(canCashInShiftProvider);
    final quickReasons = _isCashOut ? _cashOutReasons : _cashInReasons;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          TashilSpacing.page,
          0,
          TashilSpacing.page,
          TashilSpacing.page + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            key: const Key('cash_movement_sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TashilSpacing.md,
            children: [
              Text(
                _isCashOut ? 'سحب نقدي من الدرج' : 'إيداع نقدي في الدرج',
                style: text.titleLarge,
              ),
              Container(
                padding: const EdgeInsets.all(TashilSpacing.md),
                decoration: BoxDecoration(
                  color: _isCashOut
                      ? scheme.errorContainer
                      : scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(TashilRadius.medium),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.xs,
                  children: [
                    Text(
                      _isCashOut ? 'مبلغ السحب' : 'مبلغ الإيداع',
                      style: text.labelMedium?.copyWith(
                        color: _isCashOut
                            ? scheme.onErrorContainer
                            : scheme.onPrimaryContainer,
                      ),
                    ),
                    MoneyText(
                      _amountPiastres,
                      key: const Key('cash_movement_amount_display'),
                      style: text.headlineMedium?.copyWith(
                        color: _isCashOut
                            ? scheme.onErrorContainer
                            : scheme.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
              NumericKeypad(
                key: const Key('cash_movement_keypad'),
                onKey: _onKeypad,
              ),
              Wrap(
                spacing: TashilSpacing.xs,
                runSpacing: TashilSpacing.xs,
                children: [
                  for (final quick in quickReasons)
                    ActionChip(
                      label: Text(quick),
                      onPressed: _isSubmitting
                          ? null
                          : () {
                              _reasonController.text = quick;
                              setState(() => _reasonErrorAr = null);
                            },
                    ),
                ],
              ),
              TashilTextField(
                key: const Key('cash_movement_reason_field'),
                label: 'السبب',
                isRequired: true,
                controller: _reasonController,
                enabled: !_isSubmitting,
                errorText: _reasonErrorAr,
                onChanged: (_) {
                  if (_reasonErrorAr != null) {
                    setState(() => _reasonErrorAr = null);
                  }
                },
              ),
              if (_submitErrorAr != null)
                Container(
                  key: const Key('cash_movement_error_banner'),
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                  ),
                  child: Text(
                    _submitErrorAr!,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              FilledButton.icon(
                key: const Key('cash_movement_confirm_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: _isCashOut ? scheme.error : null,
                  foregroundColor: _isCashOut ? scheme.onError : null,
                  minimumSize: const Size.fromHeight(
                    TashilSizes.posButtonHeight,
                  ),
                ),
                onPressed: _isSubmitting ? null : _submit,
                icon: _isSubmitting
                    ? const LoadingIndicator(size: 24)
                    : Icon(
                        canDirect
                            ? (_isCashOut
                                  ? Icons.arrow_upward_outlined
                                  : Icons.arrow_downward_outlined)
                            : Icons.lock_outline,
                      ),
                label: Text(
                  _isCashOut ? 'تأكيد السحب' : 'تأكيد الإيداع',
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
}
