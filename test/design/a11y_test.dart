import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/summary_card.dart';

const _sunmiV3 = Size(360, 780);

Widget _a11yApp(Widget body, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: brightness == Brightness.light
        ? TashilTheme.light()
        : TashilTheme.dark(),
    locale: TashilLocale.arabic,
    supportedLocales: TashilLocale.supported,
    localizationsDelegates: TashilLocale.delegates,
    home: Scaffold(body: SafeArea(child: body)),
  );
}

void main() {
  group(
    'Accessibility guidelines — tap targets, labels, contrast (TAS2-88)',
    () {
      for (final brightness in Brightness.values) {
        testWidgets(
          'buttons, button groups, and POS controls meet Android 48dp '
          'tap target, labeled target, and text contrast (${brightness.name})',
          (tester) async {
            tester.view.physicalSize = _sunmiV3 * 2;
            tester.view.devicePixelRatio = 2;
            addTearDown(tester.view.reset);

            final semantics = tester.ensureSemantics();
            try {
              await tester.pumpWidget(
                _a11yApp(
                  brightness: brightness,
                  ListView(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    children: [
                      Wrap(
                        spacing: TashilSpacing.sm,
                        runSpacing: TashilSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton(
                            onPressed: () {},
                            child: const Text('حفظ الفاتورة'),
                          ),
                          OutlinedButton(
                            onPressed: () {},
                            child: const Text('طباعة'),
                          ),
                          IconButton(
                            tooltip: 'مسح الباركود',
                            onPressed: () {},
                            icon: const Icon(Icons.qr_code_scanner_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: TashilSpacing.md),
                      ButtonGroup<String>(
                        size: ButtonGroupSize.m,
                        variant: ButtonGroupVariant.connected,
                        selected: const {'cash'},
                        onSelectionChanged: (_) {},
                        expand: true,
                        items: const [
                          ButtonGroupItem(value: 'cash', label: 'نقدي'),
                          ButtonGroupItem(value: 'credit', label: 'آجل'),
                        ],
                      ),
                      const SizedBox(height: TashilSpacing.md),
                      MoneyField(
                        label: 'سعر البيع',
                        initialPiastres: 4550,
                        onChanged: (_) {},
                      ),
                      const SizedBox(height: TashilSpacing.md),
                      ProductTile(
                        name: 'لبن كامل الدسم 1 لتر',
                        pricePiastres: 4200,
                        stockMilli: 24000,
                        minStockMilli: 5000,
                        unit: 'عبوة',
                        onTap: () {},
                        onAdd: () {},
                      ),
                      const SizedBox(height: TashilSpacing.sm),
                      CartLine(
                        name: 'أرز مصري 1 كجم',
                        unitPricePiastres: 3200,
                        quantityMilli: 2000,
                        lineTotalPiastres: 6400,
                        onQuantityChanged: (_) {},
                        onRemove: () {},
                      ),
                      const SizedBox(height: TashilSpacing.md),
                      const SummaryCard(
                        icon: Icons.receipt_long_outlined,
                        title: 'مبيعات اليوم',
                        subtitle: 'فرع المعادي',
                        trailingValue: '4,500.00 ج.م',
                        facts: [
                          SummaryFact(label: 'الفواتير', value: '18'),
                          SummaryFact(label: 'المرتجع', value: '0'),
                        ],
                      ),
                      const SizedBox(height: TashilSpacing.md),
                      CheckoutBar(
                        totalPiastres: 6400,
                        itemCount: 2,
                        onPay: () {},
                      ),
                    ],
                  ),
                ),
              );
              await tester.pumpAndSettle();

              await expectLater(
                tester,
                meetsGuideline(androidTapTargetGuideline),
              );
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
              );
              await expectLater(tester, meetsGuideline(textContrastGuideline));
            } finally {
              semantics.dispose();
            }
          },
        );
      }

      testWidgets(
        'NumericKeypad meets Android 48dp tap targets, Arabic backspace label, '
        'and text contrast',
        (tester) async {
          tester.view.physicalSize = _sunmiV3 * 2;
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);

          final semantics = tester.ensureSemantics();
          try {
            await tester.pumpWidget(
              _a11yApp(
                Padding(
                  padding: const EdgeInsets.all(TashilSpacing.page),
                  child: NumericKeypad(onKey: (_) {}),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.bySemanticsLabel('مسح'), findsOneWidget);
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            semantics.dispose();
          }
        },
      );
    },
  );
}
