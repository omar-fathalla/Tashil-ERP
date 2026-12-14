import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: TashilTheme.light(),
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  group('MoneyField', () {
    testWidgets(
      'parses typed amounts to int piastres and rejects 3rd decimal',
      (tester) async {
        final emitted = <int>[];
        await tester.pumpWidget(
          _wrap(MoneyField(label: 'السعر', onChanged: emitted.add)),
        );

        final field = find.byType(TextField);
        await tester.enterText(field, '12.5');
        await tester.pump();
        expect(emitted.last, 1250);

        await tester.enterText(field, '12.55');
        await tester.pump();
        expect(emitted.last, 1255);

        // Third decimal place must be rejected by the formatter.
        await tester.enterText(field, '12.559');
        await tester.pump();
        expect(emitted.last, 1255);
        final tf = tester.widget<TextField>(field);
        expect(tf.controller!.text, '12.55');
      },
    );

    testWidgets(
      'formats initialPiastres with Money.amount and formats on blur',
      (tester) async {
        int? latest;
        final otherFocus = FocusNode();
        addTearDown(otherFocus.dispose);

        await tester.pumpWidget(
          _wrap(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MoneyField(
                  label: 'المبلغ',
                  initialPiastres: 125050,
                  onChanged: (v) => latest = v,
                ),
                TextField(focusNode: otherFocus),
              ],
            ),
          ),
        );

        final moneyTf = tester.widget<TextField>(find.byType(TextField).first);
        expect(moneyTf.controller!.text, '1,250.50');

        await tester.enterText(find.byType(TextField).first, '12.5');
        await tester.pump();
        expect(latest, 1250);

        // Moving focus away formats the displayed string via Money.amount.
        otherFocus.requestFocus();
        await tester.pump();
        expect(moneyTf.controller!.text, '12.50');
      },
    );
  });

  group('QtyStepper and CartLine', () {
    testWidgets('QtyStepper steps in 1000 milli increments', (tester) async {
      var qty = 1000;
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => QtyStepper(
              quantityMilli: qty,
              onChanged: (v) => setState(() => qty = v),
            ),
          ),
        ),
      );

      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(qty, 2000);
      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(qty, 1000);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets(
      'CartLine displays precomputed lineTotalPiastres without UI math',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            CartLine(
              name: 'سكر أبيض',
              unitPricePiastres: 1000,
              quantityMilli: 1500,
              lineTotalPiastres: 1501,
              onQuantityChanged: (_) {},
              onRemove: () {},
            ),
          ),
        );

        // Verifies the caller-provided total (15.01) is displayed verbatim.
        expect(find.text('15.01 ج.م'), findsOneWidget);
        expect(find.text('1.5'), findsOneWidget);
      },
    );
  });

  group('ReceiptPreview', () {
    testWidgets('displays caller-provided totals and quantityMilli', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const ReceiptPreview(
            storeName: 'متجر تسهيل',
            invoiceNo: 'POS1-20261214-0001',
            dateTime: '2026-12-14 13:00',
            lines: [
              ReceiptLine(
                name: 'أرز',
                quantityMilli: 1500,
                unitPricePiastres: 2000,
                lineTotalPiastres: 3000,
              ),
            ],
            subtotalPiastres: 3000,
            discountPiastres: 200,
            totalPiastres: 2800,
          ),
        ),
      );

      expect(find.text('30.00'), findsWidgets);
      expect(find.text('-2.00'), findsOneWidget);
      expect(find.text('28.00 ج.م'), findsOneWidget);
    });
  });
}
