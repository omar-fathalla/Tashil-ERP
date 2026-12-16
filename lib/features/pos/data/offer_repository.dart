import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';

/// Input payload for creating or updating a scheduled offer (`TAS2-38`).
class OfferDraftInput {
  const new({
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
  });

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
}

/// Repository for the `offers` Reference collection (`TAS2-38`).
///
/// Architectural contract (`core-schema §1.6`, `sync-strategy §3`):
/// - Reads stream reactively from Drift (`offers` joined with `products` and
///   `categories` for display names).
/// - Writes ALWAYS go online through [MasterDataClient] (`upsertMaster`
///   collection `'offers'`, permission `products.price_change`).
/// - Local Drift rows are never written before server ACK and never enqueued
///   to `sync_outbox`.
class OfferRepository {
  new(
    this._db, {
    required this._client,
    DateTime Function()? now,
    this._ulidFactory,
    this.onAfterMutation,
  }) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final MasterDataClient _client;
  final DateTime Function() _now;
  UlidFactory? _ulidFactory;
  final Future<void> Function()? onAfterMutation;

  int _nowMs() => _now().toUtc().millisecondsSinceEpoch;

  /// Watches all non-deleted offers (optionally filtered to offers applicable
  /// to [branchId], i.e., `branch_id IS NULL OR branch_id = branchId`),
  /// enriched with the target product or category display name.
  Stream<List<ScheduledOffer>> watchOffers({String? branchId}) {
    final hasBranch = branchId != null && branchId.isNotEmpty;
    final sql = hasBranch
        ? '''
          SELECT
            o.*,
            CASE
              WHEN o.target_type = 'product' THEN p.name
              WHEN o.target_type = 'category' THEN c.name
              ELSE NULL
            END AS target_name
          FROM offers o
          LEFT JOIN products p ON o.target_type = 'product' AND o.target_id = p.id
          LEFT JOIN categories c ON o.target_type = 'category' AND o.target_id = c.id
          WHERE o.deleted_at IS NULL
            AND (o.branch_id IS NULL OR o.branch_id = ?)
          ORDER BY o.is_active DESC, o.starts_at DESC, o.id DESC
        '''
        : '''
          SELECT
            o.*,
            CASE
              WHEN o.target_type = 'product' THEN p.name
              WHEN o.target_type = 'category' THEN c.name
              ELSE NULL
            END AS target_name
          FROM offers o
          LEFT JOIN products p ON o.target_type = 'product' AND o.target_id = p.id
          LEFT JOIN categories c ON o.target_type = 'category' AND o.target_id = c.id
          WHERE o.deleted_at IS NULL
          ORDER BY o.is_active DESC, o.starts_at DESC, o.id DESC
        ''';

    return _db
        .customSelect(
          sql,
          variables: hasBranch ? [Variable.withString(branchId)] : const [],
          readsFrom: {_db.offers, _db.products, _db.categories},
        )
        .watch()
        .map(
          (rows) => List<ScheduledOffer>.unmodifiable([
            for (final r in rows) _fromQueryRow(r),
          ]),
        );
  }

  /// Watches all active non-deleted offers applicable to [branchId] (schedule
  /// window filtering is evaluated dynamically at sale/cart time via
  /// `OfferEngine.evaluateBestOffer`).
  Stream<List<ScheduledOffer>> watchActiveOffers({String? branchId}) {
    return watchOffers(branchId: branchId).map(
      (list) => List<ScheduledOffer>.unmodifiable([
        for (final o in list)
          if (o.isActive) o,
      ]),
    );
  }

  /// Creates a new scheduled offer online via `upsertMaster` and caches the
  /// server-confirmed revision in Drift.
  Future<ScheduledOffer> createOffer(OfferDraftInput input) async {
    _validateDraft(input);
    final nowMs = _nowMs();
    final id = await _mintMonotonicUlid(nowMs);
    final payload = _buildPayload(input);
    final result = await _callUpsert(
      id: id,
      data: payload,
      expectedRevision: 0,
    );
    await _cacheConfirmedOffer(
      id: id,
      input: input,
      revision: result.revision,
      nowMs: nowMs,
      isCreate: true,
    );
    await _notifyAfterMutation();
    return ScheduledOffer(
      id: id,
      name: input.name.trim(),
      kind: input.kind,
      targetType: input.targetType,
      targetId: input.targetId.trim(),
      branchId: _cleanOptional(input.branchId),
      discountBp: input.kind == OfferKind.percent ? input.discountBp : 0,
      discountAmountPiastres: input.kind == OfferKind.fixedAmount
          ? input.discountAmountPiastres
          : 0,
      buyQtyMilli: input.kind == OfferKind.buyXGetY ? input.buyQtyMilli : 0,
      freeQtyMilli: input.kind == OfferKind.buyXGetY ? input.freeQtyMilli : 0,
      startsAtMs: input.startsAtMs,
      endsAtMs: input.endsAtMs,
      isActive: input.isActive,
      revision: result.revision,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );
  }

