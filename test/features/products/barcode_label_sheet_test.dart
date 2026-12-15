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
        expect(find.text('6 نسخة'), findsOneWidget);
        expect(find.text('طباعة'), findsOneWidget);

        // Verify copy count sits beside "طباعة" on the same row at 360dp RTL
        // without overlapping or clipping outside the viewport.
        final countRect = tester.getRect(
          find.byKey(const Key('barcode_label_copies_summary')),
        );
        final printBtnRect = tester.getRect(
          find.byKey(const Key('barcode_label_print_button')),
        );
        expect(countRect.right, lessThanOrEqualTo(360));
        expect(printBtnRect.left, greaterThanOrEqualTo(0));
        // In RTL the copy count is to the right (start) of the print button.
        expect(countRect.left, greaterThanOrEqualTo(printBtnRect.right));
        expect(
          (countRect.center.dy - printBtnRect.center.dy).abs(),
          lessThan(24),
        );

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
      'blocks printing from details sheet when product has no saved barcodes '
      'and routes user to ProductFormScreen to generate and save one first',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        const now = 1700000000000;
        const unitId = '01J0000000VN1T000000000001';
        const prodId = '01J0000000PR0DVCT000000002';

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
                name: 'مخبوزات طازجة بدون باركود',
                baseUnitId: unitId,
                sellingPrice: 1200,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await ProductsFtsIndex(
          db,
        ).upsertProduct(productId: prodId, name: 'مخبوزات طازجة بدون باركود');

        final fakePrinter = FakeReceiptPrinter();

        await tester.pumpWidget(
          ProviderScope(
            key: const Key('barcode_label_no_code_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
              receiptPrinterProvider.overrideWithValue(fakePrinter),
              companyProfileProvider.overrideWith((_) => Stream.value(null)),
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

        // Open product details -> open barcode label sheet.
        await tester.tap(find.text('مخبوزات طازجة بدون باركود'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('product_details_print_label_button')),
        );
        await tester.pumpAndSettle();

        // Must NOT allow printing an unsaved/transient barcode.
        expect(
          find.byKey(const Key('barcode_label_no_saved_barcode_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('barcode_label_print_button')),
          findsNothing,
        );
        expect(fakePrinter.printedBitmaps, isEmpty);

        // Action opens ProductFormScreen in edit mode to generate & save.
        await tester.tap(
          find.byKey(const Key('barcode_label_open_edit_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ProductFormScreen), findsOneWidget);
        expect(find.text('تعديل صنف'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'displays Arabic printer errors cleanly and never prints 0.00 price '
      'when price is zero',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final failingPrinter = FakeReceiptPrinter(
          simulatedStatus: ReceiptPrinterStatus.outOfPaper,
        );
        final validBarcode =
            '290000099999${computeEan13CheckDigit('290000099999')}';

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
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
                  productName: 'صنف بسعر غير محدد',
                  options: <PrintableBarcodeOption>[
                    PrintableBarcodeOption(
                      barcode: validBarcode,
                      pricePiastres: 0,
                      unitName: 'قطعة',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Zero price -> price line hidden automatically (never prints 0.00).
        expect(find.byKey(const Key('barcode_label_price')), findsNothing);
        expect(
          find.text('سعر الصنف غير محدد — سيُطبع بدون سعر.'),
          findsOneWidget,
        );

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
      'ProductFormScreen keeps unsaved generated barcode print disabled until '
      'saved, and blocks printing saved barcode when price field is invalid',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        const now = 1700000000000;
        const unitId = '01J0000000VN1T000000000001';
        const prodId = '01J0000000PR0DVCT000000003';
        final savedBarcode =
            '290000055555${computeEan13CheckDigit('290000055555')}';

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
                name: 'صنف محفوظ',
                baseUnitId: unitId,
                sellingPrice: 2500,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: savedBarcode,
                productId: prodId,
                createdAt: now,
                updatedAt: now,
              ),
            );

        // 1. Create mode: generating internal barcode adds tile with disabled
        //    print button until saved.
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

        expect(find.text('أكواد الباركود (1)'), findsOneWidget);
        final unsavedPrintFinder = find.byTooltip(
          'احفظ الصنف أولاً لطباعة الليبل',
        );
        expect(unsavedPrintFinder, findsOneWidget);
        final unsavedButton = tester.widget<IconButton>(
          find.ancestor(
            of: unsavedPrintFinder,
            matching: find.byType(IconButton),
          ),
        );
        expect(unsavedButton.onPressed, isNull);

        // 2. Edit mode: saved barcode print button is enabled, but clearing the
        //    selling price blocks printing instead of falling back to 0.00.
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
              home: const ProductFormScreen(
                key: ValueKey(prodId),
                productId: prodId,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Clear selling price -> invalid price must block label printing.
        await tester.enterText(
          find.byKey(const Key('product_form_price_field')),
          '',
        );
        await tester.pumpAndSettle();

        final savedPrintBtn = find.byKey(
          Key('product_form_print_barcode_$savedBarcode'),
        );
        await tester.scrollUntilVisible(
          savedPrintBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(savedPrintBtn);
        await tester.pumpAndSettle();

        await tester.tap(savedPrintBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('أدخل سعراً صالحاً أكبر من صفر قبل طباعة الليبل.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('barcode_label_sheet')), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
