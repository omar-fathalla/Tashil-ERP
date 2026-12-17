import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';

/// Offline-first immutable expenses service (`expenses/{id}`,
/// `docs/database/tashil-erp.dbml`, `TAS2-40`).
///
/// Architectural guarantees:
/// - Writes the immutable `expenses` row + 1 `sync_outbox` row inside ONE
///   atomic Drift transaction (`DocumentCommitter`).
/// - Enforces `AppModule.expenses` + `AppPermission.expensesCreate`.
/// - `ExpenseSource.drawer` requires an active open shift on `(branchId,
///   deviceId)` and automatically updates `ShiftCashSummary.cashExpenses` and
///   `expectedCash`.
/// - `ExpenseSource.safe` has `shiftId == null` and never touches shift cash.
/// - Voiding creates a new immutable document (`voidOfId`, `amount = -orig`)
///   without ever mutating the original document (`AGENTS.md` Rule #7):
///   - If the original drawer shift is still open on this device, the void
///     posts as `drawer` against that same `shiftId` so drawer cash reconciles.
///   - If the original shift is closed (or on another device) or the original
///     source was `safe`, the void posts as `safe` with `shiftId == null`.
class ExpenseService {
  new(
    this._db, {
    DocumentCommitter? committer,
    DateTime Function()? now,
    Set<String> Function()? enabledModules,
  }) : _committer = committer ?? DocumentCommitter(_db, now: now),
       _enabledModules = enabledModules ?? _defaultEnabledModules;

  static Set<String> _defaultEnabledModules() => AppModule.all;

  static const List<String> _rejectedSyncStatuses = <String>[
    'failed',
    'poison',
  ];

  final AppDatabase _db;
  final DocumentCommitter _committer;
  final Set<String> Function() _enabledModules;

  /// Records a new immutable branch expense (`amount > 0` piastres).
  Future<CommittedExpense> commitExpense({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required String categoryId,
    required int amount,
    required ExpenseSource source,
    String? shiftId,
    String? note,
  }) async {
    _validateScope(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    final cleanCategoryId = categoryId.trim();
    if (!isValidUlid(cleanCategoryId)) {
      throw const ExpenseException(
        'اختر نوع مصروف صالحاً.',
        code: 'invalid_category',
      );
    }
    if (amount <= 0) {
      throw const ExpenseException(
        'مبلغ المصروف يجب أن يكون أكبر من صفر.',
        code: 'invalid_amount',
      );
    }
    final cleanShiftId = _cleanOptional(shiftId);
    if (cleanShiftId != null && !isValidUlid(cleanShiftId)) {
      throw const ExpenseException(
        'معرّف الوردية غير صالح.',
        code: 'invalid_shift',
      );
    }
    if (source == ExpenseSource.safe && cleanShiftId != null) {
      throw const ExpenseException(
        'مصروف الخزنة لا يُربط بوردية درج.',
        code: 'shift_not_allowed_for_safe',
      );
    }
    final cleanNote = _cleanOptional(note);

    final committed = await _db.transaction<CommittedExpense>(() async {
      final actor = await _authorizeCreator(
        memberId: createdBy,
        branchId: branchId,
      );
      final prefix = await _readDevicePrefix();

      final category =
          await (_db.select(_db.expenseCategories)
                ..where(
                  (t) => t.id.equals(cleanCategoryId) & t.deletedAt.isNull(),
                )
                ..limit(1))
              .getSingleOrNull();
      if (category == null || !category.isActive) {
        throw const ExpenseException(
          'نوع المصروف غير موجود أو غير مفعّل.',
          code: 'category_not_found',
        );
      }

      String? resolvedShiftId;
      if (source == ExpenseSource.drawer) {
        resolvedShiftId = await _resolveOpenShiftId(
          explicitShiftId: cleanShiftId,
          branchId: branchId,
          deviceId: deviceId,
        );
      }

      final result = await _committer.commit<CommittedExpense>(
        docType: 'expense',
        collection: 'expenses',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        buildPayload: (env) {
          final expenseNo = _formatExpenseNo('EXP', prefix, env.deviceSeq);
          return <String, Object?>{
            'id': env.id,
            'expenseNo': expenseNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'cashierName': actor.displayName,
            'categoryId': category.id,
            'categoryName': category.name,
            'source': source.code,
            'shiftId': resolvedShiftId,
            'amount': amount,
            'note': cleanNote,
            'voidOfId': null,
          };
        },
        writeDocument: (meta) async {
          final expenseNo = _formatExpenseNo('EXP', prefix, meta.deviceSeq);
          await _db
              .into(_db.expenses)
              .insert(
                ExpensesCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  expenseNo: expenseNo,
                  categoryId: category.id,
                  categoryName: category.name,
                  source: source.code,
                  shiftId: Value(resolvedShiftId),
                  amount: amount,
                  note: Value(cleanNote),
                  voidOfId: const Value(null),
                  cashierName: actor.displayName,
                ),
              );
          return CommittedExpense(
            id: meta.id,
            expenseNo: expenseNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            cashierName: actor.displayName,
            categoryId: category.id,
            categoryName: category.name,
            source: source,
            shiftId: resolvedShiftId,
            amount: amount,
            note: cleanNote,
            syncStatus: 'pending',
          );
        },
      );
      return result.value;
    });

    await _committer.runAfterCommit();
    return committed;
  }

