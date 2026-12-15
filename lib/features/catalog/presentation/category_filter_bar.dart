import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/catalog/domain/catalog_models.dart';
import 'package:tashil_erp/features/catalog/presentation/catalog_provider.dart';

/// Reusable M3 horizontal category filter bar for POS and product catalog
/// screens (`TAS2-9`).
///
/// Renders `الكل` plus every active non-deleted category as [FilterChip]s.
/// Hides itself when no active categories exist so a single chip is never
/// rendered alone (per `docs/design-system.md`).
///
/// By default reads/updates [selectedCategoryFilterProvider]. Pass
/// [selectedCategoryId] and [onSelected] to control selection locally.
class CategoryFilterBar extends ConsumerWidget {
  const new({
    super.key,
    this.selectedCategoryId,
    this.onSelected,
    this.allLabel = 'الكل',
    this.padding = const EdgeInsets.symmetric(horizontal: TashilSpacing.page),
  });

  /// Explicit selected category ID when controlled externally (`null` = all).
  final String? selectedCategoryId;

  /// Explicit callback when controlled externally. When omitted, updates
  /// [selectedCategoryFilterProvider].
  final ValueChanged<String?>? onSelected;

  final String allLabel;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(activeCategoriesStreamProvider);
    final categories = categoriesAsync.value;
    if (categories == null || categories.isEmpty) {
      return const SizedBox.shrink();
    }

    final isControlled = onSelected != null;
    final currentSelection = isControlled
        ? selectedCategoryId
        : ref.watch(selectedCategoryFilterProvider);

    final effectiveSelection =
        currentSelection != null &&
            categories.any((c) => c.id == currentSelection)
        ? currentSelection
        : null;

    void handleSelect(String? categoryId) {
      if (isControlled) {
        onSelected!(categoryId);
      } else {
        ref.read(selectedCategoryFilterProvider.notifier).select(categoryId);
      }
    }

    return SizedBox(
      height: TashilSizes.minTouch,
      child: ListView.separated(
        key: const Key('category_filter_bar_list'),
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: categories.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: TashilSpacing.sm),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Center(
              child: FilterChip(
                key: const Key('category_filter_chip_all'),
                label: Text(allLabel),
                selected: effectiveSelection == null,
                onSelected: (_) => handleSelect(null),
              ),
            );
          }
          final category = categories[index - 1];
          return Center(
            child: FilterChip(
              key: Key('category_filter_chip_${category.id}'),
              label: Text(category.name),
              selected: effectiveSelection == category.id,
              onSelected: (selected) =>
                  handleSelect(selected ? category.id : null),
            ),
          );
        },
      ),
    );
  }
}

/// Convenience helper returning active categories mapped by ID for display.
Map<String, CatalogCategory> indexCategoriesById(
  List<CatalogCategory> categories,
) => <String, CatalogCategory>{for (final c in categories) c.id: c};
