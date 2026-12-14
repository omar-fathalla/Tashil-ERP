import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';

import 'harness.dart';

void main() {
  group('MoneyField goldens (SUNMI V3, TAS2-87)', () {
    tashilBrightnessGoldenTests(
      description: 'MoneyField RTL & LTR states',
      fileNamePrefix: 'money_field',
      pumpBeforeTest: pumpNTimes(3, const Duration(milliseconds: 100)),
      whilePerforming: (tester) async {
        await tester.tap(find.byKey(const Key('money_field_focused')));
        await tester.pump(const Duration(milliseconds: 250));
        return null;
      },
      builder: (_) => GoldenTestGroup(
        columns: 2,
        children: [
          tashilScenario(
            name: 'RTL enabled',
            child: MoneyField(
              label: 'سعر البيع',
              initialPiastres: 125050,
              supportingText: 'شامل ضريبة القيمة المضافة',
              onChanged: (_) {},
            ),
          ),
          tashilScenario(
            name: 'RTL focused',
            child: MoneyField(
              key: const Key('money_field_focused'),
              label: 'المبلغ المدفوع',
              initialPiastres: 4550,
              isRequired: true,
              onChanged: (_) {},
            ),
          ),
          tashilScenario(
            name: 'RTL error',
            child: MoneyField(
              label: 'المبلغ المستلم',
              initialPiastres: 0,
              errorText: 'المبلغ يجب أن يكون أكبر من صفر',
              onChanged: (_) {},
            ),
          ),
          tashilScenario(
            name: 'RTL disabled',
            child: MoneyField(
              label: 'الخصم المعتمد',
              initialPiastres: 2500,
              enabled: false,
              onChanged: (_) {},
            ),
          ),
          tashilScenario(
            name: 'RTL read-only',
            child: MoneyField(
              label: 'سعر التكلفة',
              initialPiastres: 9900,
              readOnly: true,
              onChanged: (_) {},
            ),
          ),
          tashilScenario(
            name: 'LTR enabled',
            textDirection: TextDirection.ltr,
            child: MoneyField(
              label: 'Sale price',
              initialPiastres: 125050,
              supportingText: 'Includes 14% VAT',
              onChanged: (_) {},
            ),
          ),
        ],
      ),
    );
  });
}
