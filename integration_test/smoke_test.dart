import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/main_dev.dart' as app;

void main() {
  patrolTest('launches dev app and reaches HomeScreen', ($) async {
    await app.main();
    await $.pumpAndSettle();

    await $(HomeScreen).waitUntilVisible();
    expect($('تسهيل ERP'), findsOneWidget);
    expect($('عمليات في انتظار المزامنة'), findsOneWidget);
  });
}
