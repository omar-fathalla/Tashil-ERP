import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/eta/eta_qr_helper.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_receipt_builder.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

/// Outcome of a 58mm sale receipt print or reprint operation (`TAS2-24`).
enum SaleReceiptPrintOutcome {
  /// Bitmap was rendered and transferred to the 58mm thermal printer.
  printed,

  /// Initial auto-print was skipped because `local_settings.auto_print_receipt`
  /// is disabled; manual printing remains available.
  skippedAutoPrint,

  /// Printer was not ready (e.g. out of paper, cover open, overheat, offline)
  /// or rendering/printing failed; the committed sale stays safely saved.
  failed,
}

/// Structured, non-throwing result returned by [SaleReceiptPrinterService].
@immutable
class SaleReceiptPrintResult {
  const new({
    required this.outcome,
    required this.isCopy,
    this.document,
    this.metrics,
    this.printerStatus,
    this.errorMessageAr,
    this.retryable = true,
  });

  final SaleReceiptPrintOutcome outcome;
  final bool isCopy;
  final ReceiptDocument? document;
  final PrintJobMetrics? metrics;
  final ReceiptPrinterStatus? printerStatus;
  final String? errorMessageAr;
  final bool retryable;

  bool get isPrinted => outcome == SaleReceiptPrintOutcome.printed;
  bool get isSkippedAutoPrint =>
      outcome == SaleReceiptPrintOutcome.skippedAutoPrint;
  bool get isFailed => outcome == SaleReceiptPrintOutcome.failed;
}

/// Dedicated 58mm thermal sale receipt builder, pre-flight printer checker,
/// and reprint service (`TAS2-24`, `AGENTS.md` Rule #10: Commit, then print).
///
/// Guarantees:
/// - Always reads immutable snapshots from [CommittedSale] and resolves the
///   original cashier's `displayName` from Drift `members` (`sale.createdBy`)
///   so reprinting old invoices always shows the original cashier and never
///   mutates or duplicates `sales`.
/// - Checks hardware [ReceiptPrinter.status] before rasterizing so
///   out-of-paper, cover-open, overheat, or offline states return a clear
///   Arabic message immediately while the sale remains safely committed in
///   Drift.
/// - Respects `local_settings.auto_print_receipt` when `respectAutoPrint: true`
///   while allowing manual prints / reprints unconditionally.
class SaleReceiptPrinterService {
  const new({
    required this.db,
    required this.salesService,
    required this.settingsRepository,
    required this.renderer,
    required this.printer,
    this.telemetry,
  });

  final AppDatabase db;
  final SalesService salesService;
  final LocalSettingsRepository settingsRepository;
  final ReceiptRenderer renderer;
  final ReceiptPrinter printer;
  final TelemetryService? telemetry;

  /// Checks current 58mm printer hardware status without throwing.
  Future<ReceiptPrinterStatus> checkPrinterStatus() async {
    try {
      return await printer.status();
    } on Object {
      return ReceiptPrinterStatus.offline;
    }
  }

  /// Resolves store/branch metadata and original cashier name from Drift and
  /// constructs the pixel-identical 58mm [ReceiptDocument] for [sale].
  Future<ReceiptDocument> buildDocumentForSale(
    CommittedSale sale, {
    bool isCopy = false,
    String? fallbackCashierName,
  }) async {
    CompanyProfileView? company;
    try {
      company = await settingsRepository
          .watchCompanyProfile(branchId: sale.branchId)
          .first;
    } on Object {
      company = null;
    }

    final cashierName =
        await _resolveMemberDisplayName(sale.createdBy) ?? fallbackCashierName;
    final etaRow = await _resolveEtaStatus(
      rawNumber: sale.invoiceNo,
      fallbackDocId: sale.id,
    );

    return buildSaleReceiptDocument(
      sale: sale,
      company: company,
      cashierName: cashierName,
      isCopy: isCopy,
      etaStatus: etaRow?.status,
      etaUuid: etaRow?.etaUuid,
      etaQrUrl: etaRow?.qrUrl,
    );
  }

