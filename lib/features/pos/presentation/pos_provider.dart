import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart' show cairoBusinessDay;
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/eta/eta_qr_helper.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/core/telemetry/telemetry_provider.dart';
import 'package:tashil_erp/features/pos/data/offer_repository.dart';
import 'package:tashil_erp/features/pos/data/pos_local_store.dart';
import 'package:tashil_erp/features/pos/data/sale_receipt_printer_service.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_cart_controller.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_search_provider.dart';
import 'package:tashil_erp/features/scanning/camera_scanner_provider.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';

/// Sentinel category filter value showing pinned POS favorite products
/// (`TAS2-22`).
const String kPosFavoritesCategoryId = '__pos_favorites__';

/// Device-local persistence for POS favorites and parked/held carts
/// (`TAS2-22`).
final posLocalStoreProvider = Provider<PosLocalStore>((ref) {
  return PosLocalStore(
    ref.watch(appDatabaseProvider),
    now: ref.watch(clockProvider),
  );
});

/// Active POS cart state and actions (`TAS2-22`).
final posCartProvider = NotifierProvider<PosCartController, PosCartState>(
  PosCartController.new,
);

/// Reactive list of pinned quick-pick favorite product ULIDs (`TAS2-22`).
final posFavoriteProductIdsProvider = StreamProvider<List<String>>((ref) {
  return ref.watch(posLocalStoreProvider).watchFavoriteProductIds();
});

/// Reactive list of locally held carts for the active branch (`TAS2-22`).
final posHeldCartsProvider = StreamProvider<List<PosHeldCart>>((ref) {
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  return ref.watch(posLocalStoreProvider).watchHeldCarts(branchId: branchId);
});

/// Search query entered on the POS screen (`TAS2-22`).
class PosSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void update(String value) {
    if (state != value) state = value;
  }

  void clear() => state = '';
}

final posSearchQueryProvider = NotifierProvider<PosSearchQueryNotifier, String>(
  PosSearchQueryNotifier.new,
);

/// Selected POS catalog filter (`null` = All, [kPosFavoritesCategoryId] =
/// Favorites, or a category ULID).
class PosCatalogFilterNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? filterId) {
    state = (filterId == null || filterId.isEmpty) ? null : filterId;
  }
}

final posCatalogFilterProvider =
    NotifierProvider<PosCatalogFilterNotifier, String?>(
      PosCatalogFilterNotifier.new,
    );

/// Live POS catalog grid results reacting to search text, category/favorites
/// filter, pinned favorites, and active branch (`TAS2-22`).
final posCatalogProductsProvider = FutureProvider<List<ProductSearchHit>>((
  ref,
) async {
  final repo = ref.watch(productSearchRepositoryProvider);
  final query = ref.watch(posSearchQueryProvider).trim();
  final filter = ref.watch(posCatalogFilterProvider);
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );

  if (query.isNotEmpty) {
    final categoryId = filter == kPosFavoritesCategoryId ? null : filter;
    return await repo.searchProducts(
      query,
      categoryId: categoryId,
      branchId: branchId,
      limit: 40,
    );
  }

  if (filter == kPosFavoritesCategoryId) {
    final favoriteIds = await ref.watch(posFavoriteProductIdsProvider.future);
    if (favoriteIds.isEmpty) return const <ProductSearchHit>[];
    return await repo.getProductsByIds(favoriteIds, branchId: branchId);
  }

  // Default "All" or category browse: show pinned favorites first when in "All"
  // so frequently sold items are always one thumb-tap away.
  final hits = await repo.searchProducts(
    '',
    categoryId: filter,
    branchId: branchId,
    limit: 60,
  );
  if (filter != null) return hits;

  final favoriteIds =
      ref.watch(posFavoriteProductIdsProvider).value ?? const <String>[];
  if (favoriteIds.isEmpty) return hits;

  final favOrder = <String, int>{
    for (var i = 0; i < favoriteIds.length; i++) favoriteIds[i]: i,
  };
  final missingFavIds = [
    for (final id in favoriteIds)
      if (!hits.any((h) => h.productId == id)) id,
  ];
  final extraFavHits = missingFavIds.isEmpty
      ? const <ProductSearchHit>[]
      : await repo.getProductsByIds(missingFavIds, branchId: branchId);

  final combined = <ProductSearchHit>[...extraFavHits, ...hits]
    ..sort((a, b) {
      final ai = favOrder[a.productId];
      final bi = favOrder[b.productId];
      if (ai != null && bi != null) return ai.compareTo(bi);
      if (ai != null) return -1;
      if (bi != null) return 1;
      return a.name.compareTo(b.name);
    });
  return List<ProductSearchHit>.unmodifiable(combined);
});

