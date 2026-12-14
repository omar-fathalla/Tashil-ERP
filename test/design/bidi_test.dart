import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';

void main() {
  group('Bidi isolation & money placement (TAS2-88)', () {
    test(
      'Bidi.ltr wraps Latin codes, invoice numbers, and phones in LRI..PDI',
      () {
        const invoiceNo = 'D1-20261214-0042';
        const sku = 'SKU-AB99';
        const phone = '+201001234567';

        expect(Bidi.ltr(invoiceNo), '\u2066$invoiceNo\u2069');
        expect(Bidi.ltr(sku), '\u2066$sku\u2069');
        expect(Bidi.ltr(phone), '\u2066$phone\u2069');

        final sentence =
            'فاتورة ${Bidi.ltr(invoiceNo)} للعميل ${Bidi.ltr(phone)}';
        expect(sentence, contains('\u2066D1-20261214-0042\u2069'));
        expect(sentence, contains('\u2066+201001234567\u2069'));
      },
    );

    test('Bidi.auto wraps user-entered text in FSI..PDI', () {
      expect(Bidi.auto('Pepsi 330ml'), '\u2068Pepsi 330ml\u2069');
      expect(Bidi.auto('أحمد محمود'), '\u2068أحمد محمود\u2069');
    });

    test('Money keeps negative sign before digits and '
        'Arabic currency after amount', () {
      expect(Money.format(125050), '1,250.50 ج.م');
      expect(Money.format(-125050), '-1,250.50 ج.م');
      expect(Money.amount(-50), '-0.50');
      expect(Money.qty(-1500), '-1.5');
      // Western digits only — no Arabic-Indic digits in formatted output.
      expect(
        RegExp(r'[\u0660-\u0669\u06F0-\u06F9]').hasMatch(Money.format(123456)),
        isFalse,
      );
    });

    testWidgets(
      'LtrIsland enforces LTR inside Arabic RTL screen and MoneyText uses LTR',
      (tester) async {
        late bool rootIsRtl;
        late bool islandIsRtl;

        await tester.pumpWidget(
          MaterialApp(
            theme: TashilTheme.light(),
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  rootIsRtl = Bidi.isRtl(context);
                  return Column(
                    children: [
                      LtrIsland(
                        child: Builder(
                          builder: (innerContext) {
                            islandIsRtl = Bidi.isRtl(innerContext);
                            return const Text('D1-20261214-0001');
                          },
                        ),
                      ),
                      const MoneyText(-4550),
                    ],
                  );
                },
              ),
            ),
          ),
        );

        expect(rootIsRtl, isTrue);
        expect(islandIsRtl, isFalse);

        final moneyWidget = tester.widget<Text>(find.text('-45.50 ج.م'));
        expect(moneyWidget.textDirection, TextDirection.ltr);
      },
    );

    testWidgets(
      'MirroredIcon flips non-directional icon in RTL and preserves it in LTR',
      (tester) async {
        await tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.rtl,
            child: MirroredIcon(Icons.chevron_right),
          ),
        );
        expect(find.byType(Transform), findsOneWidget);

        await tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: MirroredIcon(Icons.chevron_right),
          ),
        );
        expect(find.byType(Transform), findsNothing);
      },
    );
  });
}
