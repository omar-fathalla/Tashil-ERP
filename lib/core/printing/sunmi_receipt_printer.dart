import 'package:flutter/services.dart';
import 'package:sunmi_printer_plus/sunmi_printer_plus.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';

/// [ReceiptPrinter] backed by `sunmi_printer_plus` (`PrinterSdk` on SUNMI V3).
///
/// Accepts optional delegates for unit testing the status mapping and error
/// handling paths without binding an Android platform channel.
class SunmiReceiptPrinter implements ReceiptPrinter {
  new({
    Future<String?> Function()? readStatus,
    Future<String?> Function(Uint8List image, SunmiPrintAlign align)? sendImage,
    Future<String?> Function(int times)? sendLineWrap,
    Future<String?> Function()? sendCutPaper,
  }) : _readStatus = readStatus ?? SunmiConfig.getStatus,
       _sendImage = sendImage ?? _defaultSendImage,
       _sendLineWrap = sendLineWrap ?? SunmiPrinter.lineWrap,
       _sendCutPaper = sendCutPaper ?? SunmiPrinter.cutPaper;

  final Future<String?> Function() _readStatus;
  final Future<String?> Function(Uint8List image, SunmiPrintAlign align)
  _sendImage;
  final Future<String?> Function(int times) _sendLineWrap;
  final Future<String?> Function() _sendCutPaper;

  static Future<String?> _defaultSendImage(
    Uint8List image,
    SunmiPrintAlign align,
  ) => SunmiPrinter.printImage(image, align: align);

  /// Maps raw `sunmi_printer_plus` `getStatus()` enum names to
  /// [ReceiptPrinterStatus].
  static ReceiptPrinterStatus parseStatus(String? rawStatus) {
    if (rawStatus == null) return ReceiptPrinterStatus.unknown;
    final normalized = rawStatus.trim().toUpperCase();
    return switch (normalized) {
      'READY' ||
      'NORMAL' ||
      'OK' ||
      'WARN_THERMAL_PAPER' ||
      'WARN_STANDARD_PAPER' ||
      'WARN_SPECIAL_PAPER' ||
      'WARN_PICK_PAPER' ||
      'WARN_CARTRIDGE' => ReceiptPrinterStatus.ready,
      'ERR_PAPER_OUT' || 'OUT_OF_PAPER' => ReceiptPrinterStatus.outOfPaper,
      'ERR_PRINTER_HOT' ||
      'ERR_MOTOR_HOT' ||
      'OVERHEAT' => ReceiptPrinterStatus.overheat,
      'ERR_COVER' ||
      'ERR_COVER_INCOMPLETE' ||
      'COVER_OPEN' => ReceiptPrinterStatus.coverOpen,
      'OFFLINE' || 'COMM' => ReceiptPrinterStatus.offline,
      'UNKNOWN' || '' => ReceiptPrinterStatus.unknown,
      _ when normalized.startsWith('ERR_') => ReceiptPrinterStatus.error,
      _ => ReceiptPrinterStatus.unknown,
    };
  }

  @override
  Future<ReceiptPrinterStatus> status() async {
    try {
      final raw = await _readStatus();
      return parseStatus(raw);
    } on MissingPluginException {
      return ReceiptPrinterStatus.offline;
    } on PlatformException {
      return ReceiptPrinterStatus.error;
    } on Object {
      return ReceiptPrinterStatus.unknown;
    }
  }

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {
    if (pngBytes.isEmpty) {
      throw const PrinterException(
        status: ReceiptPrinterStatus.error,
        messageAr: 'بيانات صورة الإيصال فارغة',
        retryable: false,
      );
    }

    final currentStatus = await status();
    if (currentStatus != ReceiptPrinterStatus.ready &&
        currentStatus != ReceiptPrinterStatus.unknown) {
      throw PrinterException(
        status: currentStatus,
        messageAr: currentStatus.labelAr,
      );
    }

    try {
      final response = await _sendImage(pngBytes, SunmiPrintAlign.CENTER);
      if (response == null) return;
      final normalized = response.trim().toLowerCase();
      if (normalized == 'error' ||
          normalized == 'invalid' ||
          normalized.startsWith('err_')) {
        throw PrinterException(
          status: ReceiptPrinterStatus.error,
          messageAr: 'تعذرت الطباعة على جهاز SUNMI ($response)',
        );
      }
    } on PrinterException {
      rethrow;
    } on PlatformException catch (error) {
      throw PrinterException(
        status: ReceiptPrinterStatus.error,
        messageAr: 'تعذر الاتصال بطابعة SUNMI: ${error.message ?? error.code}',
        cause: error,
      );
    } on MissingPluginException catch (error) {
      throw PrinterException(
        status: ReceiptPrinterStatus.offline,
        messageAr: 'خدمة طباعة SUNMI غير متاحة على هذا الجهاز',
        cause: error,
      );
    }
  }

  @override
  Future<void> feed({int lines = 3}) async {
    if (lines <= 0) return;
    try {
      await _sendLineWrap(lines);
    } on PlatformException catch (error) {
      throw PrinterException(
        status: ReceiptPrinterStatus.error,
        messageAr: 'تعذر سحب الورق: ${error.message ?? error.code}',
        cause: error,
      );
    } on MissingPluginException catch (error) {
      throw PrinterException(
        status: ReceiptPrinterStatus.offline,
        messageAr: 'خدمة طباعة SUNMI غير متاحة على هذا الجهاز',
        cause: error,
      );
    }
  }

  @override
  Future<void> cut() async {
    try {
      await _sendCutPaper();
    } on PlatformException catch (error) {
      throw PrinterException(
        status: ReceiptPrinterStatus.error,
        messageAr: 'تعذر قص الورق: ${error.message ?? error.code}',
        cause: error,
      );
    } on MissingPluginException catch (error) {
      throw PrinterException(
        status: ReceiptPrinterStatus.offline,
        messageAr: 'خدمة طباعة SUNMI غير متاحة على هذا الجهاز',
        cause: error,
      );
    }
  }
}
