import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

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
