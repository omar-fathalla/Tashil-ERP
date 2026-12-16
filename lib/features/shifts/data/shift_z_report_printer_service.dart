import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/widgets/z_report_preview.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';

/// Outcome of a 58mm Z-Report thermal print or reprint (`TAS2-45`).
enum ShiftZReportPrintOutcome {
  /// 384px bitmap was rendered and sent to the 58mm thermal printer.
  printed,

  /// Printer was not ready (out of paper, cover open, overheat, offline) or
  /// rendering/printing failed; the committed shift close stays safely saved.
  failed,
}

/// Structured, non-throwing result returned by [ShiftZReportPrinterService].
@immutable
class ShiftZReportPrintResult {
  const new({
    required this.outcome,
    required this.isCopy,
    this.bitmapSent = false,
    this.report,
    this.metrics,
    this.printerStatus,
    this.errorMessageAr,
    this.retryable = true,
  });

  final ShiftZReportPrintOutcome outcome;
  final bool isCopy;

  /// Whether [ReceiptPrinter.printBitmap] completed before any post-print
  /// failure (such as [ReceiptPrinter.feed] or [ReceiptPrinter.cut]). When
  /// `true`, the original slip has already been printed and any subsequent
  /// retry must be watermarked as a copy (`نسخة`).
  final bool bitmapSent;
  final ShiftZReportData? report;
  final PrintJobMetrics? metrics;
  final ReceiptPrinterStatus? printerStatus;
  final String? errorMessageAr;
  final bool retryable;

  bool get isPrinted => outcome == ShiftZReportPrintOutcome.printed;
  bool get isFailed => outcome == ShiftZReportPrintOutcome.failed;
}

/// Dedicated 58mm end-of-shift Z-Report builder & thermal printing service
/// (`TAS2-45`, `AGENTS.md` Rule #10: Commit, then print).
///
/// Guarantees:
/// - Always reads immutable Drift documents (`shifts`, `shiftCloses`, `sales`,
///   `saleReturns`, `cashMovements`) — never mutates or duplicates a closed
///   shift on print or reprint.
/// - Checks hardware [ReceiptPrinter.status] before rasterizing so
///   out-of-paper / cover-open / offline errors return clear Arabic messages
///   while the shift close remains safely committed.
/// - Marks a shift's original Z-Report as printed as soon as
///   [ReceiptPrinter.printBitmap] succeeds, so if a post-print step (`feed` or
///   `cut`) fails, any retry prints as a `نسخة` copy rather than a second
///   original.
class ShiftZReportPrinterService {
  new({
    required this.shiftService,
    required this.settingsRepository,
    required this.renderer,
    required this.printer,
    this.telemetry,
  });

  final ShiftService shiftService;
  final LocalSettingsRepository settingsRepository;
  final ReceiptRenderer renderer;
  final ReceiptPrinter printer;
  final TelemetryService? telemetry;

  final Set<String> _printedOriginalShiftIds = <String>{};

  /// Whether an original Z-Report bitmap has already been sent to the printer
  /// for [shiftId] during this session.
  bool hasSentOriginalForShift(String shiftId) =>
      _printedOriginalShiftIds.contains(shiftId);

  /// Checks current 58mm printer hardware status without throwing.
  Future<ReceiptPrinterStatus> checkPrinterStatus() async {
    try {
      return await printer.status();
    } on Object {
      return ReceiptPrinterStatus.offline;
    }
  }

