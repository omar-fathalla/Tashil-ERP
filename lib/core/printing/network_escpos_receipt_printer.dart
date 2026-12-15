import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:tashil_erp/core/printing/escpos_raster_encoder.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';

typedef EscPosSocketConnector = Future<Socket> Function(
  String host,
  int port, {
  Duration? timeout,
});

/// Dev-only TCP ESC/POS [ReceiptPrinter] transport for testing real bitmap
/// receipts on Android emulators against the local fake 58mm thermal printer
/// (`TAS2-114`).
///
/// Production builds NEVER select this transport; `receiptPrinterProvider`
/// gates it strictly on `isDevFlavorProvider && TASHIL_PRINTER == 'network'`.
class NetworkEscPosReceiptPrinter implements ReceiptPrinter {
  const new({
    required this.host,
    required this.port,
    this.connectTimeout = const Duration(seconds: 3),
    this.statusTimeout = const Duration(seconds: 1),
    this.encodeRaster = encodePngToEscPosRaster,
    this.connectSocket = _defaultConnectSocket,
  });

  final String host;
  final int port;
  final Duration connectTimeout;
  final Duration statusTimeout;
  final Future<Uint8List> Function(Uint8List pngBytes) encodeRaster;
  final EscPosSocketConnector connectSocket;

  static Future<Socket> _defaultConnectSocket(
    String host,
    int port, {
    Duration? timeout,
  }) => Socket.connect(host, port, timeout: timeout);

  @override
  Future<ReceiptPrinterStatus> status() async {
    Socket? socket;
    try {
      socket = await connectSocket(host, port, timeout: statusTimeout);
      await socket.close().timeout(statusTimeout);
      return ReceiptPrinterStatus.ready;
    } on Object {
      socket?.destroy();
      return ReceiptPrinterStatus.offline;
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

    final Uint8List escPosBytes;
    try {
      escPosBytes = await encodeRaster(pngBytes);
    } on Object catch (error) {
      throw PrinterException(
        status: ReceiptPrinterStatus.error,
        messageAr: 'تعذر تجهيز صورة الإيصال للطباعة',
        retryable: false,
        cause: error,
      );
    }

    await _sendBytes(escPosBytes);
  }

  @override
  Future<void> feed({int lines = 3}) async {
    if (lines <= 0) return;
    await _sendBytes(escPosFeedBytes(lines));
  }

  @override
  Future<void> cut() async {
    await _sendBytes(Uint8List.fromList(escPosCutBytes));
  }

  Future<void> _sendBytes(Uint8List payload) async {
    Socket? socket;
    try {
      socket = await connectSocket(host, port, timeout: connectTimeout)
        ..add(payload);
      await socket.flush().timeout(connectTimeout);
      await socket.close().timeout(connectTimeout);
    } on SocketException catch (error) {
      socket?.destroy();
      throw PrinterException(
        status: ReceiptPrinterStatus.offline,
        messageAr: 'تعذر الاتصال بالطابعة الشبكية ($host:$port)',
        cause: error,
      );
    } on TimeoutException catch (error) {
      socket?.destroy();
      throw PrinterException(
        status: ReceiptPrinterStatus.offline,
        messageAr: 'انتهت مهلة الاتصال بالطابعة الشبكية ($host:$port)',
        cause: error,
      );
    } on OSError catch (error) {
      socket?.destroy();
      throw PrinterException(
        status: ReceiptPrinterStatus.offline,
        messageAr: 'تعذر الاتصال بالطابعة الشبكية ($host:$port)',
        cause: error,
      );
    }
  }
}
