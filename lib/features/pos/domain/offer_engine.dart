import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';

/// Pure integer offer calculation & selection engine (`TAS2-38`).
///
/// Mirrors `functions/src/core/offers.ts` line-for-line so client POS cart
/// previews, `SalesService` commits, and `syncPush` server verification always
/// produce identical integer piastre discounts (zero `double`).
///
/// Rules:
/// - `percent`: `roundMulDiv(lineGross, discountBp, 10000)` capped at
///   `lineGross`.
/// - `fixed_amount`: `roundMulDiv(discountAmountPiastres, quantityMilli, 1000)`
///   capped at `lineGross`.
/// - `buy_x_get_y`: `bundles = quantityMilli ~/ (buyQtyMilli + freeQtyMilli)`,
///   `freeQtyTotal = bundles * freeQtyMilli`,
///   discount = `roundMulDiv(unitPrice, freeQtyTotal, 1000)` capped at
///   `lineGross`. (Example: buy 2 get 1 free -> bundle = 3; qty 2 -> 0 free;
///   qty 3 -> 1 free; qty 5 -> 1 free; qty 6 -> 2 free.)
/// - Conflict resolution when multiple offers match the same line:
///   1. Highest integer `discountPiastres` wins (best for customer).
///   2. Tie-breaker: `product` target beats `category` target.
///   3. Tie-breaker: lexicographically smallest `offer.id`.
class OfferEngine {
  const new _();

  /// Computes the integer piastre discount and optional free quantity for one
  /// [offer] against a line with [unitPrice], [quantityMilli], and [lineGross].
  ///
  /// Does NOT check schedule/target/branch eligibility — use
  /// [evaluateBestOffer] for full eligibility filtering.
  static ({int discountPiastres, int freeQuantityMilli}) computeOfferDiscount({
    required ScheduledOffer offer,
    required int unitPrice,
    required int quantityMilli,
    required int lineGross,
  }) {
    if (lineGross <= 0 || quantityMilli <= 0 || unitPrice < 0) {
      return (discountPiastres: 0, freeQuantityMilli: 0);
    }

    var rawDiscount = 0;
    var freeQtyTotal = 0;

    switch (offer.kind) {
      case OfferKind.percent:
        if (offer.discountBp > 0) {
          final clampedBp = offer.discountBp > 10000 ? 10000 : offer.discountBp;
          rawDiscount = roundMulDiv(lineGross, clampedBp, 10000);
        }
      case OfferKind.fixedAmount:
        if (offer.discountAmountPiastres > 0) {
          rawDiscount = roundMulDiv(
            offer.discountAmountPiastres,
            quantityMilli,
            1000,
          );
        }
      case OfferKind.buyXGetY:
        if (offer.buyQtyMilli > 0 && offer.freeQtyMilli > 0 && unitPrice > 0) {
          final bundleMilli = offer.buyQtyMilli + offer.freeQtyMilli;
          if (bundleMilli > 0 && quantityMilli >= bundleMilli) {
            final bundles = quantityMilli ~/ bundleMilli;
            freeQtyTotal = bundles * offer.freeQtyMilli;
            rawDiscount = roundMulDiv(unitPrice, freeQtyTotal, 1000);
          }
        }
    }

    if (rawDiscount <= 0) {
      return (discountPiastres: 0, freeQuantityMilli: 0);
    }
    final capped = rawDiscount > lineGross ? lineGross : rawDiscount;
    return (discountPiastres: capped, freeQuantityMilli: freeQtyTotal);
  }

  /// Evaluates all [offers] and returns the single best eligible offer for a
  /// line at [nowMs] in [branchId], or `null` if none applies with discount
  /// greater than zero.
  static AppliedOfferResult? evaluateBestOffer({
    required Iterable<ScheduledOffer> offers,
    required String productId,
    required int unitPrice,
    required int quantityMilli,
    required int lineGross,
    required int nowMs,
    String? categoryId,
    String? branchId,
  }) {
    AppliedOfferResult? best;

    for (final offer in offers) {
      if (!offer.isEffectiveAt(nowMs: nowMs, currentBranchId: branchId)) {
        continue;
      }
      final matchesTarget = switch (offer.targetType) {
        OfferTargetType.product => offer.targetId == productId,
        OfferTargetType.category =>
          categoryId != null &&
              categoryId.isNotEmpty &&
              offer.targetId == categoryId,
      };
      if (!matchesTarget) continue;

      final calc = computeOfferDiscount(
        offer: offer,
        unitPrice: unitPrice,
        quantityMilli: quantityMilli,
        lineGross: lineGross,
      );
      if (calc.discountPiastres <= 0) continue;

      final candidate = AppliedOfferResult(
        offer: offer,
        discountPiastres: calc.discountPiastres,
        freeQuantityMilli: calc.freeQuantityMilli,
      );

      if (best == null || _isBetter(candidate, best)) {
        best = candidate;
      }
    }

    return best;
  }

  static bool _isBetter(AppliedOfferResult a, AppliedOfferResult b) {
    if (a.discountPiastres != b.discountPiastres) {
      return a.discountPiastres > b.discountPiastres;
    }
    if (a.offer.targetType != b.offer.targetType) {
      return a.offer.targetType == OfferTargetType.product;
    }
    return a.offer.id.compareTo(b.offer.id) < 0;
  }
}