/// Canonical offline-first [SalesService] wired to `AppDatabase`,
/// `DocumentCommitter`, `enabledModulesProvider`, and `PushSyncScheduler`
/// (`TAS2-21`).
final salesServiceProvider = Provider<SalesService>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final clock = ref.watch(clockProvider);
  final committer = DocumentCommitter(
    db,
    now: clock,
    onAfterCommit: () async {
      final controller = ref.read(syncLifecycleProvider);
      if (controller.isActive && controller.scheduler != null) {
        unawaited(controller.scheduler!.triggerIfPending());
      }
    },
  );
  return SalesService(
    db,
    committer: committer,
    stockReader: StockReader(db),
    enabledModules: () => ref.read(enabledModulesProvider),
    scaleBarcodeConfig: () => ref.read(scaleBarcodeConfigProvider),
    now: clock,
  );
});

/// Dedicated 58mm thermal sale receipt builder & printer service (`TAS2-24`).
final saleReceiptPrinterServiceProvider = Provider<SaleReceiptPrinterService>((
  ref,
) {
  return SaleReceiptPrinterService(
    db: ref.watch(appDatabaseProvider),
    salesService: ref.watch(salesServiceProvider),
    settingsRepository: ref.watch(localSettingsRepositoryProvider),
    renderer: ref.watch(receiptRendererProvider),
    printer: ref.watch(receiptPrinterProvider),
    telemetry: ref.watch(telemetryServiceProvider),
  );
});

bool _watchPosPermission(Ref ref, String permission) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.pos)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return false;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: permission,
  );
}

/// Whether the active member can sell and issue POS invoices (`pos.sell`).
final canSellPosProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posSell),
);

/// Whether the active member can apply discounts (`pos.discount`, never
/// granted to `cashier`).
final canDiscountPosProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posDiscount),
);

/// Whether the active member can override unit prices (`pos.price_override`,
/// never granted to `cashier`).
final canOverridePricePosProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posPriceOverride),
);

/// Whether the active member can void/cancel completed invoices (`pos.cancel`,
/// never granted to `cashier`).
final canCancelSaleProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posCancel),
);

/// Whether the active member can issue sales refunds (`pos.refund`, never
/// granted to `cashier`).
final canRefundSaleProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posRefund),
);

/// Live stream of recent committed POS sales for the active branch.
final recentSalesProvider = StreamProvider<List<CommittedSale>>((ref) {
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  if (branchId == null || branchId.isEmpty) {
    return Stream<List<CommittedSale>>.value(const <CommittedSale>[]);
  }
  return ref.watch(salesServiceProvider).watchRecentSales(branchId: branchId);
});

/// Live stream of committed voids/returns for one POS invoice.
final StreamProviderFamily<List<CommittedSaleReturn>, String>
saleReturnsForSaleProvider = StreamProvider.autoDispose
    .family<List<CommittedSaleReturn>, String>((ref, saleId) {
      return ref.watch(salesServiceProvider).watchReturnsForSale(saleId);
    });

/// Date filter mode on the sales history screen (`TAS2-25`).
enum SalesHistoryRange {
  today('اليوم'),
  all('الكل');

  new(this.labelAr);

  final String labelAr;
}

/// Active date range filter on the sales history screen (`TAS2-25`).
class SalesHistoryRangeNotifier extends Notifier<SalesHistoryRange> {
  @override
  SalesHistoryRange build() => SalesHistoryRange.today;

  void select(SalesHistoryRange range) {
    if (state != range) state = range;
  }
}

final NotifierProvider<SalesHistoryRangeNotifier, SalesHistoryRange>
salesHistoryRangeProvider =
    NotifierProvider.autoDispose<SalesHistoryRangeNotifier, SalesHistoryRange>(
      SalesHistoryRangeNotifier.new,
    );

/// Active invoice search query on the sales history screen (`TAS2-25`).
class SalesHistoryQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void update(String value) {
    if (state != value) state = value;
  }

  void clear() => state = '';
}

final NotifierProvider<SalesHistoryQueryNotifier, String>
salesHistoryQueryProvider =
    NotifierProvider.autoDispose<SalesHistoryQueryNotifier, String>(
      SalesHistoryQueryNotifier.new,
    );

