import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';

import 'harness.dart';

void main() {
  group('TashilTextField goldens (SUNMI V3, TAS2-87)', () {
    tashilBrightnessGoldenTests(
      description: 'TashilTextField RTL & LTR states',
      fileNamePrefix: 'text_fields',
      pumpBeforeTest: pumpNTimes(3, const Duration(milliseconds: 100)),
      builder: (_) => GoldenTestGroup(
        columns: 2,
        children: [
          tashilScenario(
            name: 'RTL enabled (required + helper)',
            child: const TashilTextField(
              label: 'اسم الصنف',
              isRequired: true,
              supportingText: 'يظهر كما هو على الإيصال الحراري',
              leadingIcon: Icons.inventory_2_outlined,
            ),
          ),
          tashilScenario(
            name: 'RTL focused',
            child: FocusedGoldenWrapper(
              builder: (_, focusNode) => TashilTextField(
                label: 'الباركود',
                focusNode: focusNode,
                leadingIcon: Icons.qr_code_scanner_outlined,
                textDirection: TextDirection.ltr,
              ),
            ),
          ),
          tashilScenario(
            name: 'RTL valid',
            child: const TashilTextField(
              label: 'رقم هاتف العميل',
              valid: true,
              prefixText: '+20 ',
              textDirection: TextDirection.ltr,
            ),
          ),
          tashilScenario(
            name: 'RTL error',
            child: const TashilTextField(
              label: 'كود الصنف',
              isRequired: true,
              errorText: 'كود الصنف مسجل بالفعل لصنف آخر',
            ),
          ),
          tashilScenario(
            name: 'RTL disabled',
            child: const TashilTextField(
              label: 'الفرع',
              enabled: false,
              supportingText: 'محدد تلقائياً حسب الجهاز',
            ),
          ),
          tashilScenario(
            name: 'LTR counterpart',
            textDirection: TextDirection.ltr,
            child: const TashilTextField(
              label: 'Customer name',
              isRequired: true,
              supportingText: 'Optional for cash sales',
              leadingIcon: Icons.person_outline,
            ),
          ),
        ],
      ),
    );
  });
}