  /// Updates an existing scheduled offer online via `upsertMaster` with
  /// optimistic concurrency (`expectedRevision`).
  Future<ScheduledOffer> updateOffer({
    required ScheduledOffer existing,
    required OfferDraftInput input,
  }) async {
    _validateDraft(input);
    final nowMs = _nowMs();
    final payload = _buildPayload(input);
    final result = await _callUpsert(
      id: existing.id,
      data: payload,
      expectedRevision: existing.revision,
    );
    await _cacheConfirmedOffer(
      id: existing.id,
      input: input,
      revision: result.revision,
      nowMs: nowMs,
      isCreate: false,
      existingCreatedAtMs: existing.createdAtMs,
    );
    await _notifyAfterMutation();
    return existing.copyWith(
      name: input.name.trim(),
      kind: input.kind,
      targetType: input.targetType,
      targetId: input.targetId.trim(),
      branchId: _cleanOptional(input.branchId),
      clearBranchId: _cleanOptional(input.branchId) == null,
      discountBp: input.kind == OfferKind.percent ? input.discountBp : 0,
      discountAmountPiastres: input.kind == OfferKind.fixedAmount
          ? input.discountAmountPiastres
          : 0,
      buyQtyMilli: input.kind == OfferKind.buyXGetY ? input.buyQtyMilli : 0,
      freeQtyMilli: input.kind == OfferKind.buyXGetY ? input.freeQtyMilli : 0,
      startsAtMs: input.startsAtMs,
      endsAtMs: input.endsAtMs,
      isActive: input.isActive,
      revision: result.revision,
      updatedAtMs: nowMs,
    );
  }

  /// Tombstones an offer online via `upsertMaster(delete: true)`.
  Future<void> deleteOffer(ScheduledOffer offer) async {
    final nowMs = _nowMs();
    final result = await _callTombstone(
      id: offer.id,
      expectedRevision: offer.revision,
    );
    await _db.transaction(() async {
      final local = await (_db.select(
        _db.offers,
      )..where((t) => t.id.equals(offer.id))).getSingleOrNull();
      if (local != null && result.revision <= local.revision) return;
      await (_db.update(_db.offers)..where((t) => t.id.equals(offer.id))).write(
        OffersCompanion(
          isActive: const Value(false),
          revision: Value(result.revision),
          updatedAt: Value(nowMs),
          deletedAt: Value(nowMs),
        ),
      );
    });
    await _notifyAfterMutation();
  }

