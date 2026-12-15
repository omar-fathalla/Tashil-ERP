import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/catalog/data/catalog_repository.dart';
import 'package:tashil_erp/features/catalog/domain/catalog_models.dart';

/// Canonical [CatalogRepository] for managing categories and measurement units
/// via `upsertMaster` + Drift streams (`TAS2-9`).
final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final client = ref.watch(masterDataClientProvider);
  final clock = ref.watch(clockProvider);
  return CatalogRepository(
    db,
    client: client,
    now: () => clock().toUtc().millisecondsSinceEpoch,
    onAfterMutation: () async {
      final controller = ref.read(syncLifecycleProvider);
      if (controller.isActive) {
        unawaited(controller.triggerPull());
      }
    },
  );
});

/// Streams all non-deleted categories (active and inactive), ordered by
/// `sortOrder ASC, name ASC, id ASC`.
final categoriesStreamProvider = StreamProvider<List<CatalogCategory>>((ref) {
  return ref.watch(catalogRepositoryProvider).watchCategories();
});

/// Streams active non-deleted categories for POS & catalog filter bars.
final activeCategoriesStreamProvider = StreamProvider<List<CatalogCategory>>((
  ref,
) {
  return ref
      .watch(catalogRepositoryProvider)
      .watchCategories(includeInactive: false);
});

/// Streams all non-deleted measurement units ordered by `name ASC, id ASC`.
final unitsStreamProvider = StreamProvider<List<CatalogUnit>>((ref) {
  return ref.watch(catalogRepositoryProvider).watchUnits();
});

/// Tracks the currently selected category filter (`null` = "الكل") for POS and
/// product catalog screens (`TAS2-9`).
class SelectedCategoryFilterNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? categoryId) {
    state = (categoryId == null || categoryId.isEmpty) ? null : categoryId;
  }

  void clear() {
    state = null;
  }
}

final selectedCategoryFilterProvider =
    NotifierProvider<SelectedCategoryFilterNotifier, String?>(
      SelectedCategoryFilterNotifier.new,
    );

/// Streams active products filtered by `categoryId` (or all when `null`).
final StreamProviderFamily<List<CatalogProductSummary>, String?>
productsByCategoryProvider =
    StreamProvider.family<List<CatalogProductSummary>, String?>((
      ref,
      categoryId,
    ) {
      return ref
          .watch(catalogRepositoryProvider)
          .watchProductsByCategory(categoryId);
    });

/// Streams active products matching [selectedCategoryFilterProvider].
final filteredProductsByCategoryProvider =
    StreamProvider<List<CatalogProductSummary>>((ref) {
      final selectedCategoryId = ref.watch(selectedCategoryFilterProvider);
      return ref
          .watch(catalogRepositoryProvider)
          .watchProductsByCategory(selectedCategoryId);
    });

/// Whether the active member has `products.edit` permission (and the
/// `products` module is enabled) to mutate categories and units (`TAS2-9`).
///
/// When a member is signed in, checks their resolved role strictly via
/// [hasPermission] so cashiers see a read-only UI instead of hitting a server
/// `permission-denied` error on save. When no local member session is signed in
/// yet, allows access as long as `products` is enabled (the server still
/// enforces `products.edit` on `upsertMaster`).
final canEditCatalogProvider = Provider<bool>((ref) {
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
