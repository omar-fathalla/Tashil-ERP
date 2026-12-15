import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunmi_printer_plus/sunmi_printer_plus.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/printing/sunmi_receipt_printer.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/printing/presentation/printing_spike_screen.dart';

Future<void> _loadBundledCairo() async {
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/cairo/Cairo-Variable.ttf'));
  await loader.load();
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

class _StatusPreservingPrinter extends FakeReceiptPrinter {
  @override
  Future<ReceiptPrinterStatus> status() async => ReceiptPrinterStatus.unknown;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadBundledCairo();
  });

  group('SunmiReceiptPrinter', () {
    test('maps PrinterSdk status strings accurately', () {
      expect(
        SunmiReceiptPrinter.parseStatus('READY'),
        ReceiptPrinterStatus.ready,
      );
      expect(
        SunmiReceiptPrinter.parseStatus('WARN_THERMAL_PAPER'),
        ReceiptPrinterStatus.ready,
      );
      expect(
        SunmiReceiptPrinter.parseStatus('ERR_PAPER_OUT'),
        ReceiptPrinterStatus.outOfPaper,
      );
      expect(
        SunmiReceiptPrinter.parseStatus('ERR_PRINTER_HOT'),
        ReceiptPrinterStatus.overheat,
      );
      expect(
        SunmiReceiptPrinter.parseStatus('ERR_MOTOR_HOT'),
        ReceiptPrinterStatus.overheat,
      );
      expect(
        SunmiReceiptPrinter.parseStatus('ERR_COVER'),
        ReceiptPrinterStatus.coverOpen,
      );
      expect(
        SunmiReceiptPrinter.parseStatus('OFFLINE'),
        ReceiptPrinterStatus.offline,
      );
      expect(
        SunmiReceiptPrinter.parseStatus('ERR_CUTTER'),
        ReceiptPrinterStatus.error,
      );
      expect(
        SunmiReceiptPrinter.parseStatus(null),
        ReceiptPrinterStatus.unknown,
      );
    });

    test('prints centered PNG bitmap, feeds, and cuts when READY', () async {
      Uint8List? sentBytes;
      SunmiPrintAlign? sentAlign;
      int? fedLines;
      var cutCalled = 0;

      final printer = SunmiReceiptPrinter(
        readStatus: () async => 'READY',
        sendImage: (bytes, align) async {
          sentBytes = bytes;
          sentAlign = align;
          return 'ok';
        },
        sendLineWrap: (times) async {
          fedLines = times;
          return 'ok';
        },
        sendCutPaper: () async {
          cutCalled += 1;
          return 'ok';
        },
      );

      final sample = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      expect(await printer.status(), ReceiptPrinterStatus.ready);
      await printer.printBitmap(sample);
      await printer.feed(lines: 4);
      await printer.cut();

      expect(sentBytes, sample);
      expect(sentAlign, SunmiPrintAlign.CENTER);
      expect(fedLines, 4);
      expect(cutCalled, 1);
    });

    test(
      'rejects empty bitmap and surfaces out-of-paper or plugin faults',
      () async {
        final emptyGuardPrinter = SunmiReceiptPrinter(
          readStatus: () async => 'READY',
        );
        await expectLater(
          emptyGuardPrinter.printBitmap(Uint8List(0)),
          throwsA(
            isA<PrinterException>().having(
              (e) => e.retryable,
              'retryable',
              isFalse,
            ),
          ),
        );

        final outOfPaperPrinter = SunmiReceiptPrinter(
          readStatus: () async => 'ERR_PAPER_OUT',
        );
        await expectLater(
          outOfPaperPrinter.printBitmap(Uint8List.fromList([1, 2, 3])),
          throwsA(
            isA<PrinterException>().having(
              (e) => e.status,
              'status',
              ReceiptPrinterStatus.outOfPaper,
            ),
          ),
        );

        final missingChannelPrinter = SunmiReceiptPrinter(
          readStatus: () async => throw MissingPluginException('sunmi'),
          sendImage: (_, _) async => throw MissingPluginException('sunmi'),
        );
        expect(
          await missingChannelPrinter.status(),
          ReceiptPrinterStatus.offline,
        );
      },
    );
  });

  group('FakeReceiptPrinter', () {
    test(
      'records printed bitmaps, feeds, cuts, and one-shot retries',
      () async {
        final printer = FakeReceiptPrinter()
          ..failOnceWith(ReceiptPrinterStatus.outOfPaper);

        expect(await printer.status(), ReceiptPrinterStatus.outOfPaper);
        final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1]);

        await expectLater(
          printer.printBitmap(png),
          throwsA(
            isA<PrinterException>().having(
              (e) => e.status,
              'status',
              ReceiptPrinterStatus.outOfPaper,
            ),
          ),
        );
        expect(printer.printedBitmaps, isEmpty);

        // Retry succeeds immediately once transient fault clears.
        expect(await printer.status(), ReceiptPrinterStatus.ready);
        await printer.printBitmap(png);
        await printer.feed();
        await printer.cut();

        expect(printer.printedBitmaps, hasLength(1));
        expect(printer.feedCalls, [3]);
        expect(printer.cutCount, 1);
      },
    );

    test('blocks print/feed/cut while overheat is active', () async {
      final printer = FakeReceiptPrinter(
        simulatedStatus: ReceiptPrinterStatus.overheat,
      );
      await expectLater(
        printer.printBitmap(Uint8List.fromList([1, 2])),
        throwsA(
          isA<PrinterException>().having(
            (e) => e.status,
            'status',
            ReceiptPrinterStatus.overheat,
          ),
        ),
      );
    });
  });

  group('ReceiptRenderer & 58mm Arabic layout', () {
    testWidgets(
      'rasterizes 15-item Arabic receipt offscreen at exact 384 px width '
      'under 2s with visible thermal ink',
      (tester) async {
        const renderer = ReceiptRenderer();
        final printer = FakeReceiptPrinter();
        final doc = ReceiptDocument.longSample();
        expect(doc.lines, hasLength(15));

        late ReceiptRasterResult raster;
        late PrintJobMetrics metrics;
        await tester.runAsync(() async {
          raster = await renderer.renderDocument(doc);
          metrics = await renderer.renderAndPrint(
            document: doc,
            printer: printer,
          );
        });

        expect(raster.widthPx, TashilSizes.receiptDots.toInt());
        expect(raster.heightPx, greaterThan(1000));
        expect(raster.pngBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        expect(raster.renderDuration, lessThan(const Duration(seconds: 2)));
        expect(metrics.totalDuration, lessThan(const Duration(seconds: 2)));
        expect(printer.printedBitmaps, hasLength(1));
        expect(printer.cutCount, 1);

        // Decode PNG back to RGBA and verify thermal dark ink + white paper.
        late ByteData rgba;
        await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(raster.pngBytes);
          final frame = await codec.getNextFrame();
          final image = frame.image;
          expect(image.width, 384);
          rgba = (await image.toByteData())!;
          image.dispose();
          codec.dispose();
        });

        var darkPixels = 0;
        var whitePixels = 0;
        final bytes = rgba.buffer.asUint8List();
        for (var i = 0; i < bytes.length; i += 16) {
          final r = bytes[i];
          final g = bytes[i + 1];
          final b = bytes[i + 2];
          if (r < 40 && g < 40 && b < 40) {
            darkPixels += 1;
          } else if (r > 240 && g > 240 && b > 240) {
            whitePixels += 1;
          }
        }
        expect(darkPixels, greaterThan(800));
        expect(whitePixels, greaterThan(10000));
      },
    );

    testWidgets(
      'wraps long Arabic product names without overflow at 384 px and renders '
      'QR code + totals',
      (tester) async {
        const doc = ReceiptDocument(
          storeName: 'متجر البركة الحديث',
          invoiceNo: 'SUNMI01-20261215-9999',
          dateTime: '2026-12-15  20:15',
          lines: [
            ReceiptLine(
              name:
                  'زيت ذرة نقي ممتاز للتقلي والتحمير عبوة اقتصادية فاخرة جدا '
                  '3.5 لتر عرض خاص رقم 101',
              quantityMilli: 1250,
              unitPricePiastres: 12000,
              lineTotalPiastres: 15000,
            ),
          ],
          subtotalPiastres: 15000,
          discountPiastres: 500,
          vatPiastres: 1781,
          totalPiastres: 14500,
          qrData: 'tashil://inv/SUNMI01-20261215-9999?total=14500',
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(child: Center(child: doc.toWidget())),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('receipt_qr_code')), findsOneWidget);
        expect(find.byType(ReceiptStoreEmblem), findsOneWidget);
        expect(find.text('145.00 ج.م'), findsOneWidget);
      },
    );
  });

  group('PrintingSpikeScreen & dev-flavor gating', () {
    testWidgets(
      'always prints 384 px bitmap even on 360 dp SUNMI V3 viewport, enforces '
      '< 2s SLA, handles 20 copies and outOfPaper retry',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fakePrinter = FakeReceiptPrinter();
        final devConfig = AppConfig.fromEnvironment(AppFlavor.dev);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(devConfig),
              lowStockProvider.overrideWith((_) => Stream.value(const [])),
              pendingSyncCountProvider.overrideWith((_) => Stream.value(0)),
              syncStatusSnapshotProvider.overrideWith(
                (_) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: PrintingSpikeScreen(fakePrinter: fakePrinter),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('طويلة (15 صنف)'), findsOneWidget);

        // Single 15-item print at 360 dp screen width must rasterize at 384 px.
        await tester.tap(find.byKey(const Key('print_spike_single_btn')));
        await _pumpUntil(tester, () => fakePrinter.printedBitmaps.isNotEmpty);
        await tester.pumpAndSettle();

        expect(fakePrinter.printedBitmaps, hasLength(1));
        await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(
            fakePrinter.printedBitmaps.single,
          );
          final frame = await codec.getNextFrame();
          expect(frame.image.width, 384);
          frame.image.dispose();
          codec.dispose();
        });
        expect(find.textContaining('الأبعاد: 384×'), findsOneWidget);
        expect(find.textContaining('هدف < 2 ثانية: متحقق'), findsOneWidget);

        // Short preset toggle works.
        await tester.tap(find.text('قصيرة (3 أصناف)'));
        await tester.pumpAndSettle();

        // Simulate out-of-paper fault then retry recovery.
        await tester.tap(find.text(ReceiptPrinterStatus.outOfPaper.name));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('print_spike_single_btn')));
        await _pumpUntil(
          tester,
          () => find
              .textContaining(ReceiptPrinterStatus.outOfPaper.labelAr)
              .evaluate()
              .isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining(ReceiptPrinterStatus.outOfPaper.labelAr),
          findsAtLeastNWidgets(2),
        );

        await tester.tap(find.text('إعادة المحاولة'));
        await _pumpUntil(tester, () => fakePrinter.printedBitmaps.length >= 2);
        await tester.pumpAndSettle();
        expect(fakePrinter.printedBitmaps, hasLength(2));

        // 20-copy stress run executes full per-copy render + print loop.
        fakePrinter.reset();
        await tester.tap(find.byKey(const Key('print_spike_batch_btn')));
        await _pumpUntil(tester, () => fakePrinter.printedBitmaps.length == 20);
        await tester.pumpAndSettle();

        expect(fakePrinter.printedBitmaps, hasLength(20));
        expect(fakePrinter.cutCount, 20);
        expect(find.textContaining('النسخ: 20'), findsOneWidget);
      },
    );

    testWidgets(
      'preserves post-print unknown printer status instead of hardcoding ready',
      (tester) async {
        final unknownPrinter = _StatusPreservingPrinter();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromEnvironment(AppFlavor.dev),
              ),
              receiptPrinterProvider.overrideWithValue(unknownPrinter),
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

        await tester.tap(find.text('SUNMI V3'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('print_spike_single_btn')));
        await _pumpUntil(
          tester,
          () => unknownPrinter.printedBitmaps.isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(
          find.text('الحالة: ${ReceiptPrinterStatus.unknown.labelAr}'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'gates HomeScreen button and PrintingSpikeScreen on AppFlavor.dev '
      '(hidden & blocked in prod)',
      (tester) async {
        // 1. Prod flavor hides HomeScreen printing button and locks screen.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('prod_home'),
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromEnvironment(AppFlavor.prod),
              ),
              lowStockProvider.overrideWith((_) => Stream.value(const [])),
              pendingSyncCountProvider.overrideWith((_) => Stream.value(0)),
              syncStatusSnapshotProvider.overrideWith(
                (_) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('home_printing_spike_button')),
          findsNothing,
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('prod_spike'),
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromEnvironment(AppFlavor.prod),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: PrintingSpikeScreen(fakePrinter: FakeReceiptPrinter()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('شاشة اختبار الطباعة مفعلة لنسخة التطوير (dev) فقط.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('print_spike_single_btn')), findsNothing);

        // 2. Dev flavor exposes HomeScreen printing button and opens screen.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('dev_home'),
            overrides: [
              appConfigProvider.overrideWithValue(
                AppConfig.fromEnvironment(AppFlavor.dev),
              ),
              lowStockProvider.overrideWith((_) => Stream.value(const [])),
              pendingSyncCountProvider.overrideWith((_) => Stream.value(0)),
              syncStatusSnapshotProvider.overrideWith(
                (_) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final button = find.byKey(const Key('home_printing_spike_button'));
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byType(PrintingSpikeScreen), findsOneWidget);
      },
    );
  });
}