  /// Voids a previously committed expense by creating a new immutable reversal
  /// document with `voidOfId = expenseId` and `amount = -orig.amount`
  /// (`AGENTS.md` Rule #7, `docs/database/tashil-erp.dbml`).
  Future<CommittedExpense> voidExpense({
    required String expenseId,
    required String branchId,
    required String deviceId,
    required String createdBy,
    required String reason,
  }) async {
    _validateScope(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ExpenseException(
        'سبب إلغاء المصروف مطلوب.',
        code: 'reason_required',
      );
    }

    final committed = await _db.transaction<CommittedExpense>(() async {
      final actor = await _authorizeCreator(
        memberId: createdBy,
        branchId: branchId,
      );
      final prefix = await _readDevicePrefix();

      final orig =
          await (_db.select(_db.expenses)
                ..where(
                  (t) =>
                      t.id.equals(expenseId) &
                      t.syncStatus.isNotIn(_rejectedSyncStatuses),
                )
                ..limit(1))
              .getSingleOrNull();
      if (orig == null) {
        throw const ExpenseException(
          'المصروف غير موجود.',
          code: 'expense_not_found',
        );
      }
      if (orig.branchId != branchId) {
        throw const ExpenseException(
          'لا يمكن إلغاء مصروف يخص فرعاً آخر.',
          code: 'branch_mismatch',
        );
      }
      if (orig.voidOfId != null && orig.voidOfId!.trim().isNotEmpty) {
        throw const ExpenseException(
          'لا يمكن إلغاء قيد إلغاء.',
          code: 'cannot_void_reversal',
        );
      }
      if (orig.amount <= 0) {
        throw const ExpenseException(
          'قيمة المصروف الأصلي غير صالحة للإلغاء.',
          code: 'invalid_original_amount',
        );
      }

      final existingVoid =
          await (_db.select(_db.expenses)
                ..where(
                  (t) =>
                      t.voidOfId.equals(expenseId) &
                      t.syncStatus.isNotIn(_rejectedSyncStatuses),
                )
                ..limit(1))
              .getSingleOrNull();
      if (existingVoid != null) {
        throw const ExpenseException(
          'تم إلغاء هذا المصروف مسبقاً.',
          code: 'already_voided',
        );
      }

      // Match server `validateExpenseVoidTarget`: if the original expense was
      // paid from an open drawer shift on THIS device, reverse inside the same
      // open shift so `expectedCash` restores cleanly; otherwise reverse via
      // `safe` (`shiftId = null`) so closed shifts remain immutable.
      var voidSource = ExpenseSource.safe;
      String? voidShiftId;
      if (orig.source == ExpenseSource.drawer.code &&
          orig.shiftId != null &&
          orig.shiftId!.isNotEmpty) {
        final origShiftOpenHere = await _isShiftOpenOnDevice(
          shiftId: orig.shiftId!,
          branchId: branchId,
          deviceId: deviceId,
        );
        if (origShiftOpenHere) {
          voidSource = ExpenseSource.drawer;
          voidShiftId = orig.shiftId;
        }
      }

      final reversalAmount = -orig.amount;

      final result = await _committer.commit<CommittedExpense>(
        docType: 'expense',
        collection: 'expenses',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        buildPayload: (env) {
          final expenseNo = _formatExpenseNo('EXP-V', prefix, env.deviceSeq);
          return <String, Object?>{
            'id': env.id,
            'expenseNo': expenseNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'cashierName': actor.displayName,
            'categoryId': orig.categoryId,
            'categoryName': orig.categoryName,
            'source': voidSource.code,
            'shiftId': voidShiftId,
            'amount': reversalAmount,
            'note': cleanReason,
            'voidOfId': orig.id,
          };
        },
        writeDocument: (meta) async {
          final expenseNo = _formatExpenseNo('EXP-V', prefix, meta.deviceSeq);
          await _db
              .into(_db.expenses)
              .insert(
                ExpensesCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  expenseNo: expenseNo,
                  categoryId: orig.categoryId,
                  categoryName: orig.categoryName,
                  source: voidSource.code,
                  shiftId: Value(voidShiftId),
                  amount: reversalAmount,
                  note: Value(cleanReason),
                  voidOfId: Value(orig.id),
                  cashierName: actor.displayName,
                ),
              );
          return CommittedExpense(
            id: meta.id,
            expenseNo: expenseNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            cashierName: actor.displayName,
            categoryId: orig.categoryId,
            categoryName: orig.categoryName,
            source: voidSource,
            shiftId: voidShiftId,
            amount: reversalAmount,
            note: cleanReason,
            voidOfId: orig.id,
            syncStatus: 'pending',
          );
        },
      );
      return result.value;
    });

