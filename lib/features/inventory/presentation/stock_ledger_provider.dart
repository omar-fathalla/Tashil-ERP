import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show FutureProviderFamily, StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/data/stock_ledger_repository.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';

/// Remote Firestore reader for `stockMovements` (`TAS2-16`).
final stockMovementsRemoteSourceProvider =
    Provider<StockMovementsRemoteSource?>(
      (ref) => FirestoreStockMovementsRemoteSource(),
    );

/// Read-only stock balance and movement ledger repository (`TAS2-16`).
final stockLedgerRepositoryProvider = Provider<StockLedgerRepository>((ref) {
  return StockLedgerRepository(
    ref.watch(appDatabaseProvider),
    stockReader: ref.watch(stockReaderProvider),
    remoteSource: ref.watch(stockMovementsRemoteSourceProvider),
    telemetry: ref.watch(telemetryServiceProvider),
  );
});

/// Resolves the active branch ID for inventory screens from the activated
/// device identity, or `null` when the device has not been activated yet.
final activeInventoryBranchIdProvider = Provider<String?>((ref) {
  final identity = ref.watch(deviceActivationProvider).identity;
  if (identity != null && identity.branchId.isNotEmpty) {
    return identity.branchId;
  }
  return null;
});

/// Parameters for [branchProductStockStreamProvider].
typedef BranchStockQuery = ({
  String branchId,
  String query,
  StockListFilter filter,
});

/// Live reactive branch stock balances & integer cost valuation (`TAS2-16`).
final StreamProviderFamily<BranchStockSnapshot, BranchStockQuery>
branchProductStockStreamProvider = StreamProvider.autoDispose
    .family<BranchStockSnapshot, BranchStockQuery>((ref, params) {
      return ref
          .watch(stockLedgerRepositoryProvider)
          .watchBranchProductStock(
            branchId: params.branchId,
            query: params.query,
            filter: params.filter,
          );
    });

/// Parameters for [productMovementsProvider].
typedef ProductMovementsRequest = ({
  String branchId,
  String productId,
  StockMovementFilter filter,
});

/// Loads merged local + pulled movements (page 1) for one product (`TAS2-16`).
final FutureProviderFamily<ProductMovementsResult, ProductMovementsRequest>
productMovementsProvider = FutureProvider.autoDispose
    .family<ProductMovementsResult, ProductMovementsRequest>((ref, req) {
      final isOnline = ref.watch(isOnlineProvider);
      final companyId = ref.watch(deviceActivationProvider).identity?.companyId;
      return ref
          .watch(stockLedgerRepositoryProvider)
          .loadProductMovements(
            branchId: req.branchId,
            productId: req.productId,
            isOnline: isOnline,
            companyId: companyId,
            filter: req.filter,
          );
    });
