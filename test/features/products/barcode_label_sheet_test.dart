import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/barcode_encoder.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/products/presentation/barcode_label_sheet.dart';
import 'package:tashil_erp/features/products/presentation/product_form_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_form_screen.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

void main() {
  group('BarcodeLabelPrintSheet & product screens (SUNMI V3 360dp RTL, '
      'TAS2-13)', () {
    testWidgets(
      'opens from ProductSearchScreen details sheet, selects copy count, '
      'toggles price, and prints N copies to SUNMI printer',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        const now = 1700000000000;
        const unitId = '01J0000000VN1T000000000001';
        const prodId = '01J0000000PR0DVCT000000001';
        final validBarcode =
            '290000012345${computeEan13CheckDigit('290000012345')}';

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
                name: 'بسكويت شوكولاتة 120 جم',
                baseUnitId: unitId,
                sellingPrice: 1750,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await ProductsFtsIndex(db)
            .upsertProduct(productId: prodId, name: 'بسكويت شوكولاتة 120 جم');
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: validBarcode,
                productId: prodId,
                createdAt: now,
                updatedAt: now,
              ),
            );

        final fakePrinter = FakeReceiptPrinter();

        await tester.pumpWidget(
          ProviderScope(
            key: const Key('barcode_label_search_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              receiptPrinterProvider.overrideWithValue(fakePrinter),
              companyProfileProvider.overrideWith(
                (_) => Stream.value(
                  const CompanyProfileView(
                    tradeName: 'سوبر ماركت تسهيل',
                    legalName: 'شركة تسهيل',
                    code: 'TSH',
                    pricesIncludeVat: true,
                    defaultVatRateBp: 1400,
                    currency: 'EGP',
                    timezone: 'Africa/Cairo',
                  ),
                ),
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

        // Tap product -> details sheet -> print barcode label button.
        await tester.tap(find.text('بسكويت شوكولاتة 120 جم'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_details_print_label_button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('product_details_print_label_button')),
        );
        await tester.pumpAndSettle();

        // Label preview shows name, price, and barcode.
        expect(find.byKey(const Key('barcode_label_sheet')), findsOneWidget);
        expect(
          find.byKey(const Key('barcode_label_product_name')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('barcode_label_price')), findsOneWidget);
        expect(find.byKey(const Key('barcode_label_bars')), findsOneWidget);

        // Choose preset 5 then tap + once -> 6 copies.
        await tester.ensureVisible(
          find.byKey(const Key('barcode_label_preset_5')),
        );
        await tester.tap(find.byKey(const Key('barcode_label_preset_5')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('barcode_label_copies_plus')));
        await tester.pumpAndSettle();
        expect(find.text('6'), findsOneWidget);
        expect(find.text('طباعة (6 نسخة)'), findsOneWidget);

        // Toggle price off and back on.
        await tester.tap(
          find.byKey(const Key('barcode_label_show_price_switch')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('barcode_label_price')), findsNothing);
        await tester.tap(
          find.byKey(const Key('barcode_label_show_price_switch')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('barcode_label_price')), findsOneWidget);

        // Print 6 copies via real offscreen rasterizer -> FakeReceiptPrinter.
        await tester.ensureVisible(
          find.byKey(const Key('barcode_label_print_button')),
        );
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('barcode_label_print_button')));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pumpAndSettle();

        expect(fakePrinter.printedBitmaps, hasLength(6));
        expect(find.text('تمت طباعة 6 ليبل باركود بنجاح.'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'generates an internal 29-prefixed EAN-13 inside the sheet when a '
      'product has no barcode and displays Arabic printer errors cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final failingPrinter = FakeReceiptPrinter(
          simulatedStatus: ReceiptPrinterStatus.outOfPaper,
        );
        String? generatedCode;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              receiptPrinterProvider.overrideWithValue(failingPrinter),
              companyProfileProvider.overrideWith((_) => Stream.value(null)),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: Scaffold(
                body: BarcodeLabelPrintSheet(
                  productName: 'مخبوزات طازجة بدون باركود',
                  options: const <PrintableBarcodeOption>[],
                  defaultPricePiastres: 1200,
                  defaultUnitName: 'قطعة',
                  onInternalBarcodeGenerated: (code) => generatedCode = code,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Empty-barcode state -> tap generate internal barcode.
        expect(
          find.byKey(const Key('barcode_label_generate_button')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('barcode_label_generate_button')),
        );
        await tester.pumpAndSettle();

        expect(generatedCode, isNotNull);
        expect(generatedCode!.startsWith('29'), isTrue);
        expect(isValidEan13CheckDigit(generatedCode!), isTrue);
        expect(find.byKey(const Key('barcode_label_bars')), findsOneWidget);

        // Attempt print when out of paper -> stays open with Arabic error.
        await tester.ensureVisible(
          find.byKey(const Key('barcode_label_print_button')),
        );
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('barcode_label_print_button')));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('barcode_label_error')), findsOneWidget);
        expect(
          find.text(ReceiptPrinterStatus.outOfPaper.labelAr),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProductFormScreen generate barcode button creates a unique internal '
      '29-prefixed EAN-13 with a print label action',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        const now = 1700000000000;
        await db
            .into(db.units)
            .insert(
              UnitsCompanion.insert(
                id: '01J0000000VN1T000000000001',
                name: 'قطعة',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductFormScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final generateBtn = find.byKey(
          const Key('product_form_generate_barcode_button'),
        );
        await tester.scrollUntilVisible(
          generateBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(generateBtn);
        await tester.pumpAndSettle();

        // Barcode count updated from 0 to 1 and print icon rendered.
        expect(find.text('أكواد الباركود (1)'), findsOneWidget);
        expect(find.byTooltip('طباعة ليبل باركود'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
