import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/permissions.dart';

void main() {
  group('validateModules', () {
    test('rejects pos without products, inventory, and cash_shifts', () {
      final res = validateModules([
        AppModule.core,
        AppModule.syncAdmin,
        AppModule.pos,
      ]);

      expect(res.valid, isFalse);
      expect(
        res.missingDependencies,
        containsAll([
          (AppModule.pos, AppModule.products),
          (AppModule.pos, AppModule.inventory),
          (AppModule.pos, AppModule.cashShifts),
        ]),
      );
    });

    test('accepts complete dependency graph including eta', () {
      final res = validateModules([
        AppModule.core,
        AppModule.syncAdmin,
        AppModule.products,
        AppModule.inventory,
        AppModule.cashShifts,
        AppModule.pos,
        AppModule.eta,
      ]);

      expect(res.valid, isTrue);
      expect(res.unknownModules, isEmpty);
      expect(res.missingDependencies, isEmpty);
    });
  });

  group('hasPermission', () {
    test('ignores permissions when their module is disabled', () {
      expect(
        hasPermission(
          roleId: SystemRoleId.owner,
          rolePermissions: const [],
          enabledModules: const [AppModule.core, AppModule.syncAdmin],
          permission: AppPermission.posSell,
        ),
        isFalse,
      );

      expect(
        hasPermission(
          roleId: SystemRoleId.cashier,
          rolePermissions: const [AppPermission.posSell],
          enabledModules: const [
            AppModule.core,
            AppModule.syncAdmin,
            AppModule.products,
            AppModule.inventory,
            AppModule.cashShifts,
            AppModule.pos,
          ],
          permission: AppPermission.posSell,
        ),
        isTrue,
      );
    });
  });
}
