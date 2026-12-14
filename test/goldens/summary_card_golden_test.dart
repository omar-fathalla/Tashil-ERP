import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/widgets/summary_card.dart';

import 'harness.dart';

void main() {
  group('SummaryCard goldens (SUNMI V3, TAS2-87)', () {
    tashilBrightnessGoldenTests(
      description: 'SummaryCard RTL & LTR states',
      fileNamePrefix: 'summary_card',
      builder: (_) => GoldenTestGroup(
        columns: 2,
        children: [
          tashilScenario(
            name: 'RTL full shift summary',
            child: Builder(
              builder: (context) {
                final cs = Theme.of(context).colorScheme;
                return SummaryCard(
                  icon: Icons.point_of_sale_outlined,
                  title: 'وردية الصباح',
                  subtitle: 'فرع المعادي · كاشير 1',
                  trailingValue: '12,450.50 ج.م',
                  trailingCaption: 'الإجمالي',
                  labels: [
                    SummaryLabel(
                      'مفتوحة',
                      container: cs.secondaryContainer,
                      onContainer: cs.onSecondaryContainer,
                    ),
                  ],
                  facts: const [
                    SummaryFact(label: 'الفواتير', value: '48'),
                    SummaryFact(label: 'النقدي', value: '9,200.00'),
                    SummaryFact(label: 'الآجل', value: '3,250.50'),
                  ],
                  onTap: () {},
                );
              },
            ),
          ),
          tashilScenario(
            name: 'RTL muted zero state',
            child: const SummaryCard(
              icon: Icons.receipt_long_outlined,
              title: 'وردية المساء',
              subtitle: 'لم تبدأ بعد',
              trailingValue: '0.00 ج.م',
              trailingCaption: 'الإجمالي',
              trailingMuted: true,
              facts: [
                SummaryFact(label: 'الفواتير', value: '0'),
                SummaryFact(label: 'المرتجع', value: '0'),
              ],
            ),
          ),
          tashilScenario(
            name: 'RTL with action menu',
            child: SummaryCard(
              icon: Icons.storefront_outlined,
              title: 'مبيعات اليوم',
              subtitle: 'جهاز POS-01',
              trailingValue: '4,500.00 ج.م',
              trailingIcon: Icons.trending_up_rounded,
              trailingCaption: 'صافي',
              action: IconButton(
                tooltip: 'خيارات',
                onPressed: () {},
                icon: const Icon(Icons.more_vert),
              ),
              onTap: () {},
            ),
          ),
          tashilScenario(
            name: 'LTR counterpart',
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                final cs = Theme.of(context).colorScheme;
                return SummaryCard(
                  icon: Icons.point_of_sale_outlined,
                  title: 'Morning shift',
                  subtitle: 'Maadi branch · Cashier 1',
                  trailingValue: '12,450.50 EGP',
                  trailingCaption: 'Total',
                  labels: [
                    SummaryLabel(
                      'Open',
                      container: cs.secondaryContainer,
                      onContainer: cs.onSecondaryContainer,
                    ),
                  ],
                  facts: const [
                    SummaryFact(label: 'Invoices', value: '48'),
                    SummaryFact(label: 'Cash', value: '9,200.00'),
                  ],
                  onTap: () {},
                );
              },
            ),
          ),
        ],
      ),
    );
  });
}
