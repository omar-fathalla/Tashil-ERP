import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/printing/escpos_raster_encoder.dart';
import 'package:tashil_erp/core/printing/network_escpos_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/printing/sunmi_receipt_printer.dart';
import 'package:tashil_erp/features/printing/presentation/printing_spike_screen.dart';

Future<void> _loadBundledCairo() async {
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/cairo/Cairo-Variable.ttf'));
  await loader.load();
}

Future<Uint8List> _rgbaToPng(
  Uint8List rgba, {
  required int width,
  required int height,
}) async {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  final image = await completer.future;
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
  } finally {
    image.dispose();
  }
}

/// Parsed representation of an ESC/POS raster stream (`ESC @`, `ESC a 1`,
/// followed by one or more `GS v 0` raster blocks).
class _ParsedEscPosRaster {
  const new({required this.blocks});

  final List<({int xBytes, int rows, Uint8List data})> blocks;

  int get totalRows => blocks.fold<int>(0, (sum, b) => sum + b.rows);

  /// Concatenated 1-bit raster rows across all blocks.
  Uint8List get combinedRaster {
    final out = BytesBuilder(copy: false);
    for (final block in blocks) {
      out.add(block.data);
    }
    return out.toBytes();
  }
}

_ParsedEscPosRaster _parseEscPosRasterStream(Uint8List stream) {
  expect(stream.length, greaterThanOrEqualTo(5));
  // ESC @
  expect(stream.sublist(0, 2), equals(const [0x1B, 0x40]));
  // ESC a 1
  expect(stream.sublist(2, 5), equals(const [0x1B, 0x61, 0x01]));

  final blocks = <({int xBytes, int rows, Uint8List data})>[];
  var offset = 5;
  while (offset < stream.length) {
    // GS v 0 0 xL xH yL yH
    expect(
      stream.sublist(offset, offset + 4),
      equals(const [0x1D, 0x76, 0x30, 0x00]),
    );
    final xBytes = stream[offset + 4] | (stream[offset + 5] << 8);
    final rows = stream[offset + 6] | (stream[offset + 7] << 8);
    offset += 8;
    final payloadLen = xBytes * rows;
    expect(offset + payloadLen, lessThanOrEqualTo(stream.length));
    final data = Uint8List.sublistView(stream, offset, offset + payloadLen);
    blocks.add((xBytes: xBytes, rows: rows, data: data));
    offset += payloadLen;
  }
  expect(offset, equals(stream.length));
  return _ParsedEscPosRaster(blocks: blocks);
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 200 && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  if (!condition()) {
    throw StateError('Timed out waiting for async print completion.');
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadBundledCairo();
  });

  group('escpos_raster_encoder', () {
    test('encodes known 16x2 pattern with exact header, MSB-first bit order, '
        'luma threshold 128, and white-paper alpha compositing', () async {
      // 16x2 RGBA image.
      // Row 0 bits:
      //   byte 0 = 10101010 (0xAA): alternating black/white pixels
      //   byte 1 = 11000011 (0xC3): 2 black, 4 white, 2 black
      // Row 1 bits:
      //   pixel 0: gray 127 (< 128) -> black (1)
      //   pixel 1: gray 128 (>= 128) -> white (0)
      //   pixel 2: pure black with alpha 0 -> composites to white (0)
      //   pixel 3: pure black with alpha 200 -> composites to ~55 (< 128) -> 1
      //   pixel 4: red (255,0,0,255) -> luma (77*255)>>8 = 76 (< 128) -> 1
      //   pixel 5: green (0,255,0,255) -> luma (150*255)>>8 = 149 -> 0
      //   pixel 6: blue (0,0,255,255) -> luma (29*255)>>8 = 28 (< 128) -> 1
      //   pixel 7: white -> 0
      //   => byte 0 = 10011010 (0x9A)
      //   pixels 8..15: all white -> byte 1 = 0x00
      const width = 16;
      const height = 2;
      final rgba = Uint8List(width * height * 4);

      void setPixel(int x, int y, int r, int g, int b, [int a = 255]) {
        final i = (y * width + x) * 4;
        rgba[i] = r;
        rgba[i + 1] = g;
        rgba[i + 2] = b;
        rgba[i + 3] = a;
      }

      // Fill white by default.
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          setPixel(x, y, 255, 255, 255);
        }
      }

      // Row 0: 0xAA (bits 0,2,4,6), 0xC3 (bits 8,9,14,15)
      for (final x in const [0, 2, 4, 6, 8, 9, 14, 15]) {
        setPixel(x, 0, 0, 0, 0);
      }

      // Row 1: 0x9A, 0x00
      setPixel(0, 1, 127, 127, 127); // luma 126 -> 1
      setPixel(1, 1, 128, 128, 128); // luma 127? Wait: (256*128)>>8 = 128 -> 0
      setPixel(2, 1, 0, 0, 0, 0); // transparent -> white 255 -> 0
      setPixel(3, 1, 0, 0, 0, 200); // dark translucent -> 1
      setPixel(4, 1, 255, 0, 0); // red -> luma 76 -> 1
      setPixel(5, 1, 0, 255, 0); // green -> luma 149 -> 0
      setPixel(6, 1, 0, 0, 255); // blue -> luma 28 -> 1
      setPixel(7, 1, 255, 255, 255); // white -> 0

      final directBytes = encodeRgbaToEscPosRaster(
        rgba,
        width: width,
        height: height,
      );
      expect(
        directBytes,
        equals(
          Uint8List.fromList(const [
            0x1B, 0x40, // ESC @
            0x1B, 0x61, 0x01, // ESC a 1
            0x1D, 0x76, 0x30, 0x00, // GS v 0 0
            0x02, 0x00, // xL=2, xH=0 (16 px)
            0x02, 0x00, // yL=2, yH=0 (2 rows)
            0xAA, 0xC3, // row 0
            0x9A, 0x00, // row 1
          ]),
        ),
      );

      // Round-trip through PNG encoding + dart:ui decode.
      final pngBytes = await _rgbaToPng(rgba, width: width, height: height);
      final fromPngBytes = await encodePngToEscPosRaster(pngBytes);
      expect(fromPngBytes, equals(directBytes));
    });

    test('encodes 384x300 PNG as 48 bytes/row split into 255-row and 45-row '
        'GS v 0 blocks', () async {
      const width = 384;
      const height = 300;
      final rgba = Uint8List(width * height * 4);
      // Fill white, then draw a black diagonal stripe (x == y % 384)
      // and a solid black row at y = 255 (first row of second chunk).
      for (var i = 0; i < rgba.length; i += 4) {
        rgba[i] = 255;
        rgba[i + 1] = 255;
        rgba[i + 2] = 255;
        rgba[i + 3] = 255;
      }
      for (var y = 0; y < height; y++) {
        final x = y % width;
        final idx = (y * width + x) * 4;
        rgba[idx] = 0;
        rgba[idx + 1] = 0;
        rgba[idx + 2] = 0;
      }
      for (var x = 0; x < width; x++) {
        final idx = (255 * width + x) * 4;
        rgba[idx] = 0;
        rgba[idx + 1] = 0;
        rgba[idx + 2] = 0;
      }

      final pngBytes = await _rgbaToPng(rgba, width: width, height: height);
      final encoded = await encodePngToEscPosRaster(pngBytes);
      final parsed = _parseEscPosRasterStream(encoded);

      expect(parsed.blocks, hasLength(2));
      expect(parsed.blocks[0].xBytes, 48);
      expect(parsed.blocks[0].rows, 255);
      expect(parsed.blocks[0].data.length, 48 * 255);
      expect(parsed.blocks[1].xBytes, 48);
      expect(parsed.blocks[1].rows, 45);
      expect(parsed.blocks[1].data.length, 48 * 45);
      expect(parsed.totalRows, 300);

      // Verify exact byte count: 5 header + 2 * 8 chunk headers + 48 * 300.
      expect(encoded.length, equals(5 + 16 + 48 * 300));

      // First row of chunk 2 (row 255) is solid black -> all 48 bytes == 0xFF.
      final row255 = parsed.blocks[1].data.sublist(0, 48);
      expect(row255, everyElement(equals(0xFF)));

      // Row 0 has only pixel 0 black -> byte 0 == 0x80, rest 0x00.
      final row0 = parsed.blocks[0].data.sublist(0, 48);
      expect(row0[0], equals(0x80));
      expect(row0.sublist(1), everyElement(equals(0x00)));

      // Row 299 (last row of chunk 2, index 44) has pixel 299 black.
      final row299 = parsed.blocks[1].data.sublist(44 * 48, 45 * 48);
      expect(row299[299 ~/ 8], equals(0x80 >> (299 % 8)));
    });

    test('pads non-byte-aligned widths with trailing white (0) bits', () {
      // 3x1: black, white, black -> 10100000 = 0xA0.
      final rgba = Uint8List.fromList(const [
        0, 0, 0, 255, // black
        255, 255, 255, 255, // white
        0, 0, 0, 255, // black
      ]);
      final encoded = encodeRgbaToEscPosRaster(rgba, width: 3, height: 1);
      final parsed = _parseEscPosRasterStream(encoded);
      expect(parsed.blocks, hasLength(1));
      expect(parsed.blocks.single.xBytes, 1);
      expect(parsed.blocks.single.data, equals(Uint8List.fromList([0xA0])));
    });

    test('encodes feed and cut command sequences and validates inputs', () {
      expect(escPosFeedBytes(0), isEmpty);
      expect(escPosFeedBytes(-5), isEmpty);
      expect(
        escPosFeedBytes(3),
        equals(Uint8List.fromList(const [0x1B, 0x64, 0x03])),
      );
      expect(
        escPosFeedBytes(300),
        equals(Uint8List.fromList(const [0x1B, 0x64, 0xFF, 0x1B, 0x64, 0x2D])),
      );
      expect(escPosCutBytes, equals(const [0x1D, 0x56, 66, 0]));

      expect(() => encodePngToEscPosRaster(Uint8List(0)), throwsArgumentError);
      expect(
        () => encodeRgbaToEscPosRaster(Uint8List(4), width: 0, height: 1),
        throwsArgumentError,
      );
      expect(
        () => encodeRgbaToEscPosRaster(Uint8List(4), width: 1, height: 0),
        throwsArgumentError,
      );
      expect(
        () => encodeRgbaToEscPosRaster(
          Uint8List(4),
          width: 1,
          height: 1,
          maxRowsPerChunk: 256,
        ),
        throwsArgumentError,
      );
      expect(
        () => encodeRgbaToEscPosRaster(
          Uint8List(4),
          width: 1,
          height: 1,
          lumaThreshold: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => encodeRgbaToEscPosRaster(Uint8List(3), width: 1, height: 1),
        throwsArgumentError,
      );
    });
  });

  group('NetworkEscPosReceiptPrinter', () {
    test('streams decoded ESC/POS raster, feed, and cut bytes to local TCP '
        'server and reports ready/offline status accurately', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final receivedConnections = <Uint8List>[];
      final connectionClosed = <Completer<void>>[];

      final sub = server.listen((socket) {
        final done = Completer<void>();
        connectionClosed.add(done);
        final builder = BytesBuilder(copy: false);
        socket.listen(
          builder.add,
          onDone: () {
            receivedConnections.add(builder.toBytes());
            done.complete();
          },
        );
      });

      addTearDown(() async {
        await sub.cancel();
        await server.close();
      });

      final printer = NetworkEscPosReceiptPrinter(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      );

      // 1. status() is ready while server is listening.
      expect(await printer.status(), ReceiptPrinterStatus.ready);

      // 2. printBitmap() sends exact raster matching input PNG.
      const width = 384;
      const height = 260;
      final rgba = Uint8List(width * height * 4)
        ..fillRange(0, width * height * 4, 255);
      // Set specific black pixels in chunk 1 (y = 0) and chunk 2 (y = 259).
      for (final x in const [0, 7, 8, 383]) {
        final idx0 = x * 4;
        rgba[idx0] = 0;
        rgba[idx0 + 1] = 0;
        rgba[idx0 + 2] = 0;
        final idxLast = (259 * width + x) * 4;
        rgba[idxLast] = 0;
        rgba[idxLast + 1] = 0;
        rgba[idxLast + 2] = 0;
      }
      final pngBytes = await _rgbaToPng(rgba, width: width, height: height);
      final expectedStream = await encodePngToEscPosRaster(pngBytes);

      await printer.printBitmap(pngBytes);
      await printer.feed(lines: 4);
      await printer.feed(lines: 0); // no-op: should NOT open a socket
      await printer.cut();

      // Wait for all 4 TCP connections (status + print + feed + cut).
      while (connectionClosed.length < 4) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future.wait(connectionClosed.map((c) => c.future));

      expect(receivedConnections, hasLength(4));
      expect(receivedConnections[0], isEmpty); // status probe
      expect(receivedConnections[1], equals(expectedStream));
      expect(
        receivedConnections[2],
        equals(Uint8List.fromList(const [0x1B, 0x64, 0x04])),
      );
      expect(
        receivedConnections[3],
        equals(Uint8List.fromList(const [0x1D, 0x56, 66, 0])),
      );

      // Parse captured ESC/POS raster and confirm pixel-for-pixel match.
      final parsed = _parseEscPosRasterStream(receivedConnections[1]);
      expect(parsed.blocks, hasLength(2));
      expect(parsed.blocks[0].xBytes, 48);
      expect(parsed.blocks[0].rows, 255);
      expect(parsed.blocks[1].xBytes, 48);
      expect(parsed.blocks[1].rows, 5);
      final raster = parsed.combinedRaster;
      // Row 0: px 0,7 -> 0x81; px 8 -> 0x80; px 383 -> 0x01.
      expect(raster[0], equals(0x81));
      expect(raster[1], equals(0x80));
      expect(raster[47], equals(0x01));
      // Row 259: same pattern.
      const row259Offset = 259 * 48;
      expect(raster[row259Offset], equals(0x81));
      expect(raster[row259Offset + 1], equals(0x80));
      expect(raster[row259Offset + 47], equals(0x01));

      // 3. After server closes, status() is offline and print/feed/cut throw
      // PrinterException(status: offline).
      await sub.cancel();
      await server.close();

      expect(await printer.status(), ReceiptPrinterStatus.offline);

      await expectLater(
        printer.printBitmap(pngBytes),
        throwsA(
          isA<PrinterException>()
              .having((e) => e.status, 'status', ReceiptPrinterStatus.offline)
              .having((e) => e.messageAr, 'messageAr', isNotEmpty),
        ),
      );
      await expectLater(
        printer.feed(),
        throwsA(
          isA<PrinterException>().having(
            (e) => e.status,
            'status',
            ReceiptPrinterStatus.offline,
          ),
        ),
      );
      await expectLater(
        printer.cut(),
        throwsA(
          isA<PrinterException>().having(
            (e) => e.status,
            'status',
            ReceiptPrinterStatus.offline,
          ),
        ),
      );
    });

    test(
      'maps empty PNG, corrupt PNG, TimeoutException, and OSError cleanly',
      () async {
        const emptyPrinter = NetworkEscPosReceiptPrinter(
          host: '127.0.0.1',
          port: 19100,
        );
        await expectLater(
          emptyPrinter.printBitmap(Uint8List(0)),
          throwsA(
            isA<PrinterException>()
                .having((e) => e.status, 'status', ReceiptPrinterStatus.error)
                .having((e) => e.retryable, 'retryable', isFalse),
          ),
        );

        await expectLater(
          emptyPrinter.printBitmap(Uint8List.fromList(const [1, 2, 3, 4])),
          throwsA(
            isA<PrinterException>()
                .having((e) => e.status, 'status', ReceiptPrinterStatus.error)
                .having((e) => e.retryable, 'retryable', isFalse),
          ),
        );

        final timeoutPrinter = NetworkEscPosReceiptPrinter(
          host: '10.0.2.2',
          port: 19100,
          connectSocket: (_, _, {timeout}) =>
              Future<Socket>.error(TimeoutException('connect timed out')),
        );
        expect(await timeoutPrinter.status(), ReceiptPrinterStatus.offline);
        await expectLater(
          timeoutPrinter.cut(),
          throwsA(
            isA<PrinterException>()
                .having((e) => e.status, 'status', ReceiptPrinterStatus.offline)
                .having(
                  (e) => e.messageAr,
                  'messageAr',
                  contains('انتهت مهلة'),
                ),
          ),
        );

        final osErrorPrinter = NetworkEscPosReceiptPrinter(
          host: '10.0.2.2',
          port: 19100,
          connectSocket: (_, _, {timeout}) =>
              Future<Socket>.error(const OSError('Network unreachable', 101)),
        );
        await expectLater(
          osErrorPrinter.feed(lines: 2),
          throwsA(
            isA<PrinterException>()
                .having((e) => e.status, 'status', ReceiptPrinterStatus.offline)
                .having((e) => e.cause, 'cause', isA<OSError>()),
          ),
        );
      },
    );
  });

  group('printing_provider transport selection', () {
    test(
      'prod NEVER selects network transport even when define is network',
      () {
        final pureSelected = selectReceiptPrinter(
          isDevFlavor: false,
          printerDefine: 'network',
          fakePrinterHost: '127.0.0.1',
          fakePrinterPort: 19999,
        );
        expect(pureSelected, isA<SunmiReceiptPrinter>());

        final prodContainer = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.fromEnvironment(AppFlavor.prod),
            ),
            tashilPrinterDefineProvider.overrideWithValue('network'),
          ],
        );
        addTearDown(prodContainer.dispose);
        expect(
          prodContainer.read(receiptPrinterProvider),
          isA<SunmiReceiptPrinter>(),
        );

        // Unoverridden appConfigProvider defaults isDevFlavorProvider to false.
        final defaultContainer = ProviderContainer(
          overrides: [tashilPrinterDefineProvider.overrideWithValue('network')],
        );
        addTearDown(defaultContainer.dispose);
        expect(
          defaultContainer.read(receiptPrinterProvider),
          isA<SunmiReceiptPrinter>(),
        );
      },
    );

    test('dev without network define keeps SunmiReceiptPrinter', () {
      expect(
        selectReceiptPrinter(isDevFlavor: true),
        isA<SunmiReceiptPrinter>(),
      );
      expect(
        selectReceiptPrinter(isDevFlavor: true, printerDefine: 'sunmi'),
        isA<SunmiReceiptPrinter>(),
      );

      final devDefaultContainer = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromEnvironment(AppFlavor.dev),
          ),
          tashilPrinterDefineProvider.overrideWithValue(''),
        ],
      );
      addTearDown(devDefaultContainer.dispose);
      expect(
        devDefaultContainer.read(receiptPrinterProvider),
        isA<SunmiReceiptPrinter>(),
      );
    });

    test('dev with network define selects NetworkEscPosReceiptPrinter with '
        'sanitized host and port', () {
      final defaultNet = selectReceiptPrinter(
        isDevFlavor: true,
        printerDefine: 'network',
      );
      expect(defaultNet, isA<NetworkEscPosReceiptPrinter>());
      final netPrinter = defaultNet as NetworkEscPosReceiptPrinter;
      expect(netPrinter.host, kDefaultFakePrinterHost);
      expect(netPrinter.port, kDefaultFakePrinterPort);

      final customNet = selectReceiptPrinter(
        isDevFlavor: true,
        printerDefine: ' NETWORK ',
        fakePrinterHost: ' 192.168.1.50 ',
        fakePrinterPort: 9100,
      ) as NetworkEscPosReceiptPrinter;
      expect(customNet.host, '192.168.1.50');
      expect(customNet.port, 9100);

      // Blank host and out-of-range ports safely fall back to defaults.
      expect(resolveFakePrinterHost('   '), kDefaultFakePrinterHost);
      expect(resolveFakePrinterPort(0), kDefaultFakePrinterPort);
      expect(resolveFakePrinterPort(-1), kDefaultFakePrinterPort);
      expect(resolveFakePrinterPort(70000), kDefaultFakePrinterPort);

      final devNetContainer = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.fromEnvironment(AppFlavor.dev),
          ),
          tashilPrinterDefineProvider.overrideWithValue('network'),
        ],
      );
      addTearDown(devNetContainer.dispose);
      final resolved = devNetContainer.read(receiptPrinterProvider);
      expect(resolved, isA<NetworkEscPosReceiptPrinter>());
      expect(
        resolved,
        same(devNetContainer.read(networkEscPosPrinterProvider)),
      );
    });
  });

  group('PrintingSpikeScreen Network (emulator) target', () {
    testWidgets(
      'renders 3-target selector cleanly at 360dp RTL and streams real 384px '
      'Arabic receipt over TCP to local server',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        late ServerSocket server;
        final received = <Uint8List>[];
        late StreamSubscription<Socket> sub;

        await tester.runAsync(() async {
          server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
          sub = server.listen((socket) {
            final buf = BytesBuilder(copy: false);
            socket.listen(buf.add, onDone: () => received.add(buf.toBytes()));
          });
        });

        addTearDown(() async {
          await tester.runAsync(() async {
            await sub.cancel();
            await server.close();
          });
        });

        final networkPrinter = NetworkEscPosReceiptPrinter(
          host: InternetAddress.loopbackIPv4.address,
          port: server.port,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromEnvironment(AppFlavor.dev),
              ),
              networkEscPosPrinterProvider.overrideWithValue(networkPrinter),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const PrintingSpikeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Network (emulator)'), findsOneWidget);

        // Select short preset + Network (emulator) target and print 1 copy.
        await tester.tap(find.text('قصيرة (3 أصناف)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Network (emulator)'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('print_spike_single_btn')));
        // renderAndPrint sends: printBitmap + feed + cut, then status() = 4.
        await _pumpUntil(tester, () => received.length >= 4);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('الأبعاد: 384×'), findsOneWidget);
        expect(
          find.text('الحالة: ${ReceiptPrinterStatus.ready.labelAr}'),
          findsOneWidget,
        );

        // Verify the captured bitmap payload is valid 384px (48 bytes/row)
        // ESC/POS raster with actual dark ink pixels from the Arabic receipt.
        final parsed = _parseEscPosRasterStream(received[0]);
        expect(parsed.blocks, isNotEmpty);
        expect(parsed.blocks.first.xBytes, 48);
        expect(parsed.totalRows, greaterThan(200));
        final nonZeroBytes = parsed.combinedRaster.where((b) => b != 0).length;
        expect(nonZeroBytes, greaterThan(200));
        expect(
          received[1],
          equals(Uint8List.fromList(const [0x1B, 0x64, 0x03])),
        );
        expect(
          received[2],
          equals(Uint8List.fromList(const [0x1D, 0x56, 66, 0])),
        );

        // Verify offline error handling when server is shut down.
        await tester.runAsync(() async {
          await sub.cancel();
          await server.close();
        });

        await tester.tap(find.byKey(const Key('print_spike_single_btn')));
        await _pumpUntil(
          tester,
          () => find
              .textContaining('تعذر الاتصال بالطابعة الشبكية')
              .evaluate()
              .isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(
          find.text('الحالة: ${ReceiptPrinterStatus.offline.labelAr}'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'ReceiptRenderer.renderDocument output encodes cleanly at 48 bytes/row',
      (tester) async {
        const renderer = ReceiptRenderer();
        final doc = ReceiptDocument.shortSample();
        late Uint8List encoded;
        late ReceiptRasterResult raster;

        await tester.runAsync(() async {
          raster = await renderer.renderDocument(doc);
          encoded = await encodePngToEscPosRaster(raster.pngBytes);
        });

        final parsed = _parseEscPosRasterStream(encoded);
        expect(parsed.blocks.first.xBytes, 48);
        expect(parsed.totalRows, raster.heightPx);
      },
    );
  });
}
