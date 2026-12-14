import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/dialogs.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';

/// Arabic-first Material Design 3 screen for linking a SUNMI POS terminal to a
/// company store branch using a manager-issued QR or activation code
/// (`TAS2-30` / Step 03).
///
/// Offline-first: operators can always choose to continue in offline mode even
/// before activation or when no internet connection is available.
class DeviceActivationScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.onScanQr,
    this.onContinueOffline,
    this.onActivated,
    this.onAuthorizeDeactivate,
  });

  /// Optional QR scanner hook (SUNMI camera / barcode scanner integration).
  final Future<String?> Function()? onScanQr;

  /// Optional callback invoked when the operator taps
  /// "متابعة في الوضع الأوفلاين".
  final VoidCallback? onContinueOffline;

  /// Optional callback invoked after a successful device activation.
  final ValueChanged<DeviceIdentity>? onActivated;

  /// Optional manager-authorization hook (wired to Manager PIN Override in
  /// `TAS2-36`) required before allowing local device unlinking.
  ///
  /// When `null`, the unlink action is hidden from cashiers so local device
  /// identity cannot be wiped without manager authorization
  /// (`sync-strategy §3.2`).
  final Future<bool> Function()? onAuthorizeDeactivate;

  @override
  ConsumerState<DeviceActivationScreen> createState() =>
      _DeviceActivationScreenState();
}