/// Live filtered stream of committed POS invoices for the active branch
/// (`TAS2-25`).
final StreamProvider<List<CommittedSale>> filteredSalesHistoryProvider =
    StreamProvider.autoDispose<List<CommittedSale>>((ref) {
      final branchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      if (branchId == null || branchId.isEmpty) {
        return Stream<List<CommittedSale>>.value(const <CommittedSale>[]);
      }
      final range = ref.watch(salesHistoryRangeProvider);
      final query = ref.watch(salesHistoryQueryProvider);
      final businessDay = range == SalesHistoryRange.today
          ? cairoBusinessDay(ref.watch(clockProvider)().toUtc())
          : null;
      return ref
          .watch(salesServiceProvider)
          .watchSales(
            branchId: branchId,
            businessDay: businessDay,
            searchQuery: query,
          );
    });

/// Active open shift ULID for the current device/branch (`TAS2-34`, `TAS2-35`).
final Provider<String?> activeShiftIdProvider = Provider<String?>(
  (ref) => ref.watch(activeShiftProvider).value?.id,
);

/// Live stream of active partial sale returns (`kind = 'return'`) matching the
/// active date range on `SalesHistoryScreen` (`TAS2-34` AC #4).
final StreamProvider<List<CommittedSaleReturn>> filteredPartialReturnsProvider =
    StreamProvider.autoDispose<List<CommittedSaleReturn>>((ref) {
      final branchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      if (branchId == null || branchId.isEmpty) {
        return Stream<List<CommittedSaleReturn>>.value(
          const <CommittedSaleReturn>[],
        );
      }
      final range = ref.watch(salesHistoryRangeProvider);
      final businessDay = range == SalesHistoryRange.today
          ? cairoBusinessDay(ref.watch(clockProvider)().toUtc())
          : null;
      return ref
          .watch(salesServiceProvider)
          .watchPartialReturns(branchId: branchId, businessDay: businessDay);
    });

/// Repository for scheduled POS offers (`offers/{id}`, `TAS2-38`).
final Provider<OfferRepository> offerRepositoryProvider =
    Provider<OfferRepository>((ref) {
      return OfferRepository(
        ref.watch(appDatabaseProvider),
        client: ref.watch(masterDataClientProvider),
        now: ref.watch(clockProvider),
        onAfterMutation: () async {
          final lifecycle = ref.read(syncLifecycleProvider);
          if (lifecycle.isActive) {
            await lifecycle.triggerPull();
          }
        },
      );
    });

/// Live stream of all non-deleted offers visible to the active branch
/// (`TAS2-38`).
final StreamProvider<List<ScheduledOffer>> offersListProvider =
    StreamProvider.autoDispose<List<ScheduledOffer>>((ref) {
      final branchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      return ref.watch(offerRepositoryProvider).watchOffers(branchId: branchId);
    });

/// Live stream of enabled offers applicable to the active branch for instant
/// automatic POS cart calculation (`TAS2-38`).
final StreamProvider<List<ScheduledOffer>> activeOffersProvider =
    StreamProvider<List<ScheduledOffer>>((ref) {
      final branchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      return ref
          .watch(offerRepositoryProvider)
          .watchActiveOffers(branchId: branchId);
    });

/// Whether the active member can create, edit, or delete scheduled offers
/// (`products.price_change`, never granted to `cashier`, `TAS2-38`).
final Provider<bool> canManageOffersProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.pos)) return false;
  final member = ref.watch(memberSessionProvider).activeMember;
  if (member == null || !member.isActive) return false;
  if (member.roleId == SystemRoleId.owner) {
    return hasPermission(
      roleId: SystemRoleId.owner,
      rolePermissions: const <String>[],
      enabledModules: enabledModules,
      permission: AppPermission.productsPriceChange,
    );
  }
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.productsPriceChange,
  );
});

/// Watches the synced ETA e-Receipt status projection (`eta_receipt_status`)
/// for a given invoice/return number when the `eta` module is enabled (`TAS2-42`).
final StreamProviderFamily<EtaReceiptStatusRow?, String>
etaReceiptStatusProvider = StreamProvider.autoDispose
    .family<EtaReceiptStatusRow?, String>((ref, rawNumber) {
      final enabledModules = ref.watch(enabledModulesProvider);
      if (!enabledModules.contains(AppModule.eta)) {
        return Stream<EtaReceiptStatusRow?>.value(null);
      }
      final db = ref.watch(appDatabaseProvider);
      final internalId = sanitizeEtaInternalId(rawNumber, rawNumber);
      return (db.select(
        db.etaReceiptStatus,
      )..where((t) => t.internalId.equals(internalId))).watchSingleOrNull();
    });