  /// Renders and prints [sale] to the 58mm thermal printer.
  ///
  /// Never throws — always returns a [SaleReceiptPrintResult] so callers can
  /// safely display clear Arabic hardware errors and retry without touching or
  /// duplicating the committed sale.
  Future<SaleReceiptPrintResult> printSale(
    CommittedSale sale, {
    bool isCopy = false,
    bool respectAutoPrint = false,
    int attemptCount = 1,
    String? fallbackCashierName,
  }) async {
    final docType = isCopy ? 'sale_receipt_copy' : 'sale_receipt';

    ReceiptDocument? document;
    try {
      document = await buildDocumentForSale(
        sale,
        isCopy: isCopy,
        fallbackCashierName: fallbackCashierName,
      );

      if (respectAutoPrint) {
        final settings = await settingsRepository.loadSettings();
        if (!settings.autoPrintReceipt) {
          return SaleReceiptPrintResult(
            outcome: SaleReceiptPrintOutcome.skippedAutoPrint,
            isCopy: isCopy,
            document: document,
          );
        }
      }

      // Pre-flight hardware check so out-of-paper / cover-open / offline are
      // reported clearly before rasterizing a 58mm bitmap.
      final status = await checkPrinterStatus();
      if (status != ReceiptPrinterStatus.ready &&
          status != ReceiptPrinterStatus.unknown) {
        _logPrintFailed(
          documentType: docType,
          errorCode: status.name.toUpperCase(),
          attemptCount: attemptCount,
        );
        return SaleReceiptPrintResult(
          outcome: SaleReceiptPrintOutcome.failed,
          isCopy: isCopy,
          document: document,
          printerStatus: status,
          errorMessageAr: status.labelAr,
        );
      }

      final metrics = await renderer.renderAndPrint(
        document: document,
        printer: printer,
      );
      _logReceiptPrinted(
        documentType: docType,
        attemptCount: attemptCount,
        durationMs: metrics.totalDuration.inMilliseconds,
      );
      return SaleReceiptPrintResult(
        outcome: SaleReceiptPrintOutcome.printed,
        isCopy: isCopy,
        document: document,
        metrics: metrics,
        printerStatus: ReceiptPrinterStatus.ready,
      );
    } on PrinterException catch (error) {
      _logPrintFailed(
        documentType: docType,
        errorCode: error.status.name.toUpperCase(),
        attemptCount: attemptCount,
      );
      return SaleReceiptPrintResult(
        outcome: SaleReceiptPrintOutcome.failed,
        isCopy: isCopy,
        document: document,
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
      return SaleReceiptPrintResult(
        outcome: SaleReceiptPrintOutcome.failed,
        isCopy: isCopy,
        document: document,
        printerStatus: ReceiptPrinterStatus.error,
        errorMessageAr: 'تعذّرت طباعة الإيصال. الفاتورة محفوظة ويمكنك الإعادة.',
      );
    }
  }

  /// Loads a previously committed invoice by [saleId] from Drift and prints a
  /// watermarked copy (`نسخة`) without ever mutating or duplicating `sales`
  /// (`TAS2-24` AC #2).
  Future<SaleReceiptPrintResult> reprintSaleById(
    String saleId, {
    int attemptCount = 1,
    String? fallbackCashierName,
  }) async {
    try {
      final sale = await salesService.getSaleById(saleId);
      if (sale == null) {
        return const SaleReceiptPrintResult(
          outcome: SaleReceiptPrintOutcome.failed,
          isCopy: true,
          printerStatus: ReceiptPrinterStatus.error,
          errorMessageAr: 'لم يتم العثور على الفاتورة المطلوبة لإعادة الطباعة.',
          retryable: false,
        );
      }
      return await printSale(
        sale,
        isCopy: true,
        attemptCount: attemptCount,
        fallbackCashierName: fallbackCashierName,
      );
    } on Object {
      return const SaleReceiptPrintResult(
        outcome: SaleReceiptPrintOutcome.failed,
        isCopy: true,
        printerStatus: ReceiptPrinterStatus.error,
        errorMessageAr: 'تعذّر تحميل بيانات الفاتورة لإعادة الطباعة.',
      );
    }
  }

  /// Builds a 58mm thermal [ReceiptDocument] for a committed sale void or
  /// partial return (`TAS2-34`).
  Future<ReceiptDocument> buildDocumentForReturn(
    CommittedSaleReturn saleReturn, {
    bool isCopy = false,
    String? fallbackCashierName,
  }) async {
    CompanyProfileView? company;
    try {
      company = await settingsRepository
          .watchCompanyProfile(branchId: saleReturn.branchId)
          .first;
    } on Object {
      company = null;
    }

    final cashierName =
        await _resolveMemberDisplayName(saleReturn.createdBy) ??
        fallbackCashierName;
    final etaRow = await _resolveEtaStatus(
      rawNumber: saleReturn.returnNo,
      fallbackDocId: saleReturn.id,
    );

    return buildSaleReturnReceiptDocument(
      saleReturn: saleReturn,
      company: company,
      cashierName: cashierName,
      isCopy: isCopy,
      etaStatus: etaRow?.status,
      etaUuid: etaRow?.etaUuid,
      etaQrUrl: etaRow?.qrUrl,
    );
  }

  /// Renders and prints a committed sale return receipt to the 58mm thermal
  /// printer (`TAS2-34` AC #4, `AGENTS.md` Rule #10). Never throws.
  Future<SaleReceiptPrintResult> printSaleReturn(
    CommittedSaleReturn saleReturn, {
    bool isCopy = false,
    int attemptCount = 1,
    String? fallbackCashierName,
  }) async {
    final docType = isCopy ? 'sale_return_receipt_copy' : 'sale_return_receipt';
    ReceiptDocument? document;
    try {
      document = await buildDocumentForReturn(
        saleReturn,
        isCopy: isCopy,
        fallbackCashierName: fallbackCashierName,
      );

      final status = await checkPrinterStatus();
      if (status != ReceiptPrinterStatus.ready &&
          status != ReceiptPrinterStatus.unknown) {
        _logPrintFailed(
          documentType: docType,
          errorCode: status.name.toUpperCase(),
          attemptCount: attemptCount,
        );
        return SaleReceiptPrintResult(
          outcome: SaleReceiptPrintOutcome.failed,
          isCopy: isCopy,
          document: document,
          printerStatus: status,
          errorMessageAr: status.labelAr,
        );
      }

      final metrics = await renderer.renderAndPrint(
        document: document,
        printer: printer,
      );
      _logReceiptPrinted(
        documentType: docType,
        attemptCount: attemptCount,
        durationMs: metrics.totalDuration.inMilliseconds,
      );
      return SaleReceiptPrintResult(
        outcome: SaleReceiptPrintOutcome.printed,
        isCopy: isCopy,
        document: document,
        metrics: metrics,
        printerStatus: ReceiptPrinterStatus.ready,
      );
    } on PrinterException catch (error) {
      _logPrintFailed(
        documentType: docType,
        errorCode: error.status.name.toUpperCase(),
        attemptCount: attemptCount,
      );
      return SaleReceiptPrintResult(
        outcome: SaleReceiptPrintOutcome.failed,
        isCopy: isCopy,
        document: document,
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
      return SaleReceiptPrintResult(
        outcome: SaleReceiptPrintOutcome.failed,
        isCopy: isCopy,
        document: document,
        printerStatus: ReceiptPrinterStatus.error,
        errorMessageAr:
            'تعذّرت طباعة إيصال المرتجع. المرتجع محفوظ ويمكنك الإعادة.',
      );
    }
  }

  Future<EtaReceiptStatusRow?> _resolveEtaStatus({
    required String rawNumber,
    required String fallbackDocId,
  }) async {
    try {
      final internalId = sanitizeEtaInternalId(rawNumber, fallbackDocId);
      final row = await (db.select(
        db.etaReceiptStatus,
      )..where((t) => t.internalId.equals(internalId))).getSingleOrNull();
      if (row == null || !isPrintableEtaStatus(row.status)) {
        return null;
      }
      return row;
    } on Object {
      return null;
    }
  }

  Future<String?> _resolveMemberDisplayName(String memberId) async {
    try {
      final row = await (db.select(
        db.members,
      )..where((t) => t.id.equals(memberId))).getSingleOrNull();
      final name = row?.displayName.trim();
      if (name != null && name.isNotEmpty) return name;
      return null;
    } on Object {
      return null;
    }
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
      // Telemetry failure must never impact receipt printing.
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
