import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/scanning/scan_feedback.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';
import 'package:tashil_erp/features/scanning/barcode_scanner_listener.dart';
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

/// Maps an ASCII digit/letter/dash character to its [LogicalKeyboardKey].
LogicalKeyboardKey _logicalKeyForChar(String ch) {
  return switch (ch) {
    '0' => LogicalKeyboardKey.digit0,
    '1' => LogicalKeyboardKey.digit1,
    '2' => LogicalKeyboardKey.digit2,
    '3' => LogicalKeyboardKey.digit3,
    '4' => LogicalKeyboardKey.digit4,
    '5' => LogicalKeyboardKey.digit5,
    '6' => LogicalKeyboardKey.digit6,
    '7' => LogicalKeyboardKey.digit7,
    '8' => LogicalKeyboardKey.digit8,
    '9' => LogicalKeyboardKey.digit9,
    '-' => LogicalKeyboardKey.minus,
    'a' || 'A' => LogicalKeyboardKey.keyA,
    'b' || 'B' => LogicalKeyboardKey.keyB,
    't' || 'T' => LogicalKeyboardKey.keyT,
    's' || 'S' => LogicalKeyboardKey.keyS,
    'h' || 'H' => LogicalKeyboardKey.keyH,
    _ => LogicalKeyboardKey.keyX,
  };
}

/// Simulates a hardware Bluetooth HID / USB OTG scanner typing [code] + Enter
/// at [stepMs] ms per keystroke against Flutter's real [HardwareKeyboard].
Future<void> _simulateHardwareKeys(
  WidgetTester tester,
  String code, {
  required int Function() getClock,
  required void Function(int) setClock,
  int stepMs = 15,
  bool pressEnter = true,
}) async {
  for (final ch in code.split('')) {
    final key = _logicalKeyForChar(ch);
    await tester.sendKeyEvent(key);
    setClock(getClock() + stepMs);
  }
  if (pressEnter) {
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  }
}

