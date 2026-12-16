import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/money.dart';

/// Kind of scheduled promotional offer (`TAS2-38`).
enum OfferKind {
  percent('percent', 'نسبة %'),
  fixedAmount('fixed_amount', 'مبلغ ثابت'),
  buyXGetY('buy_x_get_y', 'كمية مجانية');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static OfferKind parse(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'fixed_amount' => OfferKind.fixedAmount,
      'buy_x_get_y' => OfferKind.buyXGetY,
      _ => OfferKind.percent,
    };
  }
}

/// Target scope of a scheduled offer (`TAS2-38` AC #1: product or category).
enum OfferTargetType {
  product('product', 'صنف'),
  category('category', 'تصنيف');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static OfferTargetType parse(String raw) {
    return raw.trim().toLowerCase() == 'category'
        ? OfferTargetType.category
        : OfferTargetType.product;
  }
}

/// Lifecycle state of an offer relative to the current clock (`nowMs`).
enum OfferScheduleState {
  active('نشط الآن'),
  scheduled('مجدول'),
  expired('منتهي'),
  inactive('موقوف');

  new(this.labelAr);

  final String labelAr;
}

/// Domain model for a scheduled promotional offer (`offers/{id}`, `TAS2-38`).
///
/// Strictly integer math:
/// - [discountBp] is basis points (`1..10000`, e.g. `1500` = 15%).
/// - [discountAmountPiastres] is integer piastres off per sale unit.
/// - [buyQtyMilli] and [freeQtyMilli] are integer thousandths (`*Milli`).
/// - [startsAtMs] and [endsAtMs] are inclusive epoch ms UTC.
@immutable
class ScheduledOffer {
  const new({
    required this.id,
    required this.name,
    required this.kind,
    required this.targetType,
    required this.targetId,
    required this.startsAtMs,
    required this.endsAtMs,
    this.branchId,
    this.discountBp = 0,
    this.discountAmountPiastres = 0,
    this.buyQtyMilli = 0,
    this.freeQtyMilli = 0,
    this.isActive = true,
    this.revision = 1,
    this.createdAtMs = 0,
    this.updatedAtMs = 0,
    this.targetName,
  });

  factory fromRow(OfferRow row, {String? targetName}) => ScheduledOffer(
    id: row.id,
    name: row.name,
    kind: OfferKind.parse(row.kind),
    targetType: OfferTargetType.parse(row.targetType),
    targetId: row.targetId,
    branchId: row.branchId,
    discountBp: row.discountBp,
    discountAmountPiastres: row.discountAmountPiastres,
    buyQtyMilli: row.buyQtyMilli,
    freeQtyMilli: row.freeQtyMilli,
    startsAtMs: row.startsAt,
    endsAtMs: row.endsAt,
    isActive: row.isActive,
    revision: row.revision,
    createdAtMs: row.createdAt,
    updatedAtMs: row.updatedAt,
    targetName: targetName,
  );

  final String id;
  final String name;
  final OfferKind kind;
  final OfferTargetType targetType;
  final String targetId;
  final String? branchId;
  final int discountBp;
  final int discountAmountPiastres;
  final int buyQtyMilli;
  final int freeQtyMilli;
  final int startsAtMs;
  final int endsAtMs;
  final bool isActive;
  final int revision;
  final int createdAtMs;
  final int updatedAtMs;

  /// Optional resolved product or category display name for UI cards.
  final String? targetName;

  /// Whether this offer applies to [currentBranchId] at [nowMs].
  bool isEffectiveAt({required int nowMs, String? currentBranchId}) {
    if (!isActive) return false;
    if (endsAtMs <= startsAtMs) return false;
    if (nowMs < startsAtMs || nowMs > endsAtMs) return false;
    if (branchId != null &&
        branchId!.isNotEmpty &&
        currentBranchId != null &&
        currentBranchId.isNotEmpty &&
        branchId != currentBranchId) {
      return false;
    }
    return true;
  }

  /// Resolves UI schedule state relative to [nowMs].
  OfferScheduleState scheduleStateAt(int nowMs) {
    if (!isActive) return OfferScheduleState.inactive;
    if (nowMs < startsAtMs) return OfferScheduleState.scheduled;
    if (nowMs > endsAtMs) return OfferScheduleState.expired;
    return OfferScheduleState.active;
  }

