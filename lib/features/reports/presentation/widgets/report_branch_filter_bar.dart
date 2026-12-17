import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';

/// Compact horizontal branch selector for multi-branch Flutter reports
/// (`TAS2-41`).
///
/// Automatically hides itself (`SizedBox.shrink`) when only 0 or 1 active
/// branches exist in local Drift so single-branch deployments and existing
/// single-branch report layouts stay visually uncluttered.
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
    final branches =
        ref.watch(activeCompanyBranchesProvider).value ??
        const <BranchOption>[];
    if (branches.length <= 1) {
      return const SizedBox.shrink();
    }

    final text = Theme.of(context).textTheme;
    return Padding(
      key: const Key('report_branch_filter_bar'),
      padding: const EdgeInsets.only(bottom: TashilSpacing.sm),
      child: Card(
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
                  for (final branch in branches)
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
    );
  }
}
