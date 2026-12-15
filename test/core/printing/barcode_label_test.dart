import 'dart:math' show Random;
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/printing/barcode_encoder.dart';
import 'package:tashil_erp/core/printing/barcode_label_document.dart';
import 'package:tashil_erp/core/printing/barcode_label_service.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';

/// Deterministic [Random] returning a fixed sequence of digits for collision
/// testing.
class _QueuedRandom implements Random {
  new(this._digits);

  final List<int> _digits;
  int _cursor = 0;

  @override
  int nextInt(int max) => _digits[_cursor++ % _digits.length] % max;

  @override
  bool nextBool() => nextInt(2) == 1;

  @override
  double nextDouble() => nextInt(100) / 100.0;
}

void main() {
  group('BarcodeEncoder & internal EAN-13 generator (TAS2-13)', () {
    test('computes GS1 mod-10 EAN-13 check digits accurately', () {
      expect(computeEan13CheckDigit('590123412345'), 7);
      expect(computeEan13CheckDigit('400638133393'), 1);
      expect(computeEan13CheckDigit('622100000000'), 3);
      expect(() => computeEan13CheckDigit('12345'), throwsArgumentError);
      expect(() => computeEan13CheckDigit('12345678901A'), throwsArgumentError);
    });

    test(
      'generateInternalEan13 produces valid 29-prefixed EAN-13 distinct from '
      'scale barcodes',
      () {
        final code = generateInternalEan13(random: Random(42));
        expect(code, hasLength(13));
        expect(code.startsWith('29'), isTrue);
        expect(isValidEan13CheckDigit(code), isTrue);
        // Must never collide with default `20`/`21` scale barcode prefixes.
        expect(parseScaleBarcode(code), isNull);

        expect(() => generateInternalEan13(prefix: '2'), throwsArgumentError);
      },
    );

    test('generateUniqueInternalBarcode avoids existing active DB barcodes and '
        'exclude set', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      const now = 1700000000000;

      // First deterministic draw produces `290000000001?`, second produces
      // `290000000002?`, third produces `290000000003?`.
      final first = generateInternalEan13(
        random: _QueuedRandom([0, 0, 0, 0, 0, 0, 0, 0, 0, 1]),
      );
      final second = generateInternalEan13(
        random: _QueuedRandom([0, 0, 0, 0, 0, 0, 0, 0, 0, 2]),
      );
      final third = generateInternalEan13(
        random: _QueuedRandom([0, 0, 0, 0, 0, 0, 0, 0, 0, 3]),
      );

      await db
          .into(db.productBarcodes)
          .insert(
            ProductBarcodesCompanion.insert(
              barcode: first,
              productId: '01J0000000PR0DVCT000000001',
              createdAt: now,
              updatedAt: now,
            ),
          );

      final queued = _QueuedRandom([
        0, 0, 0, 0, 0, 0, 0, 0, 0, 1, // collides with DB
        0, 0, 0, 0, 0, 0, 0, 0, 0, 2, // collides with `exclude`
        0, 0, 0, 0, 0, 0, 0, 0, 0, 3, // unique!
      ]);
      final unique = await generateUniqueInternalBarcode(
        db,
        exclude: <String>{second},
        random: queued,
      );
      expect(unique, third);

      // Exhausting maxAttempts throws StateError so callers can handle it.
      await expectLater(
        generateUniqueInternalBarcode(
          db,
          exclude: <String>{first},
          random: _QueuedRandom([0, 0, 0, 0, 0, 0, 0, 0, 0, 1]),
          maxAttempts: 3,
        ),
        throwsStateError,
      );
    });

    test(
      'encodeEan13Modules produces exact 95-module ISO/IEC 15420 pattern',
      () {
        final modules = encodeEan13Modules('5901234123457');
        expect(modules, hasLength(95));
        // Start guard 101.
        expect(modules.sublist(0, 3), [true, false, true]);
        // Center guard 01010 at index 45..50.
        expect(modules.sublist(45, 50), [false, true, false, true, false]);
        // End guard 101 at index 92..95.
        expect(modules.sublist(92, 95), [true, false, true]);

        expect(() => encodeEan13Modules('123'), throwsArgumentError);
        // Wrong check digit (8 instead of 7).
        expect(() => encodeEan13Modules('5901234123458'), throwsArgumentError);
      },
    );

    test(
      'encodeCode128BModules & encodeBarcodeModules handle EAN-13, Code128B, '
      'Arabic-Indic digits, and invalid inputs',
      () {
        // Valid EAN-13 with Arabic-Indic digits -> auto-encodes as EAN-13.
        final ean = encodeBarcodeModules('٥٩٠١٢٣٤١٢٣٤٥٧');
        expect(ean, isNotNull);
        expect(ean!.symbology, PrintableBarcodeSymbology.ean13);
        expect(ean.data, '5901234123457');
        expect(ean.modules, hasLength(95));

        // Alphanumeric SKU -> auto-encodes as Code128B.
        final c128 = encodeBarcodeModules('TSH-1001');
        expect(c128, isNotNull);
        expect(c128!.symbology, PrintableBarcodeSymbology.code128B);
        // Start (11) + 8 chars (88) + checksum (11) + Stop (13) = 123 modules.
        expect(c128.modules, hasLength(123));
        // Start B = 211214 -> 11010010000.
        expect(c128.modules.sublist(0, 11), [
          true,
          true,
          false,
          true,
          false,
          false,
          true,
          false,
          false,
          false,
          false,
        ]);
        // Stop = 2331112 -> 1100011101011.
        expect(c128.modules.sublist(c128.modules.length - 13), [
          true,
          true,
          false,
          false,
          false,
          true,
          true,
          true,
          false,
          true,
          false,
          true,
          true,
        ]);

        // Blank or non-ASCII text cannot be encoded.
        expect(encodeBarcodeModules('   '), isNull);
        expect(encodeBarcodeModules('صنف'), isNull);
        expect(() => encodeCode128BModules(''), throwsArgumentError);
        expect(() => encodeCode128BModules('صنف'), throwsArgumentError);
      },
    );
  });

  group('BarcodeLabelPrinter rasterization & SUNMI print loop (TAS2-13)', () {
    testWidgets(
      'rasterizes 384 px thermal barcode label with crisp black bars and '
      'prints the requested number of copies',
      (tester) async {
        final printer = FakeReceiptPrinter();
        final service = BarcodeLabelPrinter(
          renderer: const ReceiptRenderer(),
          printer: printer,
        );

        const label = BarcodeLabelDocument(
          productName: 'سكر أبيض ناعم 1 كجم',
          barcode: '2901234567891',
          pricePiastres: 4550,
          unitName: 'كيس 1 كجم',
          storeName: 'سوبر ماركت تسهيل',
        );

        // Ensure `290123456789?` has valid check digit for EAN-13 test.
        final validBarcode =
            '290123456789${computeEan13CheckDigit('290123456789')}';
        final validLabel = BarcodeLabelDocument(
          productName: label.productName,
          barcode: validBarcode,
          pricePiastres: label.pricePiastres,
          unitName: label.unitName,
          storeName: label.storeName,
        );

        final result = await tester.runAsync(
          () =>
              service.printLabels(label: validLabel, copies: 4, cutPaper: true),
        );

        expect(result, isNotNull);
        expect(result!.copiesPrinted, 4);
        expect(result.barcode, validBarcode);
        expect(result.metrics.widthPx, TashilSizes.receiptDots.toInt());
        expect(result.metrics.heightPx, greaterThan(150));

        expect(printer.printedBitmaps, hasLength(4));
        expect(printer.feedCalls, [2, 2, 2, 3]);
        expect(printer.cutCount, 1);

        // Decode actual PNG pixels and verify black barcode bars exist inside
        // white quiet zones at exact 384 px thermal width.
        await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(
            printer.printedBitmaps.first,
          );
          final frame = await codec.getNextFrame();
          final image = frame.image;
          try {
            expect(image.width, 384);
            final rgba = (await image.toByteData())!.buffer.asUint8List();
            // Sample a horizontal scanline inside the barcode bar region (~65%
            // down the label) and count black bar transitions.
            var maxBarRuns = 0;
            for (
              var y = (image.height * 0.45).round();
              y < (image.height * 0.85).round();
              y += 4
            ) {
              var runs = 0;
              var inBar = false;
              for (var x = 0; x < image.width; x++) {
                final idx = (y * image.width + x) * 4;
                final isDark = rgba[idx] < 128;
                if (isDark && !inBar) {
                  runs++;
                  inBar = true;
                } else if (!isDark) {
                  inBar = false;
                }
              }
              if (runs > maxBarRuns) maxBarRuns = runs;
            }
            // EAN-13 has exactly 30 vertical black bars (2 start + 12 left +
            // 2 center + 12 right + 2 end).
            expect(maxBarRuns, 30);
          } finally {
            image.dispose();
            codec.dispose();
          }
        });
      },
    );

    testWidgets('validates copies bounds, unencodable barcodes, and propagates '
        'PrinterException', (tester) async {
      final printer = FakeReceiptPrinter(
        simulatedStatus: ReceiptPrinterStatus.outOfPaper,
      );
      final service = BarcodeLabelPrinter(
        renderer: const ReceiptRenderer(),
        printer: printer,
      );
      const doc = BarcodeLabelDocument(
        productName: 'شاي ليبتون',
        barcode: 'TSH-1001',
        pricePiastres: 6500,
      );

      await expectLater(
        service.printLabels(label: doc, copies: 0),
        throwsArgumentError,
      );
      await expectLater(
        service.printLabels(label: doc, copies: kMaxBarcodeLabelCopies + 1),
        throwsArgumentError,
      );
      await expectLater(
        service.printLabels(
          label: const BarcodeLabelDocument(
            productName: 'شاي',
            barcode: 'صنف',
            pricePiastres: 6500,
          ),
          copies: 1,
        ),
        throwsArgumentError,
      );

      await tester.runAsync(() async {
        await expectLater(
          service.printLabels(label: doc, copies: 1),
          throwsA(
            isA<PrinterException>().having(
              (e) => e.status,
              'status',
              ReceiptPrinterStatus.outOfPaper,
            ),
          ),
        );
      });
    });
  });
}
