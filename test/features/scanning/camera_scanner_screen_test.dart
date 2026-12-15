import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scan_feedback.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';
import 'package:tashil_erp/features/scanning/camera_barcode_scanner_screen.dart';
import 'package:tashil_erp/features/scanning/camera_scanner_provider.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

class _SpyFeedbackPlayer implements ScanFeedbackPlayer {
  final List<bool> calls = <bool>[];

  @override
  Future<void> playScanSuccess({required bool soundEnabled}) async {
    calls.add(soundEnabled);
  }
}

void main() {
  group('CameraBarcodeScannerScreen (SUNMI V3 360dp RTL, TAS2-10)', () {
    testWidgets(
      'toggles flash torch, deduplicates consecutive reads, triggers '
      'sound/haptic feedback respecting sound_on_scan, and shows scale weight',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final feedback = _SpyFeedbackPlayer();
        final scannedEvents = <ScanEvent>[];
        var observedTorch = false;
        void Function(String, ScanFormat)? triggerDetect;
        void Function(String)? triggerError;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              scanFeedbackPlayerProvider.overrideWithValue(feedback),
              localSettingsProvider.overrideWith(
                (_) => Stream.value(const LocalDeviceSettings()),
              ),
              cameraScannerPreviewBuilderProvider.overrideWithValue((
                context, {
                required torchEnabled,
                required onDetectRaw,
                required onCameraError,
              }) {
                observedTorch = torchEnabled;
                triggerDetect = onDetectRaw;
                triggerError = onCameraError;
                return const SizedBox.expand(key: Key('fake_camera_preview'));
              }),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: CameraBarcodeScannerScreen(
                returnFirstScan: false,
                onScan: scannedEvents.add,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Torch starts off and toggles on/off from AppBar button.
        expect(observedTorch, isFalse);
        await tester.tap(find.byKey(const Key('camera_scanner_torch_button')));
        await tester.pumpAndSettle();
        expect(observedTorch, isTrue);
        expect(find.byTooltip('إيقاف الفلاش'), findsOneWidget);

        await tester.tap(find.byKey(const Key('camera_scanner_torch_button')));
        await tester.pumpAndSettle();
        expect(observedTorch, isFalse);

        // 2. Scan scale barcode `2012345015008` twice consecutively ->
        //    only 1 accepted event, 1 feedback call, displays 1.5 كجم.
        triggerDetect!('2012345015008', ScanFormat.ean13);
        triggerDetect!('2012345015008', ScanFormat.ean13);
        await tester.pumpAndSettle();

        expect(scannedEvents, hasLength(1));
        expect(scannedEvents.single.lookupBarcode, '2012345');
        expect(scannedEvents.single.parsedScale?.weightMilli, 1500);
        expect(feedback.calls, [true]);
        expect(
          find.byKey(const Key('camera_scanner_last_scan')),
          findsOneWidget,
        );
        expect(find.text('1.5 كجم'), findsOneWidget);

        // 3. Different Code128 barcode immediately accepted.
        triggerDetect!('TSH-CODE-128', ScanFormat.code128);
        await tester.pumpAndSettle();
        expect(scannedEvents, hasLength(2));
        expect(feedback.calls, [true, true]);

        // 4. Camera error displays Arabic error state cleanly.
        triggerError!('تم رفض صلاحية الكاميرا.');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('camera_scanner_error_text')),
          findsOneWidget,
        );
        expect(find.text('تم رفض صلاحية الكاميرا.'), findsOneWidget);
        expect(find.text('إغلاق'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'displays price-encoded scale barcode in EGP and formats camera errors',
      (tester) async {
        expect(
          arabicCameraScannerError(MobileScannerErrorCode.permissionDenied),
          contains('صلاحية الكاميرا'),
        );
        expect(
          arabicCameraScannerError(MobileScannerErrorCode.unsupported),
          contains('غير مدعومة'),
        );
        expect(
          arabicCameraScannerError(MobileScannerErrorCode.genericError),
          contains('تعذّر تشغيل الكاميرا'),
        );

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        void Function(String, ScanFormat)? triggerDetect;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              scanFeedbackPlayerProvider.overrideWithValue(
                _SpyFeedbackPlayer(),
              ),
              localSettingsProvider.overrideWith(
                (_) => Stream.value(const LocalDeviceSettings()),
              ),
              scaleBarcodeConfigProvider.overrideWithValue(
                const ScaleBarcodeConfig(
                  prefixes: <String>['22'],
                  valueType: ScaleValueType.price,
                  valueDecimals: 2,
                ),
              ),
              cameraScannerPreviewBuilderProvider.overrideWithValue((
                context, {
                required torchEnabled,
                required onDetectRaw,
                required onCameraError,
              }) {
                triggerDetect = onDetectRaw;
                return const SizedBox.expand(key: Key('fake_camera_preview'));
              }),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const CameraBarcodeScannerScreen(returnFirstScan: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        triggerDetect!('2200123045509', ScanFormat.ean13);
        await tester.pumpAndSettle();

        expect(find.textContaining('45.50'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProductSearchScreen camera scan button opens scanner and searches by '
      'scanned barcode',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        const now = 1700000000000;
        const unitId = '01J0000000VN1T000000000001';
        const prodId = '01J0000000PR0DVCT000000001';
        await db
            .into(db.units)
            .insert(
              UnitsCompanion.insert(
                id: unitId,
                name: 'قطعة',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: prodId,
                name: 'عصير تفاح 1 لتر',
                baseUnitId: unitId,
                sellingPrice: 2800,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await ProductsFtsIndex(db)
            .upsertProduct(productId: prodId, name: 'عصير تفاح 1 لتر');
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: '6221000777888',
                productId: prodId,
                createdAt: now,
                updatedAt: now,
              ),
            );

        final feedback = _SpyFeedbackPlayer();
        void Function(String, ScanFormat)? triggerDetect;

        await tester.pumpWidget(
          ProviderScope(
            key: const Key('product_search_camera_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              scanFeedbackPlayerProvider.overrideWithValue(feedback),
              localSettingsProvider.overrideWith(
                (_) =>
                    Stream.value(const LocalDeviceSettings(soundOnScan: false)),
              ),
              cameraScannerPreviewBuilderProvider.overrideWithValue((
                context, {
                required torchEnabled,
                required onDetectRaw,
                required onCameraError,
              }) {
                triggerDetect = onDetectRaw;
                return const SizedBox.expand(key: Key('fake_camera_preview'));
              }),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap camera scan icon in search screen -> opens scanner.
        await tester.tap(find.byKey(const Key('product_search_scan_button')));
        await tester.pumpAndSettle();
        expect(find.byType(CameraBarcodeScannerScreen), findsOneWidget);

        // Emit barcode -> pops scanner with ScanEvent & filters search results.
        triggerDetect!('6221000777888', ScanFormat.ean13);
        await tester.pumpAndSettle();

        expect(find.byType(CameraBarcodeScannerScreen), findsNothing);
        expect(feedback.calls, [false]);
        expect(find.text('عصير تفاح 1 لتر'), findsOneWidget);
        expect(find.textContaining('6221000777888'), findsWidgets);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
