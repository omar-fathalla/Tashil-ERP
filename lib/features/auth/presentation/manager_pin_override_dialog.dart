import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/auth/authorization_service.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/dialogs.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';

/// Authorizes a sensitive operation for the currently signed-in member,
/// transparently prompting for a Manager PIN Override when the active member
/// lacks [permission] or exceeds their role's discount cap (`TAS2-36`).
///
/// - If no member is signed in, shows an Arabic snackbar and returns denied.
/// - If the active member already holds [permission] (and within
///   [requestedDiscountBp]), appends an audit entry (when [logIfAllowed] is
///   `true`) and returns [AuthorizationStatus.allowed] without interrupting
///   the user.
/// - Otherwise opens [ManagerPinOverrideDialog] without signing out the active
///   cashier, verifies the manager PIN (enforcing 5-try / 5-min lockout), logs
///   both actor and approver in `sensitive_audit_logs`, and returns the result.
Future<AuthorizationResult> authorizeSensitiveAction(
  BuildContext context,
  WidgetRef ref, {
  required String permission,
  required String action,
  required String actionLabelAr,
  int? requestedDiscountBp,
  String? entityType,
  String? entityId,
  Map<String, Object?>? details,
  bool logIfAllowed = true,
  bool recordAuditOnOverride = true,
}) async {
  final activeMember = ref.read(memberSessionProvider).activeMember;
  final authService = ref.read(authorizationServiceProvider);
  final initial = await authService.authorizeOrRequireOverride(
    actor: activeMember,
    permission: permission,
    action: action,
    actionLabelAr: actionLabelAr,
    requestedDiscountBp: requestedDiscountBp,
    entityType: entityType,
    entityId: entityId,
    details: details,
    logIfAllowed: logIfAllowed,
  );

  if (initial.isAllowed) {
    if (initial.auditEntry != null) {
      ref.read(rolesAuditRefreshCounterProvider.notifier).bump();
    }
    return initial;
  }

  if (!initial.requiresOverride || activeMember == null) {
    if (context.mounted && initial.messageAr != null) {
      showTashilSnackBar(context, initial.messageAr!);
    }
    return initial;
  }

  if (!context.mounted) {
    return AuthorizationResult.denied(messageAr: 'تم إلغاء العملية.');
  }

  final overrideResult = await showManagerPinOverrideDialog(
    context: context,
    actor: activeMember,
    permission: permission,
    action: action,
    actionLabelAr: actionLabelAr,
    requestedDiscountBp: requestedDiscountBp,
    entityType: entityType,
    entityId: entityId,
    details: details,
    recordAudit: recordAuditOnOverride,
  );

  if (overrideResult != null && overrideResult.isAllowed) {
    ref.read(rolesAuditRefreshCounterProvider.notifier).bump();
    return overrideResult;
  }

  return AuthorizationResult.denied(
    actor: activeMember,
    messageAr: 'تم إلغاء طلب موافقة المدير.',
  );
}

/// Opens the M3 Manager PIN Override modal dialog (`TAS2-36`).
Future<AuthorizationResult?> showManagerPinOverrideDialog({
  required BuildContext context,
  required Member actor,
  required String permission,
  required String action,
  required String actionLabelAr,
  int? requestedDiscountBp,
  String? entityType,
  String? entityId,
  Map<String, Object?>? details,
  bool recordAudit = true,
}) {
  return showTashilDialog<AuthorizationResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ManagerPinOverrideDialog(
      actor: actor,
      permission: permission,
      action: action,
      actionLabelAr: actionLabelAr,
      requestedDiscountBp: requestedDiscountBp,
      entityType: entityType,
      entityId: entityId,
      details: details,
      recordAudit: recordAudit,
    ),
  );
}

/// Arabic-first Material Design 3 dialog that requests a manager/owner PIN to
/// authorize a single sensitive operation without signing out the active
/// cashier (`TAS2-36`).
class ManagerPinOverrideDialog extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.actor,
    required this.permission,
    required this.action,
    required this.actionLabelAr,
    this.requestedDiscountBp,
    this.entityType,
    this.entityId,
    this.details,
    this.recordAudit = true,
  });

  final Member actor;
  final String permission;
  final String action;
  final String actionLabelAr;
  final int? requestedDiscountBp;
  final String? entityType;
  final String? entityId;
  final Map<String, Object?>? details;
  final bool recordAudit;

  @override
  ConsumerState<ManagerPinOverrideDialog> createState() =>
      _ManagerPinOverrideDialogState();
}