class _DeviceActivationScreenState
    extends ConsumerState<DeviceActivationScreen> {
  final _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submitActivation() async {
    final notifier = ref.read(deviceActivationProvider.notifier);
    final ok = await notifier.activate(_codeController.text);
    if (!mounted) return;
    if (ok) {
      _codeController.clear();
      final identity = ref.read(deviceActivationProvider).identity;
      showTashilSnackBar(
        context,
        'تم تفعيل الجهاز بنجاح (${Bidi.ltr(identity?.invoicePrefix ?? '')})',
      );
      if (identity != null) {
        widget.onActivated?.call(identity);
      }
    }
  }

  Future<void> _handleScanQr() async {
    final scanner = widget.onScanQr;
    if (scanner == null) return;
    final scanned = await scanner();
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    _codeController.text = scanned.trim();
    ref.read(deviceActivationProvider.notifier).clearError();
    await _submitActivation();
  }

  void _handleContinueOffline() {
    ref.read(deviceActivationProvider.notifier).continueOffline();
    if (widget.onContinueOffline != null) {
      widget.onContinueOffline!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmManagerDeactivate() async {
    final authorize = widget.onAuthorizeDeactivate;
    if (authorize == null) return;

    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('فصل الجهاز بصلاحية المدير؟'),
        content: const Text(
          'يتم إلغاء التفعيل رسمياً من لوحة الإدارة عبر revokeDevice. '
          'فصل الجهاز محلياً مسموح فقط بعد رفع كل العمليات المعلّقة '
          'وبموافقة المدير.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('فصل الجهاز'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final authorized = await authorize();
    if (!authorized || !mounted) return;

    final ok = await ref
        .read(deviceActivationProvider.notifier)
        .deactivate(managerAuthorized: true);
    if (!mounted) return;
    if (ok) {
      showTashilSnackBar(context, 'تم فصل الجهاز. يمكنك المتابعة أوفلاين.');
    } else {
      final err = ref.read(deviceActivationProvider).errorMessage;
      if (err != null) {
        showTashilSnackBar(context, err);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(deviceActivationProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final semantic = TashilSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('تفعيل الجهاز')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: TashilSizes.compactMax),
            child: ListView(
              padding: const EdgeInsets.all(TashilSpacing.page),
              children: [
                _StatusHeaderCard(
                  state: state,
                  scheme: scheme,
                  semantic: semantic,
                  textTheme: theme.textTheme,
                ),
                const SizedBox(height: TashilSpacing.lg),
                if (state.identity != null) ...[
                  _DeviceDetailsCard(
                    identity: state.identity!,
                    textTheme: theme.textTheme,
                  ),
                  const SizedBox(height: TashilSpacing.lg),
                ],
                if (!state.isActivated) ...[
                  Text(
                    state.isRevoked
                        ? 'إعادة تفعيل الجهاز بكود جديد من نفس الشركة'
                        : 'ربط الجهاز بكود التفعيل',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: TashilSpacing.xs),
                  Text(
                    'اطلب من مدير الفرع إنشاء كود التفعيل من لوحة الإدارة '
                    'ثم امسح رمز QR أو الصق الكود بالأسفل.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.md),
                  TashilTextField(
                    label: 'كود التفعيل',
                    controller: _codeController,
                    isRequired: true,
                    lines: TextFieldLines.area,
                    maxLines: 3,
                    textDirection: TextDirection.ltr,
                    enabled: !state.isActivating,
                    errorText: state.errorMessage,
                    supportingText: state.errorMessage == null
                        ? 'يبدأ بـ TASHIL1: أو صيغة JSON من لوحة المدير'
                        : null,
                    leadingIcon: Icons.qr_code_2_outlined,
                    clearable: !state.isActivating,
                    onChanged: (_) => ref
                        .read(deviceActivationProvider.notifier)
                        .clearError(),
                  ),
                  if (widget.onScanQr != null) ...[
                    const SizedBox(height: TashilSpacing.md),
                    SizedBox(
                      height: TashilSizes.minTouch,
                      child: OutlinedButton.icon(
                        onPressed: state.isActivating ? null : _handleScanQr,
                        icon: const Icon(Icons.qr_code_scanner_outlined),
                        label: const Text('مسح رمز QR'),
                      ),
                    ),
                  ],
                  const SizedBox(height: TashilSpacing.lg),
                  SizedBox(
                    height: TashilSizes.posButtonHeight,
                    child: FilledButton(
                      onPressed: state.isActivating ? null : _submitActivation,
                      child: state.isActivating
                          ? const DelayedLoadingIndicator(delay: Duration.zero)
                          : const Text('تفعيل الجهاز'),
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.md),
                  SizedBox(
                    height: TashilSizes.minTouch,
                    child: OutlinedButton.icon(
                      onPressed: state.isActivating
                          ? null
                          : _handleContinueOffline,
                      icon: const Icon(Icons.cloud_off_outlined),
                      label: const Text('متابعة في الوضع الأوفلاين'),
                    ),
                  ),
                ] else ...[
                  SizedBox(
                    height: TashilSizes.posButtonHeight,
                    child: FilledButton(
                      onPressed: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        }
                      },
                      child: const Text('العودة لنقطة البيع'),
                    ),
                  ),
                ],
                if (state.identity != null) ...[
                  const SizedBox(height: TashilSpacing.md),
                  if (widget.onAuthorizeDeactivate != null)
                    SizedBox(
                      height: TashilSizes.minTouch,
                      child: OutlinedButton.icon(
                        onPressed: state.isActivating
                            ? null
                            : _confirmManagerDeactivate,
                        icon: const Icon(Icons.admin_panel_settings_outlined),
                        label: const Text('فصل الجهاز (بصلاحية المدير)'),
                      ),
                    )
                  else
                    Card(
                      elevation: 0,
                      color: scheme.surfaceContainerHigh,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.md),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.lock_outline,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: TashilSpacing.sm),
                            Expanded(
                              child: Text(
                                'لإلغاء ربط الجهاز أو نقله لفرع آخر، يقوم '
                                'مدير الفرع بإلغاء التفعيل من لوحة الإدارة بعد '
                                'رفع كل العمليات المعلّقة.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusHeaderCard extends StatelessWidget {
  const new({
    required this.state,
    required this.scheme,
    required this.semantic,
    required this.textTheme,
  });

  final DeviceActivationState state;
  final ColorScheme scheme;
  final TashilSemanticColors semantic;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final (
      Color containerColor,
      Color onContainerColor,
      IconData icon,
      String title,
      String subtitle,
    ) = switch (state.status) {
      DeviceActivationStatus.activated => (
        semantic.successContainer,
        semantic.onSuccessContainer,
        Icons.verified_outlined,
        'الجهاز مفعّل ومتصل بالفرع',
        'بادئة الفواتير: ${Bidi.ltr(state.identity?.invoicePrefix ?? '')}',
      ),
      DeviceActivationStatus.revoked => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.gpp_bad_outlined,
        'تم إلغاء تفعيل هذا الجهاز',
        'تواصل مع مدير الفرع لإعادة التفعيل بكود جديد.',
      ),
      DeviceActivationStatus.activating => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        Icons.sync_outlined,
        'جاري التحقق من كود التفعيل...',
        'يتم ربط الجهاز بحساب الفرع وتحديث الصلاحيات.',
      ),
      DeviceActivationStatus.unactivated => (
        semantic.warningContainer,
        semantic.onWarningContainer,
        Icons.point_of_sale_outlined,
        'الجهاز غير مفعّل بعد',
        'يمكنك البيع والعمل أوفلاين بالكامل، '
            'أو ربط الجهاز الآن للمزامنة السحابية.',
      ),
    };

    return Card(
      color: containerColor,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: onContainerColor),
            const SizedBox(width: TashilSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.titleMedium?.copyWith(
                      color: onContainerColor,
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.xs),
                  Text(
                    subtitle,
                    style: textTheme.bodyMedium?.copyWith(
                      color: onContainerColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceDetailsCard extends StatelessWidget {
  const new({required this.identity, required this.textTheme});

  final DeviceIdentity identity;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: TashilSpacing.sm),
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.devices_outlined),
              title: const Text('اسم الجهاز'),
              trailing: Text(identity.label, style: textTheme.bodyLarge),
            ),
            const Divider(
              indent: TashilDividerInset.afterIcon,
              endIndent: TashilDividerInset.both,
              height: 1,
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('بادئة الفاتورة'),
              trailing: Text(
                Bidi.ltr(identity.invoicePrefix),
                style: textTheme.titleMedium,
              ),
            ),
            if (identity.companyName != null) ...[
              const Divider(
                indent: TashilDividerInset.afterIcon,
                endIndent: TashilDividerInset.both,
                height: 1,
              ),
              ListTile(
                leading: const Icon(Icons.business_outlined),
                title: const Text('الشركة'),
                trailing: Text(
                  identity.companyName!,
                  style: textTheme.bodyLarge,
                ),
              ),
            ],
            if (identity.branchName != null) ...[
              const Divider(
                indent: TashilDividerInset.afterIcon,
                endIndent: TashilDividerInset.both,
                height: 1,
              ),
              ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: const Text('الفرع'),
                trailing: Text(
                  identity.branchName!,
                  style: textTheme.bodyLarge,
                ),
              ),
            ],
            const Divider(
              indent: TashilDividerInset.afterIcon,
              endIndent: TashilDividerInset.both,
              height: 1,
            ),
            ListTile(
              leading: const Icon(Icons.fingerprint_outlined),
              title: const Text('معرّف الجهاز'),
              subtitle: LtrIsland(
                child: Text(identity.deviceId, style: textTheme.bodySmall),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
