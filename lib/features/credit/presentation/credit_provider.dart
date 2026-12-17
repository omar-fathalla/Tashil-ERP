import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show FutureProviderFamily, StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/features/credit/data/account_statement_service.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/credit/data/party_statement_printer_service.dart';
import 'package:tashil_erp/features/credit/data/voucher_printer_service.dart';
import 'package:tashil_erp/features/credit/data/voucher_service.dart';
import 'package:tashil_erp/features/credit/domain/account_statement_models.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

/// Provides the offline ledger-derived party balance calculator (`TAS2-39`).
final Provider<PartyBalanceCalculator> partyBalanceCalculatorProvider =
    Provider<PartyBalanceCalculator>((ref) {
      return PartyBalanceCalculator(ref.watch(appDatabaseProvider));
    });

/// Reactively watches the effective offline balance (in integer piastres) for
/// a `(PartyKind, partyId)` tuple.
final StreamProviderFamily<int, (PartyKind, String)>
partyEffectiveBalanceProvider = StreamProvider.family<int, (PartyKind, String)>(
  (ref, key) {
    final (kind, partyId) = key;
    return ref
        .watch(partyBalanceCalculatorProvider)
        .watchEffectiveBalance(kind, partyId);
  },
);

/// Provides the offline-first receipt & payment voucher service (`TAS2-46`).
final Provider<VoucherService> voucherServiceProvider =
    Provider<VoucherService>((ref) {
      return VoucherService(
        ref.watch(appDatabaseProvider),
        enabledModules: () => ref.read(enabledModulesProvider),
      );
    });

/// Provides the 58mm thermal voucher receipt printer service (`TAS2-46`).
final Provider<VoucherPrinterService> voucherPrinterServiceProvider =
    Provider<VoucherPrinterService>((ref) {
      return VoucherPrinterService(
        renderer: ref.watch(receiptRendererProvider),
        printer: ref.watch(receiptPrinterProvider),
        settingsRepository: ref.watch(localSettingsRepositoryProvider),
      );
    });

/// Optional online fetcher for server-projected `accountEntries` (`TAS2-47`).
///
/// Degrades cleanly to `null` (offline-only) when Firebase is uninitialized in
/// tests or headless environments; overridable in tests to inject cloud lines.
final Provider<ServerAccountEntriesFetcher?>
serverAccountEntriesFetcherProvider = Provider<ServerAccountEntriesFetcher?>((
  ref,
) {
  try {
    return FirestoreAccountEntriesFetcher(
      firestore: FirebaseFirestore.instance,
    );
  } on Object {
    return null;
  }
});

/// Provides the offline-first account statement & debt aging service
/// (`TAS2-47`).
final Provider<AccountStatementService> accountStatementServiceProvider =
    Provider<AccountStatementService>((ref) {
      return AccountStatementService(
        ref.watch(appDatabaseProvider),
        serverFetcher: ref.watch(serverAccountEntriesFetcherProvider),
      );
    });

/// Provides the 58mm thermal account statement printer service (`TAS2-47`).
final Provider<PartyStatementPrinterService>
partyStatementPrinterServiceProvider = Provider<PartyStatementPrinterService>((
  ref,
) {
  return PartyStatementPrinterService(
    renderer: ref.watch(receiptRendererProvider),
    printer: ref.watch(receiptPrinterProvider),
    settingsRepository: ref.watch(localSettingsRepositoryProvider),
  );
});

/// Strict RBAC gate for recording customer receipts & supplier payments
/// (`AppModule.credit` + `AppPermission.creditCollect`, `TAS2-46`).
final Provider<bool> canCollectCreditProvider = Provider<bool>((ref) {
  final modules = ref.watch(enabledModulesProvider);
  if (!modules.contains(AppModule.credit)) return false;
  final member = ref.watch(memberSessionProvider).activeMember;
  if (member == null || !member.isActive) return false;
  if (member.roleId == 'owner') return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return role.permissions.contains(AppPermission.creditCollect);
});

/// Strict RBAC gate for viewing account statements and debt aging reports
/// (`AppModule.credit` + owner or any `credit.*` permission, `TAS2-47`).
final Provider<bool> canViewCreditStatementsProvider = Provider<bool>((ref) {
  final modules = ref.watch(enabledModulesProvider);
  if (!modules.contains(AppModule.credit)) return false;
  final member = ref.watch(memberSessionProvider).activeMember;
  if (member == null || !member.isActive) return false;
  if (member.roleId == 'owner') return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return role.permissions.contains(AppPermission.creditCollect) ||
      role.permissions.contains(AppPermission.creditSellOnCredit) ||
      role.permissions.contains(AppPermission.creditAdjustLimit);
});

/// Watches recent vouchers for `(branchId, kind?)`, newest first (`TAS2-46`).
final StreamProviderFamily<
  List<CommittedVoucher>,
  ({String branchId, VoucherKind? kind})
>
recentVouchersProvider =
    StreamProvider.family<
      List<CommittedVoucher>,
      ({String branchId, VoucherKind? kind})
    >((ref, args) {
      return ref
          .watch(voucherServiceProvider)
          .watchVouchers(branchId: args.branchId, kind: args.kind);
    });

/// Reactively watches the debt aging & receivables/payables report as of
/// `asOfBusinessDay` (`yyyyMMdd`, `TAS2-47`).
final StreamProviderFamily<DebtAgingReport, String> debtAgingReportProvider =
    StreamProvider.autoDispose.family<DebtAgingReport, String>((
      ref,
      asOfBusinessDay,
    ) {
      return ref
          .watch(accountStatementServiceProvider)
          .watchDebtAgingReport(asOfBusinessDay: asOfBusinessDay);
    });

/// Query key for [partyAccountStatementProvider] (`TAS2-47`).
typedef PartyStatementQuery = ({
  PartyKind kind,
  String partyId,
  String fromBusinessDay,
  String toBusinessDay,
});

/// Loads a [PartyAccountStatement] for [PartyStatementQuery], merging local
/// Drift documents with optional online cloud `accountEntries` (`TAS2-47`).
///
/// Owners and members with all-branch access (`branchIds.isEmpty`) query
/// company-wide (`branchId = null`) so all branches reconcile identically with
/// the company-wide balance; branch-restricted members query only their branch
/// and receive a branch-scoped statement (`isBranchScoped = true`).
final FutureProviderFamily<PartyAccountStatement, PartyStatementQuery>
partyAccountStatementProvider = FutureProvider.autoDispose
    .family<PartyAccountStatement, PartyStatementQuery>((ref, query) {
      final identity = ref.watch(deviceActivationProvider).identity;
      final member = ref.watch(memberSessionProvider).activeMember;
      final hasCompanyWideScope =
          member != null &&
          (member.roleId == SystemRoleId.owner || member.branchIds.isEmpty);
      return ref
          .watch(accountStatementServiceProvider)
          .loadPartyStatement(
            kind: query.kind,
            partyId: query.partyId,
            fromBusinessDay: query.fromBusinessDay,
            toBusinessDay: query.toBusinessDay,
            companyId: identity?.companyId,
            branchId: hasCompanyWideScope ? null : identity?.branchId,
          );
    });