class _ManagerPinOverrideDialogState
    extends ConsumerState<ManagerPinOverrideDialog> {
  final _pinController = TextEditingController();
  List<Member> _approvers = const <Member>[];
  Map<String, Duration> _lockouts = const <String, Duration>{};
  String? _selectedApproverId;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadApprovers());
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _loadApprovers() async {
    final authService = ref.read(authorizationServiceProvider);
    final sessionService = ref.read(memberSessionServiceProvider);
    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    final approvers = await authService.listEligibleApprovers(
      permission: widget.permission,
      requestedDiscountBp: widget.requestedDiscountBp,
      branchId: branchId,
    );

    final lockouts = <String, Duration>{};
    for (final m in approvers) {
      final rem = await sessionService.lockoutRemaining(m.id);
      if (rem != null) {
        lockouts[m.id] = rem;
      }
    }

    if (!mounted) return;
    setState(() {
      _approvers = approvers;
      _lockouts = lockouts;
      _selectedApproverId = approvers.isNotEmpty ? approvers.first.id : null;
      _isLoading = false;
    });
  }

  Future<void> _submit() async {
    final approverId = _selectedApproverId;
    if (approverId == null) return;
    final pin = _pinController.text.trim();
    if (!isValidPin(pin)) {
      setState(() {
        _errorMessage = 'رمز PIN يجب أن يكون من 4 إلى 6 أرقام.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final result = await ref
        .read(authorizationServiceProvider)
        .verifyManagerOverride(
          actor: widget.actor,
          approverMemberId: approverId,
          pin: pin,
          permission: widget.permission,
          action: widget.action,
          actionLabelAr: widget.actionLabelAr,
          requestedDiscountBp: widget.requestedDiscountBp,
          entityType: widget.entityType,
          entityId: widget.entityId,
          details: widget.details,
          recordAudit: widget.recordAudit,
        );

    if (!mounted) return;

    if (result.isAllowed) {
      Navigator.of(context).pop(result);
      return;
    }

    final rem = result.pinResult?.lockoutRemaining;
    final updatedLockouts = Map<String, Duration>.of(_lockouts);
    if (rem != null) {
      updatedLockouts[approverId] = rem;
    }

    _pinController.clear();
    setState(() {
      _isSubmitting = false;
      _lockouts = updatedLockouts;
      _errorMessage = result.messageAr ?? 'تعذّر اعتماد العملية.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final semantic = TashilSemanticColors.of(context);
    final selectedLocked =
        _selectedApproverId != null &&
        _lockouts.containsKey(_selectedApproverId);

    final discountBp = widget.requestedDiscountBp;
    final reasonText = discountBp != null && discountBp > 0
        ? 'الكاشير (${widget.actor.displayName}) طلب خصم '
              '${formatDiscountBp(discountBp)} أعلى من الحد المسموح.'
        : 'المستخدم الحالي (${widget.actor.displayName}) '
              'لا يملك صلاحية تنفيذ هذه العملية.';

    return AlertDialog(
      key: const Key('manager_pin_override_dialog'),
      icon: Icon(Icons.admin_panel_settings_outlined, color: semantic.warning),
      title: const Text('موافقة المدير مطلوبة'),
      scrollable: true,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: TashilSizes.compactMax),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              elevation: 0,
              color: semantic.warningContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.actionLabelAr,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: semantic.onWarningContainer,
                      ),
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      reasonText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: semantic.onWarningContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.all(TashilSpacing.lg),
                child: Center(
                  child: DelayedLoadingIndicator(delay: Duration.zero),
                ),
              )
            else if (_approvers.isEmpty)
              Card(
                key: const Key('override_no_approvers_card'),
                elevation: 0,
                color: scheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Text(
                    'لا يوجد مدير أو مالك مفعّل برمز PIN على هذا الجهاز '
                    'لاعتماد العملية.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              )
            else ...[
              Text('اختر المدير المعتمد', style: theme.textTheme.labelLarge),
              const SizedBox(height: TashilSpacing.sm),
              Wrap(
                spacing: TashilSpacing.sm,
                runSpacing: TashilSpacing.sm,
                children: [
                  for (final approver in _approvers)
                    ChoiceChip(
                      key: Key('override_approver_${approver.id}'),
                      selected: _selectedApproverId == approver.id,
                      avatar: Icon(
                        _lockouts.containsKey(approver.id)
                            ? Icons.lock_clock_outlined
                            : Icons.verified_user_outlined,
                        size: 18,
                      ),
                      label: Text(
                        '${approver.displayName} (${approver.roleLabelAr})',
                      ),
                      onSelected: _isSubmitting
                          ? null
                          : (_) => setState(() {
                              _selectedApproverId = approver.id;
                              _errorMessage = null;
                            }),
                    ),
                ],
              ),
              const SizedBox(height: TashilSpacing.md),
              TextField(
                key: const Key('override_pin_field'),
                controller: _pinController,
                obscureText: true,
                enabled: !_isSubmitting && !selectedLocked,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(kMaxPinLength),
                ],
                decoration: InputDecoration(
                  labelText: 'رمز PIN المدير *',
                  prefixIcon: const Icon(Icons.pin_outlined),
                  errorText: _errorMessage,
                  errorMaxLines: 2,
                  helperMaxLines: 2,
                  helperText: _errorMessage == null
                      ? '4 إلى 6 أرقام — لن يتم تسجيل خروج الكاشير الحالي'
                      : null,
                ),
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
                onSubmitted: (_) => unawaited(_submit()),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('override_cancel_button'),
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        TextButton(
          key: const Key('override_confirm_button'),
          onPressed:
              (_isLoading ||
                  _isSubmitting ||
                  _approvers.isEmpty ||
                  _selectedApproverId == null ||
                  selectedLocked)
              ? null
              : _submit,
          child: _isSubmitting
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('اعتماد العملية'),
        ),
      ],
    );
  }
}