void main() {
  group('BarcodeScannerListener (TAS2-11, SUNMI V3 360dp RTL)', () {
    testWidgets(
      'AC #1: captures external barcode scan globally when NO text field is '
      'focused and triggers scan feedback respecting sound_on_scan',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var nowMs = 10000;
        final feedback = _SpyFeedbackPlayer();
        final scanned = <ScanEvent>[];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              scannerClockProvider.overrideWithValue(() => nowMs),
              scanFeedbackPlayerProvider.overrideWithValue(feedback),
              localSettingsProvider.overrideWith(
                (_) =>
                    Stream.value(const LocalDeviceSettings(soundOnScan: false)),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: BarcodeScannerListener(
                onScan: scanned.add,
                child: const Scaffold(
                  body: Center(child: Text('شاشة البيع بدون حقل نص')),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Confirm no EditableText exists anywhere in the tree.
        expect(find.byType(EditableText), findsNothing);

        await _simulateHardwareKeys(
          tester,
          '2012345015008',
          getClock: () => nowMs,
          setClock: (v) => nowMs = v,
        );
        await tester.pumpAndSettle();

        expect(scanned, hasLength(1));
        expect(scanned.single.source, ScanSource.keyboardWedge);
        expect(scanned.single.lookupBarcode, '2012345');
        expect(scanned.single.parsedScale?.weightMilli, 1500);
        expect(feedback.calls, [false]);
      },
    );

    testWidgets(
      'AC #2: slow human typing stays in focused TextField while rapid '
      'scanner burst fires onScan and strips leaked chars from TextField',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var nowMs = 50000;
        final scanned = <ScanEvent>[];
        final controller = TextEditingController(text: 'ملاحظة ');
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              scannerClockProvider.overrideWithValue(() => nowMs),
              scanFeedbackPlayerProvider.overrideWithValue(
                _SpyFeedbackPlayer(),
              ),
              localSettingsProvider.overrideWith(
                (_) => Stream.value(const LocalDeviceSettings()),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: BarcodeScannerListener(
                onScan: scanned.add,
                child: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      key: const Key('cashier_notes_field'),
                      controller: controller,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Focus the text field and place caret at end.
        await tester.tap(find.byKey(const Key('cashier_notes_field')));
        await tester.pump();
        controller.selection = TextSelection.collapsed(
          offset: controller.text.length,
        );

        // 1. Slow human typing (150 ms/key) -> must NOT trigger onScan.
        await _simulateHardwareKeys(
          tester,
          '123456',
          getClock: () => nowMs,
          setClock: (v) => nowMs = v,
          stepMs: 150,
        );
        await tester.pumpAndSettle();
        expect(scanned, isEmpty);

        // 2. Rapid hardware burst while field still focused: simulate the OS
        //    delivering the characters into the focused controller as well as
        //    HardwareKeyboard events -> listener fires onScan AND strips the
        //    leaked barcode from the field, keeping prior text intact!
        nowMs += 500;
        final beforeBurst = controller.text;
        const burst = '6221000777888';
        for (final ch in burst.split('')) {
          controller.value = TextEditingValue(
            text: '${controller.text}$ch',
            selection: TextSelection.collapsed(
              offset: controller.text.length + 1,
            ),
          );
          await tester.sendKeyEvent(_logicalKeyForChar(ch));
          nowMs += 15;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(scanned, hasLength(1));
        expect(scanned.single.normalizedCode, burst);
        expect(controller.text, beforeBurst);
      },
    );

    testWidgets(
      'only the topmost active route receives external scans when a child '
      'route is pushed',
      (tester) async {
        var nowMs = 80000;
        final bgScans = <ScanEvent>[];
        final topScans = <ScanEvent>[];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              scannerClockProvider.overrideWithValue(() => nowMs),
              scanFeedbackPlayerProvider.overrideWithValue(
                _SpyFeedbackPlayer(),
              ),
              localSettingsProvider.overrideWith(
                (_) => Stream.value(const LocalDeviceSettings()),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: BarcodeScannerListener(
                onScan: bgScans.add,
                child: Builder(
                  builder: (context) => Scaffold(
                    body: FilledButton(
                      key: const Key('push_child_route'),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => BarcodeScannerListener(
                              onScan: topScans.add,
                              child: const Scaffold(body: Text('شاشة فرعية')),
                            ),
                          ),
                        );
                      },
                      child: const Text('فتح شاشة فرعية'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('push_child_route')));
        await tester.pumpAndSettle();

        await _simulateHardwareKeys(
          tester,
          '6221000555444',
          getClock: () => nowMs,
          setClock: (v) => nowMs = v,
        );
        await tester.pumpAndSettle();

        expect(bgScans, isEmpty);
        expect(topScans, hasLength(1));
        expect(topScans.single.normalizedCode, '6221000555444');
      },
    );

    testWidgets(
      'ProductSearchScreen responds to external Bluetooth/USB scanner without '
      'focusing the search field',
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
                name: 'جبنة رومي قديم',
                baseUnitId: unitId,
                sellingPrice: 18500,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await ProductsFtsIndex(db)
            .upsertProduct(productId: prodId, name: 'جبنة رومي قديم');
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: '6221000999000',
                productId: prodId,
                createdAt: now,
                updatedAt: now,
              ),
            );

        var nowMs = 90000;
        await tester.pumpWidget(
          ProviderScope(
            key: const Key('product_search_wedge_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              scannerClockProvider.overrideWithValue(() => nowMs),
              scanFeedbackPlayerProvider.overrideWithValue(
                _SpyFeedbackPlayer(),
              ),
              localSettingsProvider.overrideWith(
                (_) => Stream.value(const LocalDeviceSettings()),
              ),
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

        // Do NOT tap or focus the search bar — fire external scanner directly.
        await _simulateHardwareKeys(
          tester,
          '6221000999000',
          getClock: () => nowMs,
          setClock: (v) => nowMs = v,
        );
        await tester.pumpAndSettle();

        expect(find.text('جبنة رومي قديم'), findsOneWidget);
        expect(find.textContaining('6221000999000'), findsWidgets);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
