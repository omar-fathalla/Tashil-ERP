import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';

import 'harness.dart';

void main() {
  group('POS widgets goldens (SUNMI V3, TAS2-87)', () {
    tashilBrightnessGoldenTests(
      description: 'ProductTile, CartLine, StockBadge & SyncStatusLabel',
      fileNamePrefix: 'pos_widgets_catalog',
      builder: (_) => GoldenTestGroup(
        columns: 2,
        children: [
          tashilScenario(
            name: 'ProductTile RTL in-stock',
            padding: EdgeInsets.zero,
            child: ProductTile(
              name: 'لبن كامل الدسم 1 لتر',
              pricePiastres: 4200,
              stockMilli: 24000,
              minStockMilli: 5000,
              unit: 'عبوة',
              onTap: () {},
              onAdd: () {},
            ),
          ),
          tashilScenario(
            name: 'ProductTile RTL low & out-of-stock',
            padding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProductTile(
                  name: 'سكر أبيض فاخر 1 كجم',
                  pricePiastres: 3550,
                  stockMilli: 3000,
                  minStockMilli: 5000,
                  unit: 'كيس',
                  onTap: () {},
                  onAdd: () {},
                ),
                const Divider(height: 1),
                const ProductTile(
                  name: 'زيت عباد الشمس 1 لتر',
                  pricePiastres: 8500,
                  stockMilli: 0,
                  minStockMilli: 5000,
                  unit: 'زجاجة',
                ),
              ],
            ),
          ),
          tashilScenario(
            name: 'ProductTile LTR counterpart',
            textDirection: TextDirection.ltr,
            padding: EdgeInsets.zero,
            child: ProductTile(
              name: 'Full Cream Milk 1L',
              pricePiastres: 4200,
              stockMilli: 24000,
              minStockMilli: 5000,
              unit: 'pack',
              onTap: () {},
              onAdd: () {},
            ),
          ),
          tashilScenario(
            name: 'CartLine RTL states (min & multi)',
            padding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CartLine(
                  name: 'أرز مصري 1 كجم',
                  unitPricePiastres: 3200,
                  quantityMilli: 1000,
                  lineTotalPiastres: 3200,
                  onQuantityChanged: (_) {},
                  onRemove: () {},
                ),
                const Divider(height: 1),
                CartLine(
                  name: 'شاي ناعم 250 جم',
                  unitPricePiastres: 4850,
                  quantityMilli: 3000,
                  lineTotalPiastres: 14550,
                  onQuantityChanged: (_) {},
                  onRemove: () {},
                ),
              ],
            ),
          ),
          tashilScenario(
            name: 'CartLine LTR counterpart',
            textDirection: TextDirection.ltr,
            padding: EdgeInsets.zero,
            child: CartLine(
              name: 'Egyptian Rice 1kg',
              unitPricePiastres: 3200,
              quantityMilli: 2000,
              lineTotalPiastres: 6400,
              onQuantityChanged: (_) {},
              onRemove: () {},
            ),
          ),
          tashilScenario(
            name: 'StockBadge & SyncStatusLabel RTL / LTR',
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.sm,
                  children: [
                    StockBadge(
                      quantityMilli: 24000,
                      minStockMilli: 5000,
                      unit: 'عبوة',
                    ),
                    StockBadge(
                      quantityMilli: 4000,
                      minStockMilli: 5000,
                      unit: 'كيس',
                    ),
                    StockBadge(
                      quantityMilli: 0,
                      minStockMilli: 5000,
                      unit: 'قطعة',
                    ),
                  ],
                ),
                SizedBox(height: TashilSpacing.md),
                Wrap(
                  spacing: TashilSpacing.md,
                  runSpacing: TashilSpacing.sm,
                  children: [
                    SyncStatusLabel(SyncState.synced),
                    SyncStatusLabel(SyncState.pending),
                    SyncStatusLabel(SyncState.failed),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    tashilBrightnessGoldenTests(
      description: 'CheckoutBar & NumericKeypad states',
      fileNamePrefix: 'pos_widgets_checkout',
      builder: (_) => GoldenTestGroup(
        columns: 2,
        children: [
          tashilScenario(
            name: 'CheckoutBar RTL enabled',
            padding: EdgeInsets.zero,
            child: CheckoutBar(
              totalPiastres: 125050,
              itemCount: 5,
              onPay: () {},
            ),
          ),
          tashilScenario(
            name: 'CheckoutBar RTL disabled',
            padding: EdgeInsets.zero,
            child: const CheckoutBar(
              totalPiastres: 0,
              itemCount: 0,
              onPay: null,
            ),
          ),
          tashilScenario(
            name: 'CheckoutBar LTR counterpart',
            textDirection: TextDirection.ltr,
            padding: EdgeInsets.zero,
            child: CheckoutBar(
              totalPiastres: 125050,
              itemCount: 5,
              onPay: () {},
            ),
          ),
          tashilScenario(
            name: 'NumericKeypad decimal',
            child: NumericKeypad(onKey: (_) {}, allowDecimal: true),
          ),
          tashilScenario(
            name: 'NumericKeypad integer (00)',
            child: NumericKeypad(onKey: (_) {}, allowDecimal: false),
          ),
        ],
      ),
    );
  });
}