  /// Loads store/branch profile and aggregates all immutable documents for
  /// [shiftId] into a [ShiftZReportData].
  Future<ShiftZReportData> buildReportForShiftId(
    String shiftId, {
    required String branchId,
    bool isCopy = false,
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
    final report = await shiftService.buildZReportData(
      shiftId,
      storeName: storeName,
      storeSubtitle: storeSubtitle,
      isCopy: isCopy,
    );
    return report;
  }

  /// Builds the exact 384px monochrome [ShiftZReportPreview] widget rendered
  /// both on-screen and offscreen to the 58mm thermal printer.
  static ShiftZReportPreview buildPreviewWidget(ShiftZReportData report) {
    final shift = report.shift;
    final summary = report.summary;

    final denomEntries =
        shift.denominations.entries
            .where((e) => e.key > 0 && e.value > 0)
            .toList()
          ..sort((a, b) => b.key.compareTo(a.key));

    return ShiftZReportPreview(
      storeName: report.storeName,
      storeSubtitle: report.storeSubtitle,
      reportNo: report.reportNo,
      cashierName: shift.cashierName,
      closedByName: report.closedByName,
      openedAtLabel: formatCairoTimestamp(shift.openedAtMs),
      closedAtLabel: shift.closedAtMs != null
          ? formatCairoTimestamp(shift.closedAtMs!)
          : 'مفتوحة',
      salesCount: summary.salesCount,
      cashSalesNetPiastres: summary.cashSalesNet,
      cardSalesPiastres: summary.cardSales,
      walletSalesPiastres: summary.walletSales,
      creditSalesPiastres: summary.creditSales,
      grossSalesPiastres: summary.grossSales,
      discountsTotalPiastres: summary.discountsTotal,
      returnsCount: summary.returnsCount,
      cashRefundsPiastres: summary.cashRefunds,
      cardRefundsPiastres: summary.cardRefunds,
      walletRefundsPiastres: summary.walletRefunds,
      creditRefundsPiastres: summary.creditRefunds,
      totalRefundsPiastres: summary.totalRefunds,
      netSalesPiastres: summary.netSales,
      taxTotalPiastres: summary.taxTotal,
      cashExpensesPiastres: summary.cashExpenses,
      cashInPiastres: summary.cashIn,
      cashOutPiastres: summary.cashOut,
      cashInCount: summary.cashInCount,
      cashOutCount: summary.cashOutCount,
      openingCashPiastres: shift.openingCash,
      expectedCashPiastres: report.expectedCash,
      countedCashPiastres: report.countedCash,
      differencePiastres: report.difference,
      movements: [
        for (final m in report.movements)
          ZReportMovementLine(
            isCashOut: m.type == CashMovementType.cashOut,
            reason: m.reason,
            amountPiastres: m.amount,
          ),
      ],
      denominations: [
        for (final e in denomEntries)
          ZReportDenominationLine(denominationPiastres: e.key, count: e.value),
      ],
      notes: shift.closeNotes,
      isCopy: report.isCopy,
    );
  }

  /// Renders and prints the 58mm Z-Report for [shift] (`TAS2-45` AC #1 & #2).
  ///
  /// Never throws — always returns a [ShiftZReportPrintResult] so a printer
  /// failure never loses or duplicates a committed shift close.
  Future<ShiftZReportPrintResult> printZReport(
    ShiftView shift, {
    bool isCopy = false,
    int attemptCount = 1,
    ShiftZReportData? prebuiltReport,
  }) async {
    final effectiveIsCopy =
        isCopy || _printedOriginalShiftIds.contains(shift.id);
    final docType = effectiveIsCopy ? 'z_report_copy' : 'z_report';
    ShiftZReportData? report;
    var bitmapSent = false;
    try {
      report = prebuiltReport != null
          ? prebuiltReport.copyWith(isCopy: effectiveIsCopy)
          : await buildReportForShiftId(
              shift.id,
              branchId: shift.branchId,
              isCopy: effectiveIsCopy,
            );

      final status = await checkPrinterStatus();
      if (status != ReceiptPrinterStatus.ready &&
          status != ReceiptPrinterStatus.unknown) {
        _logPrintFailed(
          documentType: docType,
          errorCode: status.name.toUpperCase(),
          attemptCount: attemptCount,
        );
        return ShiftZReportPrintResult(
          outcome: ShiftZReportPrintOutcome.failed,
          isCopy: effectiveIsCopy,
          report: report,
          printerStatus: status,
          errorMessageAr: status.labelAr,
        );
      }

      final widget = buildPreviewWidget(report);
      final raster = await renderer.renderWidget(widget);
      if (raster.widthPx != ReceiptRenderer.expectedWidthPx) {
        throw StateError(
          'Expected ${ReceiptRenderer.expectedWidthPx}px Z-Report bitmap, '
          'got ${raster.widthPx}px.',
        );
      }

      final printWatch = Stopwatch()..start();
      await printer.printBitmap(raster.pngBytes);
      bitmapSent = true;
      _printedOriginalShiftIds.add(shift.id);
      await printer.feed();
      await printer.cut();
      printWatch.stop();

      final metrics = PrintJobMetrics(
        renderDuration: raster.renderDuration,
        printDuration: printWatch.elapsed,
        bitmapBytes: raster.pngBytes.length,
        widthPx: raster.widthPx,
        heightPx: raster.heightPx,
      );
      _logReceiptPrinted(
        documentType: docType,
        attemptCount: attemptCount,
        durationMs: metrics.totalDuration.inMilliseconds,
      );
      return ShiftZReportPrintResult(
        outcome: ShiftZReportPrintOutcome.printed,
        isCopy: effectiveIsCopy,
        bitmapSent: true,
        report: report,
        metrics: metrics,
        printerStatus: ReceiptPrinterStatus.ready,
      );
    } on PrinterException catch (error) {
      _logPrintFailed(
        documentType: docType,
        errorCode: error.status.name.toUpperCase(),
        attemptCount: attemptCount,
      );
      return ShiftZReportPrintResult(
        outcome: ShiftZReportPrintOutcome.failed,
        isCopy: effectiveIsCopy,
        bitmapSent: bitmapSent,
        report: report,
        printerStatus: error.status,
        errorMessageAr: error.messageAr,
        retryable: error.retryable,
      );
    } on Object {
      _logPrintFailed(
        documentType: docType,
        errorCode: 'RENDER_OR_PRINT_ERROR',
        attemptCount: attemptCount,
      );
      return ShiftZReportPrintResult(
        outcome: ShiftZReportPrintOutcome.failed,
        isCopy: effectiveIsCopy,
        bitmapSent: bitmapSent,
        report: report,
        printerStatus: ReceiptPrinterStatus.error,
        errorMessageAr:
            'تعذّرت طباعة تقرير Z. قفل الوردية محفوظ ويمكنك الإعادة.',
      );
    }
  }

  /// Loads a previously closed shift by [shiftId] and prints a watermarked
  /// `نسخة` Z-Report copy (`TAS2-45` AC #1 & #3).
  Future<ShiftZReportPrintResult> reprintZReportByShiftId(
    String shiftId, {
    int attemptCount = 1,
  }) async {
    try {
      final shift = await shiftService.getShiftById(shiftId);
      if (shift == null || !shift.isClosed) {
        return const ShiftZReportPrintResult(
          outcome: ShiftZReportPrintOutcome.failed,
          isCopy: true,
          printerStatus: ReceiptPrinterStatus.error,
          errorMessageAr: 'لم يتم العثور على الوردية المغلقة لإعادة الطباعة.',
          retryable: false,
        );
      }
      return await printZReport(
        shift,
        isCopy: true,
        attemptCount: attemptCount,
      );
    } on Object {
      return const ShiftZReportPrintResult(
        outcome: ShiftZReportPrintOutcome.failed,
        isCopy: true,
        printerStatus: ReceiptPrinterStatus.error,
        errorMessageAr: 'تعذّر تحميل بيانات الوردية لإعادة الطباعة.',
      );
    }
  }

  static String _resolveStoreName(CompanyProfileView? company) {
    final trade = company?.tradeName.trim();
    if (trade != null && trade.isNotEmpty) return trade;
    final legal = company?.legalName.trim();
    if (legal != null && legal.isNotEmpty) return legal;
    return 'تسهيل';
  }

  static String? _resolveStoreSubtitle(CompanyProfileView? company) {
    if (company == null) return null;
    final parts = <String>[];
    final branch = company.branchName?.trim();
    if (branch != null && branch.isNotEmpty) parts.add(branch);
    final taxReg = company.taxRegistrationNo?.trim();
    if (taxReg != null && taxReg.isNotEmpty) parts.add('ض.ر $taxReg');
    if (parts.isEmpty) return null;
    return parts.join(' · ');
  }

  void _logReceiptPrinted({
    required String documentType,
    required int attemptCount,
    required int durationMs,
  }) {
    final sink = telemetry;
    if (sink == null) return;
    try {
      sink
          .logReceiptPrinted(
            documentType: documentType,
            attemptCount: attemptCount,
            durationMs: durationMs,
          )
          .ignore();
    } on Object {
      // Telemetry failure must never impact printing.
    }
  }

  void _logPrintFailed({
    required String documentType,
    required String errorCode,
    required int attemptCount,
  }) {
    final sink = telemetry;
    if (sink == null) return;
    try {
      sink
          .logPrintFailed(
            documentType: documentType,
            errorCode: errorCode,
            attemptCount: attemptCount,
          )
          .ignore();
    } on Object {
      // Telemetry failure must never impact error handling.
    }
  }
}
