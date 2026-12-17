import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';

/// Maximum allowed expense category name length (`upsertMasterLogic.ts`).
const int kMaxExpenseCategoryNameLength = 120;

/// Online-first repository for the `expenseCategories` Reference collection
/// (`TAS2-48`, `core-schema §1.6`).
///
/// Architectural contract:
/// - Reads stream reactively from Drift (`expense_categories`).
/// - Writes ALWAYS go online through [MasterDataClient] (`upsertMaster`).
/// - Local Drift rows are NEVER mutated before server ACK and NEVER written to
///   `sync_outbox`.
class ExpenseCategoryRepository {
  new(
    this._db, {
    required this._client,
    int Function()? now,
    this._ulidFactory,
    this.onAfterMutation,
  }) : _now = now ?? _defaultNowMs;

  final AppDatabase _db;
  final MasterDataClient _client;
  final int Function() _now;
  UlidFactory? _ulidFactory;
  final Future<void> Function()? onAfterMutation;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  /// Watches all non-deleted expense categories (active first, then name ASC).
  Stream<List<ExpenseCategoryView>> watchAllCategories() {
    return (_db.select(_db.expenseCategories)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy(<OrderingTerm Function(ExpenseCategories)>[
            (t) => OrderingTerm.desc(t.isActive),
            (t) => OrderingTerm.asc(t.name),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .watch()
        .map(
          (rows) => List<ExpenseCategoryView>.unmodifiable(
            rows.map(
              (r) => ExpenseCategoryView(
                id: r.id,
                name: r.name,
                isActive: r.isActive,
                revision: r.revision,
                updatedAtMs: r.updatedAt,
              ),
            ),
          ),
        );
  }

  /// Validates an expense category display name and returns an Arabic error
  /// message if invalid, or `null` when valid.
  static String? validateName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'اسم نوع المصروف مطلوب.';
    }
    if (trimmed.length > kMaxExpenseCategoryNameLength) {
      return 'الاسم يجب ألا يتجاوز $kMaxExpenseCategoryNameLength حرفاً.';
    }
    return null;
  }

  /// Creates or updates an expense category online via
  /// `upsertMaster('expenseCategories')` and caches the ACKed revision in
  /// Drift.
  Future<ExpenseCategoryView> saveCategory({
    required String name,
    String? id,
    bool isActive = true,
    int? expectedRevision,
  }) async {
    final trimmed = name.trim();
    final err = validateName(trimmed);
    if (err != null) {
      throw ExpenseException(err, code: 'invalid_category_name');
    }

    final isCreate = id == null || id.trim().isEmpty;
    final resolvedId = isCreate ? await _mintUlid() : id.trim();
    if (!isValidUlid(resolvedId)) {
      throw const ExpenseException(
        'معرّف نوع المصروف غير صالح.',
        code: 'invalid_category',
      );
    }

    final existing = isCreate
        ? null
        : await (_db.select(
            _db.expenseCategories,
          )..where((t) => t.id.equals(resolvedId))).getSingleOrNull();
    final resolvedExpectedRevision =
        expectedRevision ?? (isCreate ? null : existing?.revision);

    final UpsertMasterResult result;
    try {
      result = await _client.upsert(
        collection: 'expenseCategories',
        id: resolvedId,
        expectedRevision: resolvedExpectedRevision,
        data: <String, Object?>{'name': trimmed, 'isActive': isActive},
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutationFailOpen();
      }
      rethrow;
    }

    final nowMs = _now();
    final createdAt = existing?.createdAt ?? nowMs;
    await _db.transaction(() async {
      final latest = await (_db.select(
        _db.expenseCategories,
      )..where((t) => t.id.equals(resolvedId))).getSingleOrNull();
      if (latest != null && latest.revision >= result.revision) {
        return;
      }
      await _db
          .into(_db.expenseCategories)
          .insertOnConflictUpdate(
            ExpenseCategoriesCompanion(
              id: Value(resolvedId),
              name: Value(trimmed),
              isActive: Value(isActive),
              revision: Value(result.revision),
              createdAt: Value(latest?.createdAt ?? createdAt),
              updatedAt: Value(nowMs),
              deletedAt: const Value(null),
            ),
          );
    });

    await _notifyAfterMutationFailOpen();
    return ExpenseCategoryView(
      id: resolvedId,
      name: trimmed,
      isActive: isActive,
      revision: result.revision,
      updatedAtMs: nowMs,
    );
  }

  /// Enables or disables [category] online via
  /// `upsertMaster('expenseCategories')`.
  Future<ExpenseCategoryView> setCategoryActive({
    required ExpenseCategoryView category,
    required bool isActive,
  }) {
    return saveCategory(
      id: category.id,
      name: category.name,
      isActive: isActive,
      expectedRevision: category.revision,
    );
  }

  Future<String> _mintUlid() async {
    var factory = _ulidFactory;
    if (factory == null) {
      final stateRow =
          await (_db.select(_db.syncState)
                ..where((t) => t.key.equals(SyncStateKeys.ulidLastMs)))
              .getSingleOrNull();
      final savedMs = stateRow == null
          ? -1
          : (int.tryParse(stateRow.value) ?? -1);
      factory = UlidFactory(initialLastMs: savedMs, nowMs: _now);
      _ulidFactory = factory;
    }
    final previousMs = factory.lastTimestampMs;
    final ulid = factory.next();
    final updatedMs = factory.lastTimestampMs;
    if (updatedMs > previousMs) {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion(
              key: const Value(SyncStateKeys.ulidLastMs),
              value: Value('$updatedMs'),
              updatedAt: Value(_now()),
            ),
          );
    }
    return ulid;
  }

  Future<void> _notifyAfterMutationFailOpen() async {
    final cb = onAfterMutation;
    if (cb == null) return;
    try {
      await cb();
    } on Object {
      // Never fail an ACKed mutation due to a background pull error.
    }
  }
}