  Future<UpsertMasterResult> _callUpsert({
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    try {
      return await _client.upsert(
        collection: 'offers',
        id: id,
        data: data,
        expectedRevision: expectedRevision,
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutation();
      }
      rethrow;
    }
  }

  Future<UpsertMasterResult> _callTombstone({
    required String id,
    required int expectedRevision,
  }) async {
    try {
      return await _client.tombstone(
        collection: 'offers',
        id: id,
        expectedRevision: expectedRevision,
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutation();
      }
      rethrow;
    }
  }

  Future<void> _cacheConfirmedOffer({
    required String id,
    required OfferDraftInput input,
    required int revision,
    required int nowMs,
    required bool isCreate,
    int? existingCreatedAtMs,
  }) async {
    await _db.transaction(() async {
      final local = await (_db.select(
        _db.offers,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (local != null && revision <= local.revision) return;

      await _db
          .into(_db.offers)
          .insertOnConflictUpdate(
            OffersCompanion.insert(
              id: id,
              name: input.name.trim(),
              kind: input.kind.code,
              targetType: input.targetType.code,
              targetId: input.targetId.trim(),
              branchId: Value(_cleanOptional(input.branchId)),
              discountBp: Value(
                input.kind == OfferKind.percent ? input.discountBp : 0,
              ),
              discountAmountPiastres: Value(
                input.kind == OfferKind.fixedAmount
                    ? input.discountAmountPiastres
                    : 0,
              ),
              buyQtyMilli: Value(
                input.kind == OfferKind.buyXGetY ? input.buyQtyMilli : 0,
              ),
              freeQtyMilli: Value(
                input.kind == OfferKind.buyXGetY ? input.freeQtyMilli : 0,
              ),
              startsAt: input.startsAtMs,
              endsAt: input.endsAtMs,
              isActive: Value(input.isActive),
              revision: revision,
              createdAt: isCreate
                  ? nowMs
                  : (existingCreatedAtMs ?? local?.createdAt ?? nowMs),
              updatedAt: nowMs,
              deletedAt: const Value(null),
            ),
          );
    });
  }

  Map<String, Object?> _buildPayload(
    OfferDraftInput input,
  ) => <String, Object?>{
    'name': input.name.trim(),
    'kind': input.kind.code,
    'targetType': input.targetType.code,
    'targetId': input.targetId.trim(),
    'branchId': _cleanOptional(input.branchId),
    'discountBp': input.kind == OfferKind.percent ? input.discountBp : 0,
    'discountAmountPiastres': input.kind == OfferKind.fixedAmount
        ? input.discountAmountPiastres
        : 0,
    'buyQtyMilli': input.kind == OfferKind.buyXGetY ? input.buyQtyMilli : 0,
    'freeQtyMilli': input.kind == OfferKind.buyXGetY ? input.freeQtyMilli : 0,
    'startsAt': input.startsAtMs,
    'endsAt': input.endsAtMs,
    'isActive': input.isActive,
  };

  void _validateDraft(OfferDraftInput input) {
    if (input.name.trim().isEmpty) {
      throw const UpsertMasterException(
        kind: UpsertMasterErrorKind.invalidArgument,
        code: 'invalid-argument',
        message: 'Offer name is required.',
        messageAr: 'يرجى إدخال اسم العرض.',
      );
    }
    if (!isValidUlid(input.targetId.trim())) {
      throw const UpsertMasterException(
        kind: UpsertMasterErrorKind.invalidArgument,
        code: 'invalid-argument',
        message: 'Offer targetId must be a valid ULID.',
        messageAr: 'يرجى اختيار الصنف أو التصنيف المستهدف.',
      );
    }
    if (input.endsAtMs <= input.startsAtMs) {
      throw const UpsertMasterException(
        kind: UpsertMasterErrorKind.invalidArgument,
        code: 'invalid-argument',
        message: 'Offer endsAtMs must be greater than startsAtMs.',
        messageAr: 'تاريخ نهاية العرض يجب أن يكون بعد تاريخ البداية.',
      );
    }
    switch (input.kind) {
      case OfferKind.percent:
        if (input.discountBp < 1 || input.discountBp > 10000) {
          throw const UpsertMasterException(
            kind: UpsertMasterErrorKind.invalidArgument,
            code: 'invalid-argument',
            message: 'Percent offer discountBp must be 1..10000.',
            messageAr: 'نسبة الخصم يجب أن تكون بين 0.01% و 100%.',
          );
        }
      case OfferKind.fixedAmount:
        if (input.discountAmountPiastres < 1) {
          throw const UpsertMasterException(
            kind: UpsertMasterErrorKind.invalidArgument,
            code: 'invalid-argument',
            message: 'Fixed offer discountAmountPiastres must be >= 1.',
            messageAr: 'مبلغ الخصم يجب أن يكون أكبر من صفر.',
          );
        }
      case OfferKind.buyXGetY:
        if (input.buyQtyMilli < 1 || input.freeQtyMilli < 1) {
          throw const UpsertMasterException(
            kind: UpsertMasterErrorKind.invalidArgument,
            code: 'invalid-argument',
            message:
                'Buy-X-Get-Y requires positive buyQtyMilli & freeQtyMilli.',
            messageAr: 'كمية الشراء والكمية المجانية يجب أن تكونا أكبر من صفر.',
          );
        }
    }
  }

  Future<String> _mintMonotonicUlid(int nowMs) async {
    _ulidFactory ??= UlidFactory();
    final factory = _ulidFactory!;
    final row = await (_db.select(
      _db.syncState,
    )..where((t) => t.key.equals(SyncStateKeys.ulidLastMs))).getSingleOrNull();
    final persisted = row != null ? (int.tryParse(row.value) ?? -1) : -1;
    var ts = nowMs;
    if (persisted >= 0 && ts <= persisted) {
      ts = factory.lastTimestampMs >= persisted
          ? factory.lastTimestampMs
          : persisted + 1;
    } else if (factory.lastTimestampMs > ts) {
      ts = factory.lastTimestampMs;
    }
    final id = factory.next(ts);
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: SyncStateKeys.ulidLastMs,
            value: '${factory.lastTimestampMs}',
            updatedAt: nowMs,
          ),
        );
    return id;
  }

  Future<void> _notifyAfterMutation() async {
    final cb = onAfterMutation;
    if (cb == null) return;
    try {
      await cb();
    } on Object {
      // Fail-open background refresh.
    }
  }

  static String? _cleanOptional(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  static ScheduledOffer _fromQueryRow(QueryRow r) {
    return ScheduledOffer(
      id: r.read<String>('id'),
      name: r.read<String>('name'),
      kind: OfferKind.parse(r.read<String>('kind')),
      targetType: OfferTargetType.parse(r.read<String>('target_type')),
      targetId: r.read<String>('target_id'),
      branchId: r.readNullable<String>('branch_id'),
      discountBp: r.read<int>('discount_bp'),
      discountAmountPiastres: r.read<int>('discount_amount_piastres'),
      buyQtyMilli: r.read<int>('buy_qty_milli'),
      freeQtyMilli: r.read<int>('free_qty_milli'),
      startsAtMs: r.read<int>('starts_at'),
      endsAtMs: r.read<int>('ends_at'),
      isActive: r.read<bool>('is_active'),
      revision: r.read<int>('revision'),
      createdAtMs: r.read<int>('created_at'),
      updatedAtMs: r.read<int>('updated_at'),
      targetName: r.readNullable<String>('target_name'),
    );
  }
}
