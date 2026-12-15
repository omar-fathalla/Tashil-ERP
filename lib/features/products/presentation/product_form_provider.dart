import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/providers.dart' show outboxWriterProvider;
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/products/data/product_repository.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';

/// Canonical [ProductRepository] for creating products (online or offline via
/// `sync_outbox`) and editing products online via `upsertMaster`
/// (`TAS2-8`, `TAS2-116`).
final productRepositoryProvider = Provider<ProductRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final client = ref.watch(masterDataClientProvider);
  final outboxWriter = ref.watch(outboxWriterProvider);
  final clock = ref.watch(clockProvider);
  return ProductRepository(
    db,
    client: client,
    outboxWriter: outboxWriter,
    now: () => clock().toUtc().millisecondsSinceEpoch,
    onAfterMutation: () async {
      final controller = ref.read(syncLifecycleProvider);
      if (controller.isActive) {
        unawaited(controller.triggerPull());
      }
    },
    onAfterOutboxWrite: () async {
      final controller = ref.read(syncLifecycleProvider);
      if (controller.isActive && controller.scheduler != null) {
        unawaited(controller.scheduler!.triggerIfPending());
      }
    },
  );
});

/// Live stream of unresolved offline product duplicate-barcode conflicts from
/// `sync_outbox` (`TAS2-116`).
final pendingProductConflictsProvider =
    StreamProvider<List<PendingProductConflict>>((ref) {
      return ref
          .watch(productRepositoryProvider)
          .watchPendingProductConflicts();
    });

/// Whether the active member can add or edit products (`products.edit`).
final canEditProductsProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.products)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.productsEdit,
  );
});

/// Whether the active member can change existing product or branch selling
/// prices (`products.price_change`).
final canChangeProductPriceProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.products)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.productsPriceChange,
  );
});
