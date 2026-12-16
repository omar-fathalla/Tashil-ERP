import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/credit/data/voucher_printer_service.dart';
import 'package:tashil_erp/features/credit/data/voucher_service.dart';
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
