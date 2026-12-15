import 'dart:async' show unawaited;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:zxing2/qrcode.dart';

import '../../goldens/harness.dart';

Future<void> _ensureCairoLoaded() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/cairo/Cairo-Variable.ttf'));
  await loader.load();
}

Future<String> _decodeQrFromPng(Uint8List pngBytes) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  try {
    expect(image.width, TashilSizes.receiptDots.toInt());
    final rgba = (await image.toByteData())!.buffer.asUint8List();
    final pixelCount = image.width * image.height;
    final argb = Int32List(pixelCount);
    for (var i = 0; i < pixelCount; i++) {
      final offset = i * 4;
      final r = rgba[offset];
      final g = rgba[offset + 1];
      final b = rgba[offset + 2];
      final a = rgba[offset + 3];
      argb[i] = (a << 24) | (r << 16) | (g << 8) | b;
    }
    final source = RGBLuminanceSource(image.width, image.height, argb);
    final bitmap = BinaryBitmap(HybridBinarizer(source));
    final decoded = QRCodeReader().decode(bitmap);
    return decoded.text;
  } finally {
    image.dispose();
    codec.dispose();
  }
}

void main() {
  if (runPlatformGoldens) {
    setUpAll(_ensureCairoLoaded);
  }

  group('58mm receipt raster golden & ZXing QR verification (TAS2-101)', () {
    final lightTheme = tashilGoldenTheme(Brightness.light);

    AlchemistConfig.runWithConfig(
      config: AlchemistConfig(
        theme: lightTheme,
        goldenTestTheme: tashilGoldenTestTheme(lightTheme),
        ciGoldensConfig: CiGoldensConfig(
          enabled: isRunningInCi,
          theme: tashilCiGoldenTheme(lightTheme),
        ),
        platformGoldensConfig: PlatformGoldensConfig(
          enabled: runPlatformGoldens,
          platforms: {HostPlatform.macOS},
          theme: lightTheme,
        ),
      ),
      run: () {
        unawaited(
          goldenTest(
            'renders 384 px Arabic receipt with shaping, tashkeel, number '
            'alignment, and QR code',
            fileName: 'receipt_raster_golden',
            builder: () => GoldenTestGroup(
              children: [
                tashilScenario(
                  name: 'Arabic 58mm receipt with tashkeel & QR (384 px)',
                  width: TashilSizes.receiptDots + (TashilSpacing.md * 2),
                  child: ReceiptDocument.shortSample().toWidget(),
                ),
                tashilScenario(
                  name: 'Tashkeel, ligatures & mixed SKU alignment (384 px)',
                  width: TashilSizes.receiptDots + (TashilSpacing.md * 2),
                  child: const ReceiptDocument(
                    storeName: 'مَتْجَرُ التَّيْسِيرِ',
                    storeSubtitle: 'الإسكندرية · فرع سيدي جابر',
                    invoiceNo: 'POS2-20261215-0314',
                    dateTime: '2026-12-15  21:08',
                    cashierName: 'محمود إبراهيم',
                    lines: [
                      ReceiptLine(
                        name: 'لَبَنٌ طَازَجٌ كَامِلُ الدَّسَمِ 1 لتر',
                        quantityMilli: 2000,
                        unitPricePiastres: 4550,
                        lineTotalPiastres: 9100,
                      ),
                      ReceiptLine(
                        name: 'قَهْوَةٌ عَرَبِيَّةٌ مُحَمَّصَةٌ SKU-ARB05',
                        quantityMilli: 1250,
                        unitPricePiastres: 18400,
                        lineTotalPiastres: 23000,
                      ),
                    ],
                    subtotalPiastres: 32100,
                    discountPiastres: 1100,
                    vatPiastres: 3807,
                    totalPiastres: 31000,
                    paidPiastres: 35000,
                    changePiastres: 4000,
                    qrData: 'tashil://inv/POS2-20261215-0314?total=31000',
                  ).toWidget(),
                ),
              ],
            ),
          ),
        );
      },
    );

    testWidgets(
      'decodes expected QR payload directly from rasterized 384 px PNG '
      'bitmap',
      (tester) async {
        await tester.runAsync(_ensureCairoLoaded);
        const renderer = ReceiptRenderer();
        final shortDoc = ReceiptDocument.shortSample();
        final longDoc = ReceiptDocument.longSample();

        late ReceiptRasterResult shortRaster;
        late ReceiptRasterResult longRaster;
        late String decodedShortQr;
        late String decodedLongQr;

        await tester.runAsync(() async {
          shortRaster = await renderer.renderDocument(shortDoc);
          decodedShortQr = await _decodeQrFromPng(shortRaster.pngBytes);
          longRaster = await renderer.renderDocument(longDoc);
          decodedLongQr = await _decodeQrFromPng(longRaster.pngBytes);
        });

        expect(shortRaster.widthPx, 384);
        expect(longRaster.widthPx, 384);
        expect(decodedShortQr, shortDoc.qrData);
        expect(decodedLongQr, longDoc.qrData);
      },
    );
  });
}
