import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/design/widgets/voucher_receipt_preview.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';

/// Outcome of printing a 58mm thermal voucher receipt (`TAS2-46`).
@immutable
class VoucherPrintResult {
  const new({required this.succeeded, this.printerStatus, this.errorMessageAr});

  const factory ok({ReceiptPrinterStatus? status}) = _VoucherPrintOk;

  final bool succeeded;
  final ReceiptPrinterStatus? printerStatus;
  final String? errorMessageAr;
}

class _VoucherPrintOk extends VoucherPrintResult {
  const new({ReceiptPrinterStatus? status})
    : super(
        succeeded: true,
        printerStatus: status ?? ReceiptPrinterStatus.ready,
      );
}

/// Non-throwing 58mm thermal slip printer for customer receipts & supplier
/// payment vouchers (`AGENTS.md` Rule #10: Commit, then print).
class VoucherPrinterService {
  const new({
    required this.renderer,
    required this.printer,
    this.settingsRepository,
  });

  final ReceiptRenderer renderer;
  final ReceiptPrinter printer;
  final LocalSettingsRepository? settingsRepository;

  Future<VoucherPrintDocument> buildDocument(
    CommittedVoucher voucher, {
    bool isCopy = false,
  }) async {
    var storeName = 'تسهيل';
    String? branchName;
    String? storePhone;
    String? footer;
    if (settingsRepository != null) {
      try {
        final profile = await settingsRepository!
            .watchCompanyProfile(branchId: voucher.branchId)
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
        // Fallback to default shop header if profile is not synced yet.
      }
    }
    return VoucherPrintDocument(
      voucher: voucher,
      storeName: storeName,
      branchName: branchName,
      storePhone: storePhone,
      footer: footer,
      isCopy: isCopy,
    );
  }

  Future<VoucherPrintResult> printVoucher(
    CommittedVoucher voucher, {
    bool isCopy = false,
  }) async {
    try {
      final status = await printer.status();
      if (status != ReceiptPrinterStatus.ready) {
        return VoucherPrintResult(
          succeeded: false,
          printerStatus: status,
          errorMessageAr: 'الطابعة غير جاهزة: ${status.labelAr}',
        );
      }
      final doc = await buildDocument(voucher, isCopy: isCopy);
      final raster = await renderer.renderWidget(
        VoucherReceiptPreview(document: doc),
      );
      await printer.printBitmap(raster.pngBytes);
      await printer.feed();
      await printer.cut();
      return VoucherPrintResult.ok(status: status);
    } on PrinterException catch (e) {
      return VoucherPrintResult(
        succeeded: false,
        printerStatus: e.status,
        errorMessageAr: e.messageAr,
      );
    } on Object {
      return const VoucherPrintResult(
        succeeded: false,
        errorMessageAr: 'تعذّر طباعة إيصال السند. يمكنك إعادة المحاولة.',
      );
    }
  }
}
