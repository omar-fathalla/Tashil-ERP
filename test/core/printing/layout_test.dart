import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';

Future<void> _loadBundledCairo() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/cairo/Cairo-Variable.ttf'));
  await loader.load();
}

Widget _wrapReceipt(Widget child) {
  return MaterialApp(
    locale: TashilLocale.arabic,
    supportedLocales: TashilLocale.supported,
    localizationsDelegates: TashilLocale.delegates,
    theme: TashilTheme.light(),
    home: Scaffold(
      body: SingleChildScrollView(child: Center(child: child)),
    ),
  );
}

void main() {
  setUpAll(_loadBundledCairo);

  group('Receipt layout & 15-line performance (TAS2-101)', () {
    testWidgets(
      'long Arabic product names wrap onto multiple lines within 384 px '
      'without overflow',
      (tester) async {
        const shortName = 'شاي 100 جم';
        const longName =
            'زيت عباد الشمس نقي للتقلي والتحمير عبوة التوفير العائلية الكبيرة '
            '3.5 لتر مع عرض خاص إضافي رقم SKU-SUNFLOWER-2026-ARABIC-WRAP';

        const shortDoc = ReceiptDocument(
          storeName: 'سوبر ماركت تسهيل',
          invoiceNo: 'POS1-20261215-0001',
          dateTime: '2026-12-15  10:00',
          showLogo: false,
          lines: [
            ReceiptLine(
              name: shortName,
              quantityMilli: 1000,
              unitPricePiastres: 5000,
              lineTotalPiastres: 5000,
            ),
          ],
          subtotalPiastres: 5000,
          totalPiastres: 5000,
        );

        const wrappedDoc = ReceiptDocument(
          storeName: 'سوبر ماركت تسهيل',
          invoiceNo: 'POS1-20261215-0002',
          dateTime: '2026-12-15  10:00',
          showLogo: false,
          lines: [
            ReceiptLine(
              name: longName,
              quantityMilli: 1250,
              unitPricePiastres: 18400,
              lineTotalPiastres: 23000,
            ),
          ],
          subtotalPiastres: 23000,
          totalPiastres: 23000,
        );

        await tester.pumpWidget(_wrapReceipt(shortDoc.toWidget()));
        await tester.pumpAndSettle();
        final shortBox = tester.renderObject<RenderBox>(
          find.byType(ReceiptPreview),
        );
        final shortHeight = shortBox.size.height;
        expect(shortBox.size.width, TashilSizes.receiptDots);

        await tester.pumpWidget(_wrapReceipt(wrappedDoc.toWidget()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final wrappedBox = tester.renderObject<RenderBox>(
          find.byType(ReceiptPreview),
        );
        final wrappedNameText = tester.renderObject<RenderBox>(
          find.text(longName),
        );
        expect(wrappedBox.size.width, TashilSizes.receiptDots);
        expect(wrappedBox.size.height, greaterThan(shortHeight + 30));
        expect(wrappedNameText.size.width, lessThanOrEqualTo(384));
        expect(wrappedNameText.size.height, greaterThan(45));
      },
    );

    testWidgets('15-line receipt rasterizes offscreen at 384 px in under 2 s', (
      tester,
    ) async {
      const renderer = ReceiptRenderer();
      final doc = ReceiptDocument.longSample();
      expect(doc.lines, hasLength(15));

      late ReceiptRasterResult raster;
      await tester.runAsync(() async {
        raster = await renderer.renderDocument(doc);
      });

      final ms = raster.renderDuration.inMilliseconds;
      debugPrint(
        '[TAS2-101 layout_test] 15-line receipt rasterized cleanly at '
        '${raster.widthPx}x${raster.heightPx} px (${raster.pngBytes.length} '
        'bytes) in $ms ms',
      );

      expect(raster.widthPx, TashilSizes.receiptDots.toInt());
      expect(raster.heightPx, greaterThan(1000));
      expect(raster.renderDuration, lessThan(const Duration(seconds: 2)));
    });
  });
}
