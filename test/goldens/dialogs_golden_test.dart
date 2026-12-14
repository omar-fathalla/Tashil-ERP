import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/dialogs.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';

import 'harness.dart';

void main() {
  group('Dialogs goldens (SUNMI V3, TAS2-87)', () {
    tashilBrightnessGoldenTests(
      description: 'AlertDialog, choice dialog & FormDialog RTL/LTR',
      fileNamePrefix: 'dialogs',
      // FormDialog(saving: true) animates CircularProgressIndicator indefinitely.
      pumpBeforeTest: pumpNTimes(2, const Duration(milliseconds: 50)),
      builder: (_) => GoldenTestGroup(
        columns: 2,
        children: [
          tashilScenario(
            name: 'AlertDialog RTL confirm discard',
            padding: EdgeInsets.zero,
            child: AlertDialog(
              title: const Text('تتجاهل التعديلات؟'),
              content: const Text('التعديلات اللي ما اتحفظتش هتضيع.'),
              actions: [
                TextButton(onPressed: () {}, child: const Text('كمّل تعديل')),
                TextButton(onPressed: () {}, child: const Text('تجاهل')),
              ],
            ),
          ),
          tashilScenario(
            name: 'Choice dialog RTL (disabled confirm)',
            padding: EdgeInsets.zero,
            child: AlertDialog(
              title: const Text('اختر سبب المرتجع'),
              contentPadding: const EdgeInsets.only(top: TashilSpacing.md),
              content: SizedBox(
                width: 280,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Divider(),
                    RadioGroup<String>(
                      groupValue: null,
                      onChanged: (_) {},
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RadioListTile<String>(
                            value: 'damaged',
                            title: Text('تالف عند التسليم'),
                          ),
                          RadioListTile<String>(
                            value: 'wrong_item',
                            title: Text('صنف غير مطابق'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () {}, child: const Text('إلغاء')),
                const TextButton(onPressed: null, child: Text('تأكيد')),
              ],
            ),
          ),
          tashilScenario(
            name: 'FormDialog RTL compact (SUNMI V3)',
            padding: EdgeInsets.zero,
            height: 320,
            child: FormDialog(
              title: 'صنف جديد',
              saveLabel: 'حفظ',
              onSave: () {},
              dirty: false,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TashilTextField(label: 'اسم الصنف', isRequired: true),
                  SizedBox(height: TashilSpacing.md),
                  TashilTextField(label: 'الباركود'),
                ],
              ),
            ),
          ),
          tashilScenario(
            name: 'FormDialog RTL saving state',
            padding: EdgeInsets.zero,
            height: 260,
            child: FormDialog(
              title: 'تعديل الصنف',
              saveLabel: 'حفظ',
              onSave: () {},
              dirty: true,
              saving: true,
              child: const TashilTextField(label: 'اسم الصنف', enabled: false),
            ),
          ),
          tashilScenario(
            name: 'AlertDialog LTR counterpart',
            textDirection: TextDirection.ltr,
            padding: EdgeInsets.zero,
            child: AlertDialog(
              title: const Text('Discard changes?'),
              content: const Text('Unsaved edits will be lost.'),
              actions: [
                TextButton(onPressed: () {}, child: const Text('Keep editing')),
                TextButton(onPressed: () {}, child: const Text('Discard')),
              ],
            ),
          ),
        ],
      ),
    );
  });
}
