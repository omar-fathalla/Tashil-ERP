import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';

/// Active section on `StockAlertsScreen` (`09-inventory.md Task 4`, `TAS2-17`).
enum StockAlertsTab {
  lowStock('تحت الحد الأدنى'),
  serverAlerts('المخزون السالب');

  new(this.labelAr);

  final String labelAr;
}

/// Callback invoked when the user chooses to receive stock for a low-stock
/// product from `StockAlertsScreen` (`TAS2-17` → Step 10 Receiving hook).
typedef ReceiveStockOpener = void Function(
  BuildContext context,
  ProductStockItem product,
  String branchId,
);

/// Extension point for Step 10 Receiving (`TAS2-66`) to open the purchase
/// receiving screen pre-filled with the tapped low-stock product.
///
/// Defaults to `null` until Step 10 lands, in which case `StockAlertsScreen`
/// presents an in-place restock action sheet with suggested shortfall and a
/// direct shortcut to the product's movement ledger.
final receiveStockOpenerProvider = Provider<ReceiveStockOpener?>((ref) => null);

/// Aggregated branch alert counts combining local `minStockMilli` thresholds
/// and server-projected negative-stock `stockAlerts` (`TAS2-17`).
@immutable
class StockAlertsSummary {
  const new({
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.serverOversoldCount,
  });

  final int lowStockCount;
  final int outOfStockCount;
  final int serverOversoldCount;

  /// Combined attention count surfaced on badges (low-stock + open server
  /// oversold alerts).
  int get totalAttentionCount => lowStockCount + serverOversoldCount;
}

/// Derives live [StockAlertsSummary] for `branchId` from the branch stock
/// stream and unresolved server `stock_alerts` stream (`TAS2-17`).
final ProviderFamily<StockAlertsSummary, String> stockAlertsSummaryProvider =
    Provider.autoDispose.family<StockAlertsSummary, String>((ref, branchId) {
      final stockSnap = ref
          .watch(
            branchProductStockStreamProvider((
              branchId: branchId,
              query: '',
              filter: StockListFilter.all,
            )),
          )
          .value;
      final serverAlerts = ref
          .watch(openStockAlertsStreamProvider(branchId))
          .value;
      return StockAlertsSummary(
        lowStockCount: stockSnap?.lowStockCount ?? 0,
        outOfStockCount: stockSnap?.outOfStockCount ?? 0,
        serverOversoldCount: serverAlerts?.length ?? 0,
      );
    });
