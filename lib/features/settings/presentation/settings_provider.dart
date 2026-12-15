import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

/// Persistence repository for device-local settings and company profile.
final localSettingsRepositoryProvider = Provider<LocalSettingsRepository>((
  ref,
) {
  return DriftLocalSettingsRepository(
    ref.watch(appDatabaseProvider),
    now: ref.watch(clockProvider),
  );
});

/// Reactive stream of persisted device-local settings (`local_settings`).
final localSettingsProvider = StreamProvider<LocalDeviceSettings>((ref) {
  return ref.watch(localSettingsRepositoryProvider).watchSettings();
});

/// Reactive read-only company & active branch profile (`company` + `branches`).
final companyProfileProvider = StreamProvider<CompanyProfileView?>((ref) {
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  return ref
      .watch(localSettingsRepositoryProvider)
      .watchCompanyProfile(branchId: branchId);
});

/// Builds a concise 58mm test receipt populated from the synced [company]
/// profile and active device invoice prefix (`TAS2-5`).
ReceiptDocument buildSettingsTestReceipt({
  required CompanyProfileView? company,
  required String invoicePrefix,
  required DateTime nowUtc,
  String? cashierName,
}) {
  final storeName = company?.tradeName ?? 'تسهيل ERP';
  final subtitleParts = <String>[
    if (company?.branchName != null && company!.branchName!.isNotEmpty)
      company.branchName!,
    if (company?.taxRegistrationNo != null &&
        company!.taxRegistrationNo!.isNotEmpty)
      'الرقم الضريبي ${company.taxRegistrationNo!}',
  ];
  final subtitle = subtitleParts.isEmpty ? null : subtitleParts.join(' · ');

  final vatRateBp = company?.defaultVatRateBp ?? 1400;
  final pricesIncludeVat = company?.pricesIncludeVat ?? true;
  const lineTotal = 10000; // 100.00 EGP sample item
  final vatPiastres = pricesIncludeVat
      ? roundMulDiv(lineTotal, vatRateBp, 10000 + vatRateBp)
      : roundMulDiv(lineTotal, vatRateBp, 10000);
  final total = pricesIncludeVat ? lineTotal : lineTotal + vatPiastres;

  final prefix = invoicePrefix.isEmpty ? 'TEST' : invoicePrefix;
  final invoiceNo = '$prefix-TEST-0001';
  final footer = company?.receiptFooter?.trim().isNotEmpty == true
      ? company!.receiptFooter!
      : 'إيصال اختبار طابعة — تسهيل ERP';

  return ReceiptDocument(
    storeName: storeName,
    storeSubtitle: subtitle,
    invoiceNo: invoiceNo,
    dateTime: formatCairoTimestamp(nowUtc.toUtc().millisecondsSinceEpoch),
    cashierName: cashierName,
    lines: const <ReceiptLine>[
      ReceiptLine(
        name: 'صنف اختبار طباعة 58 مم',
        quantityMilli: 1000,
        unitPricePiastres: lineTotal,
        lineTotalPiastres: lineTotal,
      ),
    ],
    subtotalPiastres: lineTotal,
    vatPiastres: vatPiastres,
    totalPiastres: total,
    paidPiastres: total,
    changePiastres: 0,
    footer: footer,
    qrData: 'tashil://test/$invoiceNo',
  );
}

/// Prints a test receipt using the Step 04b renderer + [ReceiptPrinter]
/// boundary and records PII-free telemetry.
Future<PrintJobMetrics> runSettingsTestPrint(
  WidgetRef ref, {
  required CompanyProfileView? company,
}) async {
  final renderer = ref.read(receiptRendererProvider);
  final printer = ref.read(receiptPrinterProvider);
  final telemetry = ref.read(telemetryServiceProvider);
  final identity = ref.read(deviceActivationProvider).identity;
  final cashierName = ref.read(memberSessionProvider).activeMember?.displayName;
  final nowUtc = ref.read(clockProvider)().toUtc();

  final document = buildSettingsTestReceipt(
    company: company,
    invoicePrefix: identity?.invoicePrefix ?? 'OFFLINE',
    nowUtc: nowUtc,
    cashierName: cashierName,
  );

  try {
    final metrics = await renderer.renderAndPrint(
      document: document,
      printer: printer,
    );
    await telemetry.logReceiptPrinted(
      documentType: 'test_receipt',
      attemptCount: 1,
      durationMs: metrics.totalDuration.inMilliseconds,
    );
    return metrics;
  } on PrinterException catch (error) {
    await telemetry.logPrintFailed(
      documentType: 'test_receipt',
      errorCode: error.status.name.toUpperCase(),
      attemptCount: 1,
    );
    rethrow;
  }
}
