import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/summary_card.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/playground/playground_screen.dart';
import 'package:tashil_erp/main_playground.dart';

/// SUNMI V3 compact terminal width (720px @2x = 360dp).
const _sunmiV3 = Size(360, 780);

Widget _buildKeyComponentsHarness(double textScale) {
  return MaterialApp(
    theme: TashilTheme.light(),
    locale: TashilLocale.arabic,
    supportedLocales: TashilLocale.supported,
    localizationsDelegates: TashilLocale.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      appBar: AppBar(title: const Text('نقطة البيع')),
      body: ListView(
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          SummaryCard(
            icon: Icons.point_of_sale_outlined,
            title: 'وردية الصباح',
            subtitle: 'فرع المعادي · كاشير 1',
            trailingValue: '12,450.50 ج.م',
            trailingCaption: 'الإجمالي',
            facts: const [
              SummaryFact(label: 'الفواتير', value: '48'),
              SummaryFact(label: 'النقدي', value: '9,200.00'),
              SummaryFact(label: 'الآجل', value: '3,250.50'),
            ],
          ),
          const SizedBox(height: TashilSpacing.md),
          MoneyField(
            label: 'المبلغ المدفوع',
            initialPiastres: 125050,
            onChanged: (_) {},
          ),
          const SizedBox(height: TashilSpacing.md),
          const TashilTextField(
            label: 'اسم العميل',
            supportingText: 'اختياري للفواتير النقدية',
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
              ButtonGroupItem(value: 'card', label: 'بطاقة'),
              ButtonGroupItem(value: 'credit', label: 'آجل'),
            ],
          ),
          const SizedBox(height: TashilSpacing.md),
          ProductTile(
            name: 'سكر أبيض فاخر 1 كجم عبوة اقتصادية',
            pricePiastres: 3550,
            stockMilli: 12000,
            minStockMilli: 5000,
            unit: 'كيس',
            onTap: () {},
            onAdd: () {},
          ),
          CartLine(
            name: 'زيت عباد الشمس 1 لتر',
            unitPricePiastres: 8500,
            quantityMilli: 2000,
            lineTotalPiastres: 17000,
            onQuantityChanged: (_) {},
            onRemove: () {},
          ),
          const SizedBox(height: TashilSpacing.md),
          const SyncStatusLabel(SyncState.pending),
          const SizedBox(height: TashilSpacing.md),
          NumericKeypad(onKey: (_) {}),
          const SizedBox(height: TashilSpacing.md),
          CheckoutBar(totalPiastres: 125050, itemCount: 5, onPay: () {}),
        ],
      ),
    ),
  );
}

void main() {
  group('Text scale overflow guards on 360dp SUNMI V3 (TAS2-88)', () {
    for (final scale in const <double>[1.0, 1.3, 2.0]) {
      testWidgets(
        'key POS & M3 components render at ${scale}x text scale with zero overflow',
        (tester) async {
          tester.view.physicalSize = _sunmiV3 * 2;
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(_buildKeyComponentsHarness(scale));
          await tester.pumpAndSettle();

          // Scroll the full list so every widget is built and laid out.
          final scrollable = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          for (var i = 0; i < 20 && scrollable.position.extentAfter > 0; i++) {
            scrollable.position.jumpTo(
              (scrollable.position.pixels + 350).clamp(
                0,
                scrollable.position.maxScrollExtent,
              ),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }

          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or layout exception at ${scale}x text scale',
          );
        },
      );
    }

    for (final scale in const <double>[1.0, 1.3, 2.0]) {
      testWidgets(
        'PlaygroundApp renders at ${scale}x text scale on 360dp width without overflow',
        (tester) async {
          tester.view.physicalSize = _sunmiV3 * 2;
          tester.view.devicePixelRatio = 2;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);

          await tester.pumpWidget(const PlaygroundApp());
          for (var i = 0; i < 15; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }

          // Visit every top-level Playground tab to ensure zero RenderFlex
          // overflow across the entire showcase at this text scale.
          final tabCount = PlaygroundScreen.tabs.length;
          for (var i = 0; i < tabCount; i++) {
            DefaultTabController.of(
              tester.element(find.byType(TabBarView).first),
            ).animateTo(i);
            for (var p = 0; p < 10; p++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            expect(
              tester.takeException(),
              isNull,
              reason: 'Playground tab $i overflowed at ${scale}x text scale',
            );
          }
        },
      );
    }
  });
}
