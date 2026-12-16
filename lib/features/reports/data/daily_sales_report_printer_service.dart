import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/widgets/daily_sales_report_preview.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

/// Outcome of printing the 58mm Daily Sales Report slip (`TAS2-26`).
enum DailySalesPrintOutcome { printed, failed }

/// Non-throwing print result returned by [DailySalesReportPrinterService].
@immutable
class DailySalesPrintResult {
  const new({
    required this.outcome,
    this.document,
    this.metrics,
    this.printerStatus,
    this.errorMessageAr,
  });

  final DailySalesPrintOutcome outcome;
  final DailySalesPrintDocument? document;
  final PrintJobMetrics? metrics;
  final ReceiptPrinterStatus? printerStatus;
  final String? errorMessageAr;

  bool get isPrinted => outcome == DailySalesPrintOutcome.printed;
  bool get isFailed => outcome == DailySalesPrintOutcome.failed;
}

/// Builds and prints the 58mm thermal Daily Sales Report slip (`TAS2-26`).
class DailySalesReportPrinterService {
  const new({
    required this.settingsRepository,
    required this.renderer,
    required this.printer,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final LocalSettingsRepository settingsRepository;
  final ReceiptRenderer renderer;
  final ReceiptPrinter printer;
  final DateTime Function() _now;

  /// Builds a [DailySalesPrintDocument] with store/branch metadata.
  Future<DailySalesPrintDocument> buildDocument({
    required DailySalesReportData report,
    required String branchId,
    String? printedByName,
    bool includeProfit = false,
  }) async {
    CompanyProfileView? company;
    try {
      company = await settingsRepository
          .watchCompanyProfile(branchId: branchId)
          .first;
    } on Object {
      company = null;
    }

    final storeName = _resolveStoreName(company);
    final storeSubtitle = _resolveStoreSubtitle(company);
    final branchName = company?.branchName?.trim().isNotEmpty == true
        ? company!.branchName!.trim()
        : null;

    return DailySalesPrintDocument(
      report: report,
      storeName: storeName,
      storeSubtitle: storeSubtitle,
      branchName: branchName,
      printedByName: printedByName,
      printedAtLabel: formatCairoTimestamp(
        _now().toUtc().millisecondsSinceEpoch,
      ),
      includeProfit: includeProfit,
    );
  }

  /// Checks 58mm printer hardware status, rasterizes [DailySalesReportPreview]
  /// at 384px, and sends it to the thermal printer.
  Future<DailySalesPrintResult> printReport({
    required DailySalesReportData report,
    required String branchId,
    String? printedByName,
    bool includeProfit = false,
  }) async {
    final doc = await buildDocument(
      report: report,
      branchId: branchId,
      printedByName: printedByName,
      includeProfit: includeProfit,
    );

    final ReceiptPrinterStatus status;
    try {
      status = await printer.status();
    } on Object {
      return DailySalesPrintResult(
        outcome: DailySalesPrintOutcome.failed,
        document: doc,
        printerStatus: ReceiptPrinterStatus.offline,
        errorMessageAr: ReceiptPrinterStatus.offline.labelAr,
      );
    }

    if (status != ReceiptPrinterStatus.ready &&
        status != ReceiptPrinterStatus.unknown) {
      return DailySalesPrintResult(
        outcome: DailySalesPrintOutcome.failed,
        document: doc,
        printerStatus: status,
        errorMessageAr: status.labelAr,
      );
    }

    try {
      final raster = await renderer.renderWidget(
        DailySalesReportPreview(document: doc),
      );
      final printWatch = Stopwatch()..start();
      await printer.printBitmap(raster.pngBytes);
      await printer.feed();
      await printer.cut();
      printWatch.stop();

      return DailySalesPrintResult(
        outcome: DailySalesPrintOutcome.printed,
        document: doc,
        printerStatus: ReceiptPrinterStatus.ready,
        metrics: PrintJobMetrics(
          renderDuration: raster.renderDuration,
          printDuration: printWatch.elapsed,
          bitmapBytes: raster.pngBytes.length,
          widthPx: raster.widthPx,
          heightPx: raster.heightPx,
        ),
      );
    } on PrinterException catch (error) {
      return DailySalesPrintResult(
        outcome: DailySalesPrintOutcome.failed,
        document: doc,
        printerStatus: error.status,
        errorMessageAr: error.status.labelAr,
      );
    } on Object {
      return DailySalesPrintResult(
        outcome: DailySalesPrintOutcome.failed,
        document: doc,
        printerStatus: ReceiptPrinterStatus.error,
        errorMessageAr: 'تعذر طباعة التقرير على الطابعة الحرارية.',
      );
    }
  }
}

String _resolveStoreName(CompanyProfileView? company) {
  final trade = company?.tradeName.trim() ?? '';
  if (trade.isNotEmpty) return trade;
  final legal = company?.legalName.trim() ?? '';
  if (legal.isNotEmpty) return legal;
  return 'تسهيل ERP';
}

String? _resolveStoreSubtitle(CompanyProfileView? company) {
  final header = company?.receiptHeader?.trim() ?? '';
  if (header.isNotEmpty) return header;
  return null;
}
