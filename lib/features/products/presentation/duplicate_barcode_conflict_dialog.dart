import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';

/// User choice returned by [showDuplicateBarcodeConflictDialog] (`TAS2-116`).
enum DuplicateBarcodeConflictAction {
  /// Open the existing registered product for editing; when resolving a
  /// pending sync conflict, saving discards the pending copy and re-points
  /// local references.
  editExisting,

  /// Dismiss the dialog and keep the pending copy / current draft for later.
  cancel,
}

/// Shows the canonical Arabic M3 conflict dialog when a barcode already
/// belongs to another product (either locally offline or during sync)
/// (`TAS2-116`, Decision #23).
Future<DuplicateBarcodeConflictAction?> showDuplicateBarcodeConflictDialog(
  BuildContext context, {
  required BarcodeConflictInfo conflict,
  String? pendingProductName,
}) {
  return showDialog<DuplicateBarcodeConflictAction>(
    context: context,
    builder: (_) => DuplicateBarcodeConflictDialog(
      conflict: conflict,
      pendingProductName: pendingProductName,
    ),
  );
}

/// Arabic M3 RTL dialog surfaced on local or server duplicate-barcode
/// conflicts (`TAS2-116`).
///
/// Displays the existing registered product's name and selling price in
/// Western digits, with two concise single-line actions (`TAS2-115`):
/// - `تعديل`: open the existing product for editing.
/// - `إلغاء`: keep pending and revisit later.
class DuplicateBarcodeConflictDialog extends StatelessWidget {
  const new({super.key, required this.conflict, this.pendingProductName});

  final BarcodeConflictInfo conflict;
  final String? pendingProductName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final existingName = conflict.existingProductName.trim().isNotEmpty
        ? conflict.existingProductName.trim()
        : conflict.existingProductId;
    final trimmedPending = pendingProductName?.trim();

    return AlertDialog(
      key: const Key('duplicate_barcode_conflict_dialog'),
      icon: Icon(Icons.qr_code_2_outlined, color: scheme.error),
      title: const Text('الباركود مسجل مسبقاً', textAlign: TextAlign.center),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'هذا الصنف مسجل بالفعل بهذا الباركود:',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.md,
                vertical: TashilSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(TashilRadius.small),
              ),
              child: Text(
                Bidi.ltr(conflict.barcode),
                key: const Key('duplicate_barcode_conflict_code'),
                textAlign: TextAlign.center,
                style: textTheme.titleSmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
            Card(
              margin: EdgeInsets.zero,
              color: scheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existingName,
                      key: const Key('duplicate_barcode_conflict_name'),
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'السعر المسجل',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        MoneyText(
                          conflict.existingSellingPrice,
                          key: const Key('duplicate_barcode_conflict_price'),
                          style: textTheme.titleSmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (trimmedPending != null && trimmedPending.isNotEmpty) ...[
              const SizedBox(height: TashilSpacing.md),
              Text(
                'عند تعديل الصنف المسجل سيتم حذف النسخة المعلقة '
                '"$trimmedPending" ونقل أي حركات محلية مرتبطة بها.',
                key: const Key('duplicate_barcode_conflict_pending_note'),
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('duplicate_barcode_cancel_button'),
          onPressed: () =>
              Navigator.of(context).pop(DuplicateBarcodeConflictAction.cancel),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const Key('duplicate_barcode_edit_button'),
          onPressed: () =>
              Navigator.of(context)
                  .pop(DuplicateBarcodeConflictAction.editExisting),
          child: const Text('تعديل'),
        ),
      ],
    );
  }
}
