import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';

/// Compact horizontal branch selector for multi-branch Flutter reports
/// (`TAS2-41`).
///
/// Only offers branches whose report data is actually synced locally on this
/// device (and permitted by the active member's `branchIds`), preventing
/// misleading zero/empty money reports for unsynced sibling branches.
/// Automatically hides itself (`SizedBox.shrink`) when only 0 or 1 eligible
/// synced branches exist and the currently selected branch has local data.
class ReportBranchFilterBar extends ConsumerWidget {
  const new({
    super.key,
    required this.selectedBranchId,
    required this.onBranchSelected,
  });

  final String selectedBranchId;
  final ValueChanged<String> onBranchSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allBranches =
        ref.watch(activeCompanyBranchesProvider).value ??
        const <BranchOption>[];
    if (allBranches.isEmpty) {
      return const SizedBox.shrink();
    }

    final syncedIdsAsync = ref.watch(reportSyncedBranchIdsProvider);
    final syncedBranchIds = syncedIdsAsync.value;
    final memberBranchIds = ref.watch(
      memberSessionProvider.select((s) => s.activeMember?.branchIds),
    );

    final eligibleBranches = allBranches
        .where((b) {
          if (memberBranchIds != null &&
              memberBranchIds.isNotEmpty &&
              !memberBranchIds.contains(b.id)) {
            return false;
          }
          if (syncedBranchIds != null && !syncedBranchIds.contains(b.id)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    final selectedIsUnavailable =
        syncedBranchIds != null &&
        selectedBranchId.isNotEmpty &&
        !syncedBranchIds.contains(selectedBranchId) &&
        allBranches.any((b) => b.id == selectedBranchId);

    if (eligibleBranches.length <= 1 && !selectedIsUnavailable) {
      return const SizedBox.shrink();
    }

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      key: const Key('report_branch_filter_bar'),
      padding: const EdgeInsets.only(bottom: TashilSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TashilSpacing.xs,
        children: [
          if (eligibleBranches.length > 1)
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.xs,
                  children: [
                    Text('الفرع / المخزن', style: text.labelLarge),
                    Wrap(
                      spacing: TashilSpacing.xs,
                      runSpacing: TashilSpacing.xs,
                      children: [
                        for (final branch in eligibleBranches)
                          ChoiceChip(
                            key: Key('report_branch_chip_${branch.id}'),
                            label: Text(
                              branch.name,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                            selected: selectedBranchId == branch.id,
                            onSelected: (_) => onBranchSelected(branch.id),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (selectedIsUnavailable)
            Card(
              key: const Key('report_branch_unavailable_notice'),
              margin: EdgeInsets.zero,
              color: scheme.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.sm),
                child: Text(
                  'بيانات هذا الفرع غير متاحة على هذا الجهاز — '
                  'لعرض تقارير الفروع الأخرى استخدم لوحة الإدارة.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
