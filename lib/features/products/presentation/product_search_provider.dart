import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/features/products/data/product_search_repository.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Canonical offline-first [ProductSearchRepository] (`TAS2-12`).
final productSearchRepositoryProvider = Provider<ProductSearchRepository>((
  ref,
) {
  return ProductSearchRepository(ref.watch(appDatabaseProvider));
});

/// Current search text entered on `ProductSearchScreen`.
class ProductSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void updateQuery(String value) {
    if (state != value) state = value;
  }

  void clear() => state = '';
}

final productSearchQueryProvider =
    NotifierProvider<ProductSearchQueryNotifier, String>(
      ProductSearchQueryNotifier.new,
    );

/// Selected category filter (`null` = all categories) on `ProductSearchScreen`.
class ProductSearchCategoryNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? categoryId) {
    state = (categoryId == null || categoryId.isEmpty) ? null : categoryId;
  }

  void clear() => state = null;
}

final productSearchCategoryProvider =
    NotifierProvider<ProductSearchCategoryNotifier, String?>(
      ProductSearchCategoryNotifier.new,
    );

/// Live search results reacting to query, category filter, and active branch.
final productSearchResultsProvider = FutureProvider<List<ProductSearchHit>>((
  ref,
) {
  final repo = ref.watch(productSearchRepositoryProvider);
  final query = ref.watch(productSearchQueryProvider);
  final categoryId = ref.watch(productSearchCategoryProvider);
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  return repo.searchProducts(query, categoryId: categoryId, branchId: branchId);
});
