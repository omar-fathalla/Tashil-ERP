import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/design/widgets/party_statement_preview.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/credit/domain/account_statement_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';

/// Outcome of printing a 58mm thermal account statement (`TAS2-47`).
@immutable
class PartyStatementPrintResult {
  const new({required this.succeeded, this.printerStatus, this.errorMessageAr});

  const factory ok({ReceiptPrinterStatus? status}) = _StatementPrintOk;

  final bool succeeded;
  final ReceiptPrinterStatus? printerStatus;
  final String? errorMessageAr;
}

class _StatementPrintOk extends PartyStatementPrintResult {
  const new({ReceiptPrinterStatus? status})
    : super(
        succeeded: true,
        printerStatus: status ?? ReceiptPrinterStatus.ready,
      );
}

/// Non-throwing 58mm thermal printer service for customer/supplier account
/// statements (`TAS2-47`, `docs/plan/steps/13-credit.md`).
class PartyStatementPrinterService {
  const new({
    required this.renderer,
    required this.printer,
    this.settingsRepository,
    this.now,
  });

  final ReceiptRenderer renderer;
  final ReceiptPrinter printer;
  final LocalSettingsRepository? settingsRepository;
  final DateTime Function()? now;

  Future<PartyStatementPrintDocument> buildDocument(
    PartyAccountStatement statement, {
    String? branchId,
  }) async {
    var storeName = 'تسهيل';
    String? branchName;
    String? storePhone;
    String? footer;
    if (settingsRepository != null) {
      try {
        final profile = await settingsRepository!
            .watchCompanyProfile(branchId: branchId)
            .first;
        if (profile != null) {
          if (profile.tradeName.trim().isNotEmpty) {
            storeName = profile.tradeName.trim();
          }
          branchName = profile.branchName;
          storePhone = profile.branchPhone;
          footer = profile.receiptFooter;
        }
      } on Object {
        // Fallback to default header if profile is not synced yet.
      }
    }
    return PartyStatementPrintDocument(
      statement: statement,
      storeName: storeName,
      branchName: branchName,
      storePhone: storePhone,
      footer: footer,
      printedAtMs: (now ?? DateTime.now)().toUtc().millisecondsSinceEpoch,
    );
  }

  Future<PartyStatementPrintResult> printStatement(
    PartyAccountStatement statement, {
    String? branchId,
  }) async {
    try {
      final status = await printer.status();
      if (status != ReceiptPrinterStatus.ready) {
        return PartyStatementPrintResult(
          succeeded: false,
          printerStatus: status,
          errorMessageAr: 'الطابعة غير جاهزة: ${status.labelAr}',
        );
      }
      final doc = await buildDocument(statement, branchId: branchId);
      final raster = await renderer.renderWidget(
        PartyStatementPreview(document: doc),
      );
      await printer.printBitmap(raster.pngBytes);
      await printer.feed();
      await printer.cut();
      return PartyStatementPrintResult.ok(status: status);
    } on PrinterException catch (e) {
      return PartyStatementPrintResult(
        succeeded: false,
        printerStatus: e.status,
        errorMessageAr: e.messageAr,
      );
    } on Object {
      return const PartyStatementPrintResult(
        succeeded: false,
        errorMessageAr: 'تعذّر طباعة كشف الحساب. يمكنك إعادة المحاولة.',
      );
    }
  }
}
