import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/telemetry/telemetry_provider.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

/// Device-local settings screen (`TAS2-5`, Step 04 Task 8).
///
/// - Shop info & VAT configuration: read-only from Drift `company`/`branches`
///   (edited online via Admin `upsertMaster` with `admin.settings`).
/// - Device & invoice prefix: read-only from active `DeviceIdentity`.
/// - Printer paper width (`58mm` active on SUNMI V3; `80mm` disabled / coming
///   soon), test print (Step 04b printer), scan sound, and auto-print receipt:
///   persisted locally in `local_settings`.
class SettingsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _printing = false;
  String? _printSuccessMessage;
  String? _printErrorMessage;

  Future<void> _persistLocalSetting(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error, stackTrace) {
      await ref
          .read(telemetryServiceProvider)
          .recordError(error, stackTrace, reason: 'local_settings_write');
    }
  }

  Future<void> _handleTestPrint(CompanyProfileView? company) async {
    if (_printing) return;
    setState(() {
      _printing = true;
      _printSuccessMessage = null;
      _printErrorMessage = null;
    });

    try {
      final metrics = await runSettingsTestPrint(ref, company: company);
      if (!mounted) return;
      setState(() {
        _printing = false;
        _printSuccessMessage =
            'تمت الطباعة التجريبية بنجاح '
            '(${metrics.totalDuration.inMilliseconds} مللي ثانية).';
      });
    } on PrinterException catch (error) {
      if (!mounted) return;
      setState(() {
        _printing = false;
        _printErrorMessage = error.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _printing = false;
        _printErrorMessage = 'تعذّرت الطباعة التجريبية. تحقق من الطابعة.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(localSettingsProvider);
    final companyAsync = ref.watch(companyProfileProvider);
    final activation = ref.watch(deviceActivationProvider);
    final repo = ref.read(localSettingsRepositoryProvider);

    final settings = settingsAsync.value ?? const LocalDeviceSettings();
    final company = companyAsync.value;
    final identity = activation.identity;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          _SectionCard(
            key: const Key('settings_shop_info_card'),
            icon: Icons.storefront_outlined,
            title: 'بيانات المحل والفرع',
            subtitle: 'للقراءة فقط — التعديل من لوحة التحكم (Admin)',
            child: companyAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(TashilSpacing.lg),
                child: Center(child: DelayedLoadingIndicator()),
              ),
              error: (_, _) => Text(
                'تعذّر تحميل بيانات المحل حالياً.',
                style: textTheme.bodyMedium?.copyWith(color: scheme.error),
              ),
              data: (profile) {
                if (profile == null) {
                  return const _UnsyncedInfoBanner(
                    key: Key('settings_company_unsynced_banner'),
                    message:
                        'لم تتم مزامنة بيانات المحل بعد. ستظهر تلقائياً '
                        'بعد تفعيل الجهاز وسحب البيانات.',
                  );
                }

                return Column(
                  children: [
                    _ReadOnlyInfoRow(
                      label: 'الاسم التجاري',
                      value: profile.tradeName,
                    ),
                    if (profile.legalName != profile.tradeName)
                      _ReadOnlyInfoRow(
                        label: 'الاسم القانوني',
                        value: profile.legalName,
                      ),
                    _ReadOnlyInfoRow(
                      label: 'كود الشركة',
                      value: Bidi.ltr(profile.code),
                    ),
                    if (profile.branchName != null)
                      _ReadOnlyInfoRow(
                        label: 'الفرع',
                        value: profile.branchName!,
                      ),
                    if (profile.addressFormatted != null)
                      _ReadOnlyInfoRow(
                        label: 'العنوان',
                        value: profile.addressFormatted!,
                      ),
                    if (profile.branchPhone != null)
                      _ReadOnlyInfoRow(
                        label: 'الهاتف',
                        value: Bidi.ltr(profile.branchPhone!),
                      ),
                    if (profile.taxRegistrationNo != null)
                      _ReadOnlyInfoRow(
                        label: 'الرقم الضريبي',
                        value: Bidi.ltr(profile.taxRegistrationNo!),
                      ),
                    if (profile.commercialRegisterNo != null)
                      _ReadOnlyInfoRow(
                        label: 'السجل التجاري',
                        value: Bidi.ltr(profile.commercialRegisterNo!),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          _SectionCard(
            key: const Key('settings_vat_info_card'),
            icon: Icons.percent_outlined,
            title: 'الضريبة والتسعير',
            subtitle: 'للقراءة فقط من إعدادات الشركة',
            child: companyAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(TashilSpacing.lg),
                child: Center(child: DelayedLoadingIndicator()),
              ),
              error: (_, _) => Text(
                'تعذّر تحميل إعدادات الضريبة حالياً.',
                style: textTheme.bodyMedium?.copyWith(color: scheme.error),
              ),
              data: (profile) {
                if (profile == null) {
                  return const _UnsyncedInfoBanner(
                    key: Key('settings_vat_unsynced_banner'),
                    message:
                        'لم تتم مزامنة إعدادات الضريبة بعد. ستظهر تلقائياً '
                        'بعد تفعيل الجهاز وسحب البيانات.',
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ReadOnlyInfoRow(
                      label: 'ضريبة القيمة المضافة الافتراضية',
                      value: Bidi.ltr(profile.formattedVatRate),
                    ),
                    _ReadOnlyInfoRow(
                      label: 'طريقة التسعير',
                      value: profile.pricesIncludeVat
                          ? 'الأسعار شاملة الضريبة'
                          : 'الأسعار غير شاملة الضريبة',
                    ),
                    _ReadOnlyInfoRow(
                      label: 'العملة',
                      value: Bidi.ltr(profile.currency),
                    ),
                    _ReadOnlyInfoRow(
                      label: 'المنطقة الزمنية',
                      value: Bidi.ltr(profile.timezone),
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      'نسبة الضريبة لكل صنف وخيار السماح بالرصيد السالب '
                      'يُضبطان على مستوى الصنف من لوحة التحكم.',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          _SectionCard(
            key: const Key('settings_device_info_card'),
            icon: Icons.point_of_sale_outlined,
            title: 'بيانات الجهاز والفواتير',
            subtitle: 'للقراءة فقط — تُحدد عند تفعيل الجهاز',
            child: Column(
              children: [
                _ReadOnlyInfoRow(
                  label: 'بادئة ترقيم الفواتير',
                  value: identity != null
                      ? Bidi.ltr(identity.invoicePrefix)
                      : 'غير مفعّل (وضع أوفلاين)',
                ),
                if (identity != null) ...[
                  _ReadOnlyInfoRow(label: 'اسم الجهاز', value: identity.label),
                  if (identity.branchName != null)
                    _ReadOnlyInfoRow(
                      label: 'فرع التفعيل',
                      value: identity.branchName!,
                    ),
                ],
                _ReadOnlyInfoRow(
                  label: 'قاعدة البيانات المحلية',
                  value: Bidi.ltr(
                    databaseFileNameForCompany(identity?.companyId),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          _SectionCard(
            key: const Key('settings_printer_scanner_card'),
            icon: Icons.print_outlined,
            title: 'الطابعة والماسح',
            subtitle: 'إعدادات محلية محفوظة على هذا الجهاز فقط',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('مقاس ورق الطابعة', style: textTheme.titleSmall),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  'طابعة SUNMI V3 المدمجة تعمل بمقاس 58 مم.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TashilSpacing.sm),
                SegmentedButton<PrinterPaperWidth>(
                  key: const Key('settings_paper_width_selector'),
                  segments: const <ButtonSegment<PrinterPaperWidth>>[
                    ButtonSegment<PrinterPaperWidth>(
                      value: PrinterPaperWidth.mm58,
                      label: Text(
                        '58 مم',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                      icon: Icon(Icons.receipt_long_outlined),
                    ),
                    ButtonSegment<PrinterPaperWidth>(
                      value: PrinterPaperWidth.mm80,
                      label: Text(
                        '80 مم',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                      icon: Icon(Icons.receipt_outlined),
                      enabled: false,
                    ),
                  ],
                  selected: const <PrinterPaperWidth>{PrinterPaperWidth.mm58},
                  onSelectionChanged: (selection) {
                    if (selection.isEmpty) return;
                    unawaited(
                      _persistLocalSetting(
                        () => repo.setPaperWidth(selection.first),
                      ),
                    );
                  },
                ),
                const SizedBox(height: TashilSpacing.md),
                SwitchListTile(
                  key: const Key('settings_sound_on_scan_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('صوت عند مسح الباركود'),
                  subtitle: const Text(
                    'تشغيل تنبيه صوتي عند قراءة باركود الصنف',
                  ),
                  value: settings.soundOnScan,
                  onChanged: (value) => unawaited(
                    _persistLocalSetting(
                      () => repo.setSoundOnScan(enabled: value),
                    ),
                  ),
                ),
                SwitchListTile(
                  key: const Key('settings_auto_print_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('طباعة الإيصال تلقائياً'),
                  subtitle: const Text('طباعة الفاتورة فور إتمام البيع'),
                  value: settings.autoPrintReceipt,
                  onChanged: (value) => unawaited(
                    _persistLocalSetting(
                      () => repo.setAutoPrintReceipt(enabled: value),
                    ),
                  ),
                ),
                SwitchListTile(
                  key: const Key('settings_block_over_credit_limit_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('منع البيع عند تجاوز حد الائتمان'),
                  subtitle: const Text(
                    'عند التفعيل يُمنع البيع الآجل المتجاوز للحد '
                    'إلا بموافقة مدير',
                  ),
                  value: settings.blockOverCreditLimit,
                  onChanged: (value) => unawaited(
                    _persistLocalSetting(
                      () => repo.setBlockOverCreditLimit(enabled: value),
                    ),
                  ),
                ),
                const SizedBox(height: TashilSpacing.md),
                SizedBox(
                  height: TashilSizes.minTouch,
                  child: FilledButton.icon(
                    key: const Key('settings_test_print_button'),
                    onPressed: _printing
                        ? null
                        : () => _handleTestPrint(company),
                    icon: _printing
                        ? const SizedBox(
                            width: TashilSpacing.lg,
                            height: TashilSpacing.lg,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.print_outlined),
                    label: Text(_printing ? 'جارٍ الطباعة…' : 'طباعة تجريبية'),
                  ),
                ),
                if (_printSuccessMessage != null) ...[
                  const SizedBox(height: TashilSpacing.sm),
                  Container(
                    key: const Key('settings_test_print_success_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.small),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          color: scheme.onPrimaryContainer,
                        ),
                        const SizedBox(width: TashilSpacing.sm),
                        Expanded(
                          child: Text(
                            _printSuccessMessage!,
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_printErrorMessage != null) ...[
                  const SizedBox(height: TashilSpacing.sm),
                  Container(
                    key: const Key('settings_test_print_error_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.small),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: TashilSpacing.sm),
                        Expanded(
                          child: Text(
                            _printErrorMessage!,
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UnsyncedInfoBanner extends StatelessWidget {
  const new({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(TashilSpacing.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off_outlined, color: scheme.onSurfaceVariant),
          const SizedBox(width: TashilSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: textTheme.titleMedium),
                      Text(
                        subtitle,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: TashilSpacing.lg),
            child,
          ],
        ),
      ),
    );
  }
}

class _ReadOnlyInfoRow extends StatelessWidget {
  const new({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TashilSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: TashilSpacing.sm),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
