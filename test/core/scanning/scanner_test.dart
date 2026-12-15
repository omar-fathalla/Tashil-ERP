import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tashil_erp/core/scanning/camera_scanner_adapter.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scan_feedback.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';

void main() {
  group('ScaleBarcodeParser (core-schema §3.5, Step 07 AC #3)', () {
    test(
      'Step 07 AC #3: 2012345015008 -> item 12345, 1.500 kg (1500 milli)',
      () {
        final parsed = parseScaleBarcode('2012345015008');
        expect(parsed, isNotNull);
        expect(parsed!.prefix, '20');
        expect(parsed.itemCode, '12345');
        expect(parsed.lookupBarcode, '2012345');
        expect(parsed.valueType, ScaleValueType.weight);
        expect(parsed.weightMilli, 1500);
        expect(parsed.pricePiastres, isNull);
      },
    );

    test('parses prefix 21, Arabic-Indic digits, and custom decimals', () {
      // Prefix 21 with Arabic-Indic digits -> item 54321, 0.750 kg.
      final arabic = parseScaleBarcode('٢١٥٤٣٢١٠٠٧٥٠٩');
      expect(arabic, isNotNull);
      expect(arabic!.prefix, '21');
      expect(arabic.itemCode, '54321');
      expect(arabic.lookupBarcode, '2154321');
      expect(arabic.weightMilli, 750);

      // Weight with 2 decimals: 00250 -> 2.50 kg -> 2500 milli.
      const config2Dec = ScaleBarcodeConfig(valueDecimals: 2);
      final weight2 = parseScaleBarcode('2012345002500', config: config2Dec);
      expect(weight2, isNotNull);
      expect(weight2!.weightMilli, 2500);

      // Price-encoded scale barcode (2 decimals -> integer piastres).
      const priceConfig = ScaleBarcodeConfig(
        prefixes: <String>['22'],
        valueType: ScaleValueType.price,
        valueDecimals: 2,
      );
      final priced = parseScaleBarcode('2200123045509', config: priceConfig);
      expect(priced, isNotNull);
      expect(priced!.itemCode, '00123');
      expect(priced.lookupBarcode, '2200123');
      expect(priced.valueType, ScaleValueType.price);
      expect(priced.pricePiastres, 4550);
      expect(priced.weightMilli, isNull);

      // Price with 0 decimals: 00045 -> 45 EGP = 4500 piastres.
      const wholePriceCfg = ScaleBarcodeConfig(
        prefixes: <String>['22'],
        valueType: ScaleValueType.price,
        valueDecimals: 0,
      );
      final wholePrice = parseScaleBarcode(
        '2200123000459',
        config: wholePriceCfg,
      );
      expect(wholePrice!.pricePiastres, 4500);
    });

    test('returns null for standard non-scale barcodes, invalid lengths, and '
        'strict check-digit mismatches', () {
      // Standard Egyptian EAN-13 (622...) is not a scale barcode.
      expect(parseScaleBarcode('6221000000001'), isNull);
      // Wrong length.
      expect(parseScaleBarcode('201234501500'), isNull);
      expect(parseScaleBarcode('20123450150089'), isNull);
      // Non-numeric.
      expect(parseScaleBarcode('20123450150AB'), isNull);
      // Invalid layout exceeding 12 payload digits.
      expect(
        parseScaleBarcode(
          '2012345015008',
          config: const ScaleBarcodeConfig(itemDigits: 6, valueDigits: 6),
        ),
        isNull,
      );
      // Optional strict EAN-13 check digit validation.
      expect(isValidEan13CheckDigit('2012345015005'), isTrue);
      expect(isValidEan13CheckDigit('2012345015008'), isFalse);
      expect(
        parseScaleBarcode(
          '2012345015008',
          config: const ScaleBarcodeConfig(validateCheckDigit: true),
        ),
        isNull,
      );
      expect(
        parseScaleBarcode(
          '2012345015005',
          config: const ScaleBarcodeConfig(validateCheckDigit: true),
        )?.weightMilli,
        1500,
      );
    });

    test(
      'ScaleBarcodeConfig JSON round-trip & ParsedScaleBarcode equality',
      () {
        const cfg = ScaleBarcodeConfig(
          prefixes: <String>['20', '29'],
          itemDigits: 4,
          valueType: ScaleValueType.price,
          valueDigits: 6,
          valueDecimals: 2,
          validateCheckDigit: true,
        );
        final decoded = ScaleBarcodeConfig.fromJson(cfg.toJson());
        expect(decoded.prefixes, ['20', '29']);
        expect(decoded.itemDigits, 4);
        expect(decoded.valueType, ScaleValueType.price);
        expect(decoded.valueDigits, 6);
        expect(decoded.valueDecimals, 2);
        expect(decoded.validateCheckDigit, isTrue);

        final a = parseScaleBarcode('2012345015008');
        final b = parseScaleBarcode('2012345015008');
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
      },
    );
  });

  group('ScanDeduplicator & CameraScannerAdapter (TAS2-10)', () {
    test('suppresses consecutive duplicate barcodes within cooldown while '
        'accepting distinct barcodes immediately', () {
      var nowMs = 10000;
      final dedup = ScanDeduplicator(nowMs: () => nowMs);

      expect(dedup.shouldAccept('   '), isFalse);
      expect(dedup.shouldAccept('6221000000001'), isTrue);
      // Same code 500ms later -> suppressed.
      nowMs += 500;
      expect(dedup.shouldAccept('6221000000001'), isFalse);
      // Same code with Arabic-Indic digits -> also suppressed.
      expect(dedup.shouldAccept('٦٢٢١٠٠٠٠٠٠٠٠١'), isFalse);
      // Different code immediately -> accepted with zero wait.
      expect(dedup.shouldAccept('6221000000002'), isTrue);
      // Original code immediately after a different code -> accepted.
      expect(dedup.shouldAccept('6221000000001'), isTrue);
      // After cooldown elapses -> identical code accepted again.
      nowMs += 1500;
      expect(dedup.shouldAccept('6221000000001'), isTrue);
      // Reset allows immediate re-read.
      dedup.reset();
      expect(dedup.shouldAccept('6221000000001'), isTrue);
    });

    test(
      'supports EAN-13, EAN-8, Code128, and QR captures via ScannerInput',
      () async {
        expect(
          kSupportedCameraBarcodeFormats,
          containsAll(<BarcodeFormat>[
            BarcodeFormat.ean13,
            BarcodeFormat.ean8,
            BarcodeFormat.code128,
            BarcodeFormat.qrCode,
          ]),
        );

        var nowMs = 50000;
        final adapter = CameraScannerAdapter(nowMs: () => nowMs);
        addTearDown(adapter.dispose);
        expect(adapter.source, ScanSource.camera);

        final received = <ScanEvent>[];
        final sub = adapter.scans.listen(received.add);
        addTearDown(sub.cancel);

        // 1. EAN-13 scale barcode.
        final e1 = adapter.handleCapture(
          const BarcodeCapture(
            barcodes: <Barcode>[
              Barcode(rawValue: '2012345015008', format: BarcodeFormat.ean13),
            ],
          ),
        );
        expect(e1, isNotNull);
        expect(e1!.format, ScanFormat.ean13);
        expect(e1.lookupBarcode, '2012345');
        expect(e1.parsedScale?.weightMilli, 1500);

        // Duplicate frame -> ignored.
        final dup = adapter.handleCapture(
          const BarcodeCapture(
            barcodes: <Barcode>[
              Barcode(rawValue: '2012345015008', format: BarcodeFormat.ean13),
            ],
          ),
        );
        expect(dup, isNull);

        // 2. EAN-8, Code128, QR, and unknown format.
        nowMs += 100;
        expect(
          adapter
              .handleCapture(
                const BarcodeCapture(
                  barcodes: <Barcode>[
                    Barcode(rawValue: '12345670', format: BarcodeFormat.ean8),
                  ],
                ),
              )
              ?.format,
          ScanFormat.ean8,
        );
        expect(
          adapter
              .handleCapture(
                const BarcodeCapture(
                  barcodes: <Barcode>[
                    Barcode(
                      rawValue: 'TSH-SKU-128',
                      format: BarcodeFormat.code128,
                    ),
                  ],
                ),
              )
              ?.format,
          ScanFormat.code128,
        );
        expect(
          adapter
              .handleCapture(
                const BarcodeCapture(
                  barcodes: <Barcode>[
                    Barcode(
                      rawValue: 'https://tashil.app/qr/1',
                      format: BarcodeFormat.qrCode,
                    ),
                  ],
                ),
              )
              ?.format,
          ScanFormat.qrCode,
        );
        expect(mapMobileScannerFormat(BarcodeFormat.pdf417), ScanFormat.other);

        await Future<void>.delayed(Duration.zero);
        expect(received, hasLength(4));

        // Reset + dispose safety.
        adapter.resetDeduplicator();
        await adapter.dispose();
        expect(
          adapter.handleRawDetection(
            rawValue: '6221000000099',
            format: ScanFormat.ean13,
          ),
          isNull,
        );
      },
    );

    test('ScanEvent equality and hashCode', () {
      final a = ScanEvent.fromRaw(
        rawValue: '2012345015008',
        format: ScanFormat.ean13,
        source: ScanSource.camera,
        scannedAtMs: 1700000000000,
      );
      final b = ScanEvent.fromRaw(
        rawValue: '2012345015008',
        format: ScanFormat.ean13,
        source: ScanSource.camera,
        scannedAtMs: 1700000000000,
      );
      final c = ScanEvent.fromRaw(
        rawValue: '6221000000001',
        format: ScanFormat.ean13,
        source: ScanSource.keyboardWedge,
        scannedAtMs: 1700000000000,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('SystemScanFeedbackPlayer runs safely without throwing', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const player = SystemScanFeedbackPlayer();
      await player.playScanSuccess(soundEnabled: true);
      await player.playScanSuccess(soundEnabled: false);
    });
  });
}
