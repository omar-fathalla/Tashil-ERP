import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';

/// Action chosen on a parked/held cart inside [PosHeldCartsSheet].
enum PosHeldCartAction { restore, delete }

/// Selection returned by [PosHeldCartsSheet].
@immutable
class PosHeldCartSelection {
  const new({required this.action, required this.cart});

  final PosHeldCartAction action;
  final PosHeldCart cart;
}

/// M3 RTL modal bottom sheet listing device-local parked/held POS carts
/// (`docs/plan/steps/11-pos-shifts.md`, `TAS2-22`).
class PosHeldCartsSheet extends StatelessWidget {
  const new({super.key, required this.heldCarts});

  final List<PosHeldCart> heldCarts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.65,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            TashilSpacing.page,
            0,
            TashilSpacing.page,
            TashilSpacing.md,
          ),
          child: Column(
            key: const Key('pos_held_carts_sheet'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('الفواتير المعلقة', style: text.titleLarge),
              const SizedBox(height: TashilSpacing.xs),
              Text(
                'محفوظة محلياً على هذا الجهاز فقط ولا تتم مزامنتها.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: TashilSpacing.md),
              Expanded(
                child: heldCarts.isEmpty
                    ? const Center(
                        child: EmptyState(
                          icon: Icons.pause_circle_outline,
                          title: 'لا توجد فواتير معلقة',
                          message:
                              'يمكنك تعليق السلة الحالية للعودة إليها لاحقاً.',
                        ),
                      )
                    : ListView.separated(
                        itemCount: heldCarts.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: TashilSpacing.sm),
                        itemBuilder: (context, index) {
                          final held = heldCarts[index];
                          return Card(
                            key: Key('pos_held_cart_card_${held.id}'),
                            elevation: 0,
                            color: scheme.surfaceContainerLow,
                            child: Padding(
                              padding: const EdgeInsets.all(TashilSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          held.customer.name,
                                          style: text.titleSmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      MoneyText(
                                        held.totalPiastres,
                                        style: text.titleMedium?.copyWith(
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: TashilSpacing.xs),
                                  Wrap(
                                    spacing: TashilSpacing.sm,
                                    children: [
                                      Text(
                                        '${held.lineCount} صنف',
                                        style: text.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                      Text(
                                        Bidi.ltr(
                                          formatCairoTimestamp(
                                            held.createdAtMs,
                                          ),
                                        ),
                                        style: text.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: TashilSpacing.sm),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      TextButton(
                                        key: Key('pos_held_delete_${held.id}'),
                                        style: TextButton.styleFrom(
                                          foregroundColor: scheme.error,
                                        ),
                                        onPressed: () => Navigator.of(context)
                                            .pop(
                                              PosHeldCartSelection(
                                                action:
                                                    PosHeldCartAction.delete,
                                                cart: held,
                                              ),
                                            ),
                                        child: const Text('حذف'),
                                      ),
                                      const SizedBox(width: TashilSpacing.sm),
                                      FilledButton.tonal(
                                        key: Key('pos_held_restore_${held.id}'),
                                        onPressed: () => Navigator.of(context)
                                            .pop(
                                              PosHeldCartSelection(
                                                action:
                                                    PosHeldCartAction.restore,
                                                cart: held,
                                              ),
                                            ),
                                        child: const Text('استرجاع'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