    await _committer.runAfterCommit();
    return committed;
  }

  /// Watches all active non-deleted expense categories sorted by name.
  Stream<List<ExpenseCategoryView>> watchActiveCategories() {
    return (_db.select(_db.expenseCategories)
          ..where((t) => t.deletedAt.isNull() & t.isActive.equals(true))
          ..orderBy(<OrderingTerm Function(ExpenseCategories)>[
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch()
        .map(
          (rows) => rows
              .map(
                (r) => ExpenseCategoryView(
                  id: r.id,
                  name: r.name,
                  isActive: r.isActive,
                  revision: r.revision,
                  updatedAtMs: r.updatedAt,
                ),
              )
              .toList(growable: false),
        );
  }

  /// Watches recent branch expenses (excluding rejected/poison sync statuses).
  Stream<List<CommittedExpense>> watchExpenses({
    required String branchId,
    int limit = 50,
  }) {
    return (_db.select(_db.expenses)
          ..where(
            (t) =>
                t.branchId.equals(branchId) &
                t.syncStatus.isNotIn(_rejectedSyncStatuses),
          )
          ..orderBy(<OrderingTerm Function(Expenses)>[
            (t) => OrderingTerm.desc(t.deviceTime),
            (t) => OrderingTerm.desc(t.deviceSeq),
          ])
          ..limit(limit))
        .watch()
        .map((rows) => rows.map(_mapExpense).toList(growable: false));
  }

  /// Watches the set of original expense ULIDs that already have an active
  /// void reversal in [branchId].
  Stream<Set<String>> watchVoidedExpenseIds(String branchId) {
    return (_db.select(_db.expenses)..where(
          (t) =>
              t.branchId.equals(branchId) &
              t.voidOfId.isNotNull() &
              t.syncStatus.isNotIn(_rejectedSyncStatuses),
        ))
        .watch()
        .map(
          (rows) => rows
              .map((r) => r.voidOfId)
              .whereType<String>()
              .where((id) => id.isNotEmpty)
              .toSet(),
        );
  }

  CommittedExpense _mapExpense(ExpenseRow r) {
    return CommittedExpense(
      id: r.id,
      expenseNo: r.expenseNo,
      branchId: r.branchId,
      deviceId: r.deviceId,
      deviceSeq: r.deviceSeq,
      deviceTimeMs: r.deviceTime,
      businessDay: r.businessDay,
      createdBy: r.createdBy,
      cashierName: r.cashierName,
      categoryId: r.categoryId,
      categoryName: r.categoryName,
      source: ExpenseSource.fromCode(r.source),
      shiftId: r.shiftId,
      amount: r.amount,
      note: r.note,
      voidOfId: r.voidOfId,
      syncStatus: r.syncStatus,
    );
  }

  Future<MemberRow> _authorizeCreator({
    required String memberId,
    required String branchId,
  }) async {
    if (!_enabledModules().contains(AppModule.expenses)) {
      throw const ExpenseException(
        'وحدة المصروفات غير مفعّلة لهذه الشركة.',
        code: 'module_disabled',
      );
    }
    final member = await (_db.select(
      _db.members,
    )..where((t) => t.id.equals(memberId))).getSingleOrNull();
    if (member == null ||
        member.deletedAt != null ||
        member.status != 'active') {
      throw const ExpenseException(
        'حساب المستخدم غير نشط أو غير موجود.',
        code: 'actor_inactive',
      );
    }
    final branchIds = _decodeStringList(member.branchIdsJson);
    if (branchIds.isNotEmpty && !branchIds.contains(branchId)) {
      throw const ExpenseException(
        'لا تملك صلاحية تسجيل مصروفات في هذا الفرع.',
        code: 'branch_forbidden',
      );
    }
    if (member.roleId == SystemRoleId.owner) {
      return member;
    }
    final role = await (_db.select(
      _db.roles,
    )..where((t) => t.id.equals(member.roleId))).getSingleOrNull();
    if (role == null || role.deletedAt != null) {
      throw const ExpenseException(
        'لا تملك صلاحية تسجيل المصروفات.',
        code: 'permission_denied',
      );
    }
    final perms = _decodeStringList(role.permissionsJson).toSet();
    if (!perms.contains(AppPermission.expensesCreate)) {
      throw const ExpenseException(
        'لا تملك صلاحية تسجيل المصروفات.',
        code: 'permission_denied',
      );
    }
    return member;
  }

  Future<String> _resolveOpenShiftId({
    required String? explicitShiftId,
    required String branchId,
    required String deviceId,
  }) async {
    if (explicitShiftId != null) {
      final ok = await _isShiftOpenOnDevice(
        shiftId: explicitShiftId,
        branchId: branchId,
        deviceId: deviceId,
      );
      if (!ok) {
        throw const ExpenseException(
          'الوردية المحددة غير مفتوحة على هذا الجهاز.',
          code: 'shift_not_open',
        );
      }
      return explicitShiftId;
    }

    final query =
        _db.select(_db.shifts).join(<Join<HasResultSet, Object?>>[
            leftOuterJoin(
              _db.shiftCloses,
              _db.shiftCloses.shiftId.equalsExp(_db.shifts.id) &
                  _db.shiftCloses.syncStatus.isNotIn(_rejectedSyncStatuses),
            ),
          ])
          ..where(
            _db.shifts.branchId.equals(branchId) &
                _db.shifts.deviceId.equals(deviceId) &
                _db.shifts.syncStatus.isNotIn(_rejectedSyncStatuses) &
                _db.shiftCloses.id.isNull(),
          )
          ..orderBy(<OrderingTerm>[OrderingTerm.desc(_db.shifts.deviceTime)])
          ..limit(1);
    final rows = await query.get();
    if (rows.isEmpty) {
      throw const ExpenseException(
        'افتح وردية أولاً لتسجيل مصروف من درج الكاش، أو اختر الخزنة.',
        code: 'no_open_shift',
      );
    }
    return rows.first.readTable(_db.shifts).id;
  }

  Future<bool> _isShiftOpenOnDevice({
    required String shiftId,
    required String branchId,
    required String deviceId,
  }) async {
    final shift =
        await (_db.select(_db.shifts)
              ..where(
                (t) =>
                    t.id.equals(shiftId) &
                    t.branchId.equals(branchId) &
                    t.deviceId.equals(deviceId) &
                    t.syncStatus.isNotIn(_rejectedSyncStatuses),
              )
              ..limit(1))
            .getSingleOrNull();
    if (shift == null) return false;
    final close =
        await (_db.select(_db.shiftCloses)
              ..where(
                (t) =>
                    t.shiftId.equals(shiftId) &
                    t.syncStatus.isNotIn(_rejectedSyncStatuses),
              )
              ..limit(1))
            .getSingleOrNull();
    return close == null;
  }

  Future<String> _readDevicePrefix() async {
    final row =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.invoicePrefix)))
            .getSingleOrNull();
    final raw = row?.value.trim();
    if (raw == null || raw.isEmpty) return 'POS';
    return raw;
  }

  static String _formatExpenseNo(String tag, String prefix, int seq) =>
      '$tag-$prefix-${seq.toString().padLeft(6, '0')}';

  static String? _cleanOptional(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  static List<String> _decodeStringList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toList(growable: false);
      }
    } on Object {
      // Ignore malformed JSON.
    }
    return const <String>[];
  }

  static void _validateScope({
    required String branchId,
    required String deviceId,
    required String createdBy,
  }) {
    if (!isValidUlid(branchId)) {
      throw const ExpenseException(
        'معرّف الفرع غير صالح.',
        code: 'invalid_branch',
      );
    }
    if (!isValidUlid(deviceId)) {
      throw const ExpenseException(
        'معرّف الجهاز غير صالح.',
        code: 'invalid_device',
      );
    }
    if (!isValidUlid(createdBy)) {
      throw const ExpenseException(
        'معرّف المستخدم غير صالح.',
        code: 'invalid_actor',
      );
    }
  }
}