  /// Human-readable Arabic summary of the offer mechanics (Western digits).
  String get benefitSummaryAr {
    return switch (kind) {
      OfferKind.percent => 'خصم ${_formatBpPercent(discountBp)}',
      OfferKind.fixedAmount =>
        'خصم ${Money.format(discountAmountPiastres)} / وحدة',
      OfferKind.buyXGetY =>
        'اشتري ${Money.qty(buyQtyMilli)} واحصل على '
            '${Money.qty(freeQtyMilli)} مجاناً',
    };
  }

  ScheduledOffer copyWith({
    String? name,
    OfferKind? kind,
    OfferTargetType? targetType,
    String? targetId,
    String? branchId,
    bool clearBranchId = false,
    int? discountBp,
    int? discountAmountPiastres,
    int? buyQtyMilli,
    int? freeQtyMilli,
    int? startsAtMs,
    int? endsAtMs,
    bool? isActive,
    int? revision,
    int? createdAtMs,
    int? updatedAtMs,
    String? targetName,
  }) {
    return ScheduledOffer(
      id: id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      targetType: targetType ?? this.targetType,
      targetId: targetId ?? this.targetId,
      branchId: clearBranchId ? null : (branchId ?? this.branchId),
      discountBp: discountBp ?? this.discountBp,
      discountAmountPiastres:
          discountAmountPiastres ?? this.discountAmountPiastres,
      buyQtyMilli: buyQtyMilli ?? this.buyQtyMilli,
      freeQtyMilli: freeQtyMilli ?? this.freeQtyMilli,
      startsAtMs: startsAtMs ?? this.startsAtMs,
      endsAtMs: endsAtMs ?? this.endsAtMs,
      isActive: isActive ?? this.isActive,
      revision: revision ?? this.revision,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      targetName: targetName ?? this.targetName,
    );
  }

  Map<String, Object?> toMasterDataJson() => <String, Object?>{
    'name': name,
    'kind': kind.code,
    'targetType': targetType.code,
    'targetId': targetId,
    'branchId': branchId,
    'discountBp': discountBp,
    'discountAmountPiastres': discountAmountPiastres,
    'buyQtyMilli': buyQtyMilli,
    'freeQtyMilli': freeQtyMilli,
    'startsAt': startsAtMs,
    'endsAt': endsAtMs,
    'isActive': isActive,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScheduledOffer &&
          id == other.id &&
          name == other.name &&
          kind == other.kind &&
          targetType == other.targetType &&
          targetId == other.targetId &&
          branchId == other.branchId &&
          discountBp == other.discountBp &&
          discountAmountPiastres == other.discountAmountPiastres &&
          buyQtyMilli == other.buyQtyMilli &&
          freeQtyMilli == other.freeQtyMilli &&
          startsAtMs == other.startsAtMs &&
          endsAtMs == other.endsAtMs &&
          isActive == other.isActive &&
          revision == other.revision &&
          createdAtMs == other.createdAtMs &&
          updatedAtMs == other.updatedAtMs &&
          targetName == other.targetName;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    kind,
    targetType,
    targetId,
    branchId,
    discountBp,
    discountAmountPiastres,
    buyQtyMilli,
    freeQtyMilli,
    startsAtMs,
    endsAtMs,
    isActive,
    revision,
    createdAtMs,
    updatedAtMs,
    targetName,
  );
}

String _formatBpPercent(int bp) {
  final whole = bp ~/ 100;
  final frac = bp % 100;
  if (frac == 0) return '$whole%';
  final fracStr = frac
      .toString()
      .padLeft(2, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return '$whole.$fracStr%';
}

/// Result of applying a scheduled offer to a single POS line (`TAS2-38`).
@immutable
class AppliedOfferResult {
  const new({
    required this.offer,
    required this.discountPiastres,
    this.freeQuantityMilli = 0,
  });

  final ScheduledOffer offer;
  final int discountPiastres;

  /// Non-zero for `buy_x_get_y` offers (`bundles * freeQtyMilli`).
  final int freeQuantityMilli;

  String get offerId => offer.id;
  int get offerRevision => offer.revision;
  String get offerName => offer.name;
}
