import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/parties/data/parties_repository.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Repository provider for Customers & Suppliers (`TAS2-29`).
final partiesRepositoryProvider = Provider<PartiesRepository>((ref) {
  return PartiesRepository(
    ref.watch(appDatabaseProvider),
    masterClient: ref.watch(masterDataClientProvider),
  );
});

/// Whether the active member can view customers and suppliers.
final canViewPartiesProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.parties)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.partiesView,
  );
});

/// Whether the active member can add/edit customers and suppliers.
final canEditPartiesProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.parties)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.partiesEdit,
  );
});

/// Filter parameters for party directory search streams.
typedef PartySearchFilter = ({String query, bool includeInactive});

/// Live filtered stream of active customers (Cash Customer pinned first).
final StreamProviderFamily<List<CustomerView>, PartySearchFilter>
customersSearchStreamProvider = StreamProvider.autoDispose
    .family<List<CustomerView>, PartySearchFilter>((ref, filter) {
      return ref
          .watch(partiesRepositoryProvider)
          .watchCustomers(
            query: filter.query,
            includeInactive: filter.includeInactive,
          );
    });

/// Live filtered stream of active suppliers.
final StreamProviderFamily<List<SupplierView>, PartySearchFilter>
suppliersSearchStreamProvider = StreamProvider.autoDispose
    .family<List<SupplierView>, PartySearchFilter>((ref, filter) {
      return ref
          .watch(partiesRepositoryProvider)
          .watchSuppliers(
            query: filter.query,
            includeInactive: filter.includeInactive,
          );
    });
