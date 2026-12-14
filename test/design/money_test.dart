import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/features/playground/sections/feedback.dart';

void main() {
  test('formats piastres with Western digits, grouping, and two decimals', () {
    expect(Money.amount(0), '0.00');
    expect(Money.amount(5), '0.05');
    expect(Money.amount(125050), '1,250.50');
    expect(Money.amount(-100000000), '-1,000,000.00');
    expect(Money.format(4550), '45.50 ج.م');
  });

  test('formats integer quantityMilli without trailing zeros', () {
    expect(Money.qty(0), '0');
    expect(Money.qty(2000), '2');
    expect(Money.qty(1500), '1.5');
    expect(Money.qty(1250), '1.25');
    expect(Money.qty(500), '0.5');
    expect(Money.qty(5), '0.005');
    expect(Money.qty(-1500), '-1.5');
  });

  test('parses Western decimal EGP strings into integer piastres', () {
    expect(Money.parsePiastres(''), 0);
    expect(Money.parsePiastres('   '), 0);
    expect(Money.parsePiastres('0'), 0);
    expect(Money.parsePiastres('12'), 1200);
    expect(Money.parsePiastres('12.'), 1200);
    expect(Money.parsePiastres('12.5'), 1250);
    expect(Money.parsePiastres('12.05'), 1205);
    expect(Money.parsePiastres('12.55'), 1255);
    expect(Money.parsePiastres('1,250.50'), 125050);
    expect(Money.parsePiastres('.5'), 50);
    expect(Money.parsePiastres('12.559'), isNull);
    expect(Money.parsePiastres('1234567890123'), isNull); // > 12 whole digits
    expect(Money.parsePiastres('.'), isNull);
    expect(Money.parsePiastres('-5'), isNull);
    expect(Money.parsePiastres('abc'), isNull);
  });

  test('parses Arabic-Indic, Extended Arabic-Indic, and mixed inputs', () {
    // Arabic-Indic digits (U+0660–0669) + Arabic decimal/thousands separators
    expect(Money.parsePiastres('٠'), 0);
    expect(Money.parsePiastres('١٢٫٥'), 1250);
    expect(Money.parsePiastres('١٢٫٠٥'), 1205);
    expect(Money.parsePiastres('١٬٢٥٠٫٥٠'), 125050);
    expect(Money.parsePiastres('٫٥'), 50);
    expect(Money.parsePiastres('١٢٫'), 1200);

    // Extended Arabic-Indic digits (U+06F0–06F9)
    expect(Money.parsePiastres('۱٬۲۵۰٫۰۵'), 125005);
    expect(Money.parsePiastres('۹۹٫۹۹'), 9999);
    expect(Money.parsePiastres('۰'), 0);

    // Mixed Western / Arabic-Indic / Extended Arabic-Indic & separators
    expect(Money.parsePiastres('1٬٢۵0٫5'), 125050);
    expect(Money.parsePiastres('١٢.50'), 1250);
    expect(Money.parsePiastres('12٫٥'), 1250);
    expect(Money.parsePiastres(' 1,٢٥٠٫٠٥ '), 125005);

    // Invalid Arabic-Indic inputs still return null
    expect(Money.parsePiastres('١٢٫٥٥٩'), isNull); // > 2 decimals
    expect(Money.parsePiastres('١٢٣٤٥٦٧٨٩٠١٢٣'), isNull); // > 12 whole digits
    expect(Money.parsePiastres('-٥'), isNull);
    expect(Money.parsePiastres('٫'), isNull);
    expect(Money.parsePiastres('١٢٫٥٫٠'), isNull);
    expect(Money.parsePiastres('١٢ج'), isNull);
  });

  test(
    'round-trips parsePiastres(Money.amount(x)) across 10,000 seeded values',
    () {
      final rng = Random(20261214);
      const edgeCases = <int>[
        0,
        1,
        5,
        10,
        99,
        100,
        1250,
        125005,
        99999999,
        99999999999999, // max 12 whole digits + .99
      ];

      for (final x in edgeCases) {
        expect(Money.parsePiastres(Money.amount(x)), x);
      }

      for (var i = 0; i < 10000; i++) {
        // Mix small retail prices, medium totals, and large 12-digit values.
        final int value;
        if (i % 3 == 0) {
          value = rng.nextInt(100000); // up to 1,000.00 EGP
        } else if (i % 3 == 1) {
          value = rng.nextInt(100000000); // up to 1,000,000.00 EGP
        } else {
          final high = rng.nextInt(999999);
          final low = rng.nextInt(100000000);
          value = high * 100000000 + low; // up to 999,999,999,999.99 EGP
        }
        expect(
          Money.parsePiastres(Money.amount(value)),
          value,
          reason: 'Failed round-trip for $value (${Money.amount(value)})',
        );
      }
    },
  );

  testWidgets(
    'MoneyField accepts Arabic-Indic input, normalizes display to Western digits, and emits piastres',
    (tester) async {
      int? lastEmitted;
      await tester.pumpWidget(
        MaterialApp(
          theme: TashilTheme.light(),
          locale: TashilLocale.arabic,
          supportedLocales: TashilLocale.supported,
          localizationsDelegates: TashilLocale.delegates,
          home: Scaffold(
            body: MoneyField(
              label: 'السعر',
              onChanged: (piastres) => lastEmitted = piastres,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), '١٢٫٥');
      await tester.pump();
      expect(lastEmitted, 1250);
      expect(find.text('12.5'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '۱٬۲۵۰٫۰۵');
      await tester.pump();
      expect(lastEmitted, 125005);
      expect(find.text('1,250.05'), findsOneWidget);
    },
  );

  testWidgets(
    'FeedbackSection new-product dialog parses Arabic-Indic prices via Money.parsePiastres',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: TashilTheme.light(),
          locale: TashilLocale.arabic,
          supportedLocales: TashilLocale.supported,
          localizationsDelegates: TashilLocale.delegates,
          home: const Scaffold(body: FeedbackSection()),
        ),
      );
      await tester.pump();

      // Open full-screen "صنف جديد" dialog
      final openBtn = find.text('صنف جديد');
      await tester.scrollUntilVisible(
        openBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(openBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Empty price rejected
      await tester.enterText(find.byType(TextField).at(0), 'سكر 1 كجم');
      await tester.tap(find.text('حفظ'));
      await tester.pump();
      expect(find.text('اكتب السعر بالأرقام، مثلاً 12.50'), findsOneWidget);

      // More than 2 decimals rejected (would have passed double.tryParse!)
      await tester.enterText(find.byType(TextField).at(1), '12.559');
      await tester.tap(find.text('حفظ'));
      await tester.pump();
      expect(find.text('اكتب السعر بالأرقام، مثلاً 12.50'), findsOneWidget);

      // Arabic-Indic price accepted cleanly
      await tester.enterText(find.byType(TextField).at(1), '١٢٫٥');
      await tester.tap(find.text('حفظ'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('اكتب السعر بالأرقام، مثلاً 12.50'), findsNothing);
    },
  );
}
