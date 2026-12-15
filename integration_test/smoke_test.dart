import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/main_dev.dart' as app;

void main() {
  patrolTest('launches dev app and reaches HomeScreen', ($) async {
    await app.main();
    await $.pumpAndSettle();

    await $(HomeScreen).waitUntilVisible();
    expect($(HomeScreen).$(Scaffold), findsOneWidget);
    expect($(HomeScreen).$(AppBar), findsOneWidget);
    expect($(HomeScreen).$(Card), findsAtLeastNWidgets(2));

    final context = $.tester.element(find.byType(HomeScreen));
    expect(Directionality.of(context), TextDirection.rtl);
  });
}
