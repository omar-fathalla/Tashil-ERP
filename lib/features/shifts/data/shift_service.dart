import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/manager_approval_proof.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';

/// Offline-first POS cash-drawer & shift coordinator (`TAS2-35`,
/// `core-schema §1.7`, `tashil-erp.dbml`, `docs/plan/steps/11-pos-shifts.md`).
///
/// Guarantees:
/// - Opening a shift commits `shifts/{shiftId}` + 1 `sync_outbox` row in ONE
///   Drift transaction; enforces `shifts.open_close`, at most one open shift
///   per device, and `companies.max_offline_hours` since `last_pull_at`.
/// - Closing a shift commits a separate immutable `shiftCloses/{shiftId}`
///   document (`explicitDocId: shiftId`) + 1 `sync_outbox` row in ONE Drift
///   transaction; computes `expectedCash` strictly from linked `sales` and
///   `sale_returns` documents (never mutating `shifts/{shiftId}`).
/// - Closing works 100% offline (`syncStatus = 'pending'`).
class ShiftService {
  new(
    this._db, {
    DocumentCommitter? committer,
    DateTime Function()? now,
    Set<String> Function()? enabledModules,
    UlidFactory? ulidFactory,
  }) : _now = now ?? DateTime.now,
       _committer = committer ?? DocumentCommitter(_db, now: now),
       _enabledModules = enabledModules ?? _defaultEnabledModules,
       _ulidFactory = ulidFactory ?? UlidFactory();

  static Set<String> _defaultEnabledModules() => AppModule.all;

  static const List<String> _rejectedSyncStatuses = <String>[
    'failed',
    'poison',
  ];

  final AppDatabase _db;
  final DocumentCommitter _committer;
  final DateTime Function() _now;
  final Set<String> Function() _enabledModules;
  final UlidFactory _ulidFactory;

  /// Opens a new cash-drawer shift on [deviceId] in [branchId] with integer
  /// [openingCash] piastres (`shifts/{id}`, `TAS2-35`).
  Future<ShiftView> openShift({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required int openingCash,
    String? notes,
  }) async {
    _validateScope(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (openingCash < 0) {
      throw const ShiftException(
        'الرصيد الافتتاحي لا يمكن أن يكون سالباً.',
        code: 'invalid_opening_cash',
      );
    }
    final cleanNotes = _cleanOptional(notes);

    final shift = await _db.transaction<ShiftView>(() async {
      final actor = await _authorizeOpenClose(
        memberId: createdBy,
        branchId: branchId,
      );

      // 1) Block opening a second shift while one is already open on device.
      final existingOpen = await _findOpenShiftRow(
        branchId: branchId,
        deviceId: deviceId,
      );
      if (existingOpen != null) {
        throw const ShiftException(
          'توجد وردية مفتوحة بالفعل على هذا الجهاز. أقفلها أولاً.',
          code: 'shift_already_open',
        );
      }

      // 2) Enforce `companies.max_offline_hours` since `last_pull_at`
      //    (`tashil-erp.dbml:240`, `docs/plan/steps/11-pos-shifts.md`).
      await _checkMaxOfflineHours();

      final committed = await _committer.commit<ShiftView>(
        docType: 'shift',
        collection: 'shifts',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'cashierName': actor.displayName,
          'openingCash': openingCash,
          'notes': cleanNotes,
        },
        writeDocument: (meta) async {
          await _db
              .into(_db.shifts)
              .insert(
                ShiftsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  cashierName: actor.displayName,
                  openingCash: openingCash,
                  notes: Value(cleanNotes),
                ),
              );
          return ShiftView(
            id: meta.id,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            openedBy: meta.createdBy,
            cashierName: actor.displayName,
            openedAtMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            openingCash: openingCash,
            openSyncStatus: 'pending',
            openNotes: cleanNotes,
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return shift;
  }

  /// Closes an open shift [shiftId] with actual [countedCash] piastres (and
  /// optional Egyptian banknote [denominations] breakdown), committing an
  /// immutable `shiftCloses/{shiftId}` document atomically (`TAS2-35`).
  ///
  /// Works completely offline (`syncStatus = 'pending'`).
  Future<ShiftView> closeShift({
    required String shiftId,
    required String branchId,
    required String deviceId,
    required String createdBy,
    required int countedCash,
    Map<int, int>? denominations,
    String? notes,
  }) async {
    _validateScope(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (!isValidUlid(shiftId)) {
      throw const ShiftException(
        'معرّف الوردية غير صالح.',
        code: 'invalid_shift',
      );
    }
    if (countedCash < 0) {
      throw const ShiftException(
        'النقدية الفعلية لا يمكن أن تكون سالبة.',
        code: 'invalid_counted_cash',
      );
    }

    final normalizedDenoms = normalizeDenominationsPayload(denominations);
    if (denominations != null) {
      for (final entry in denominations.entries) {
        if (entry.key <= 0 || entry.value < 0) {
          throw const ShiftException(
            'قيم فئات العد النقدي غير صالحة.',
            code: 'invalid_denominations',
          );
        }
      }
      if (normalizedDenoms != null) {
        final denomTotal = computeDenominationTotalPiastres(denominations);
        if (denomTotal != countedCash) {
          throw const ShiftException(
            'مجموع الفئات النقدية لا يطابق النقدية الفعلية المدخلة.',
            code: 'denominations_total_mismatch',
          );
        }
      }
    }
    final cleanNotes = _cleanOptional(notes);

    final closed = await _db.transaction<ShiftView>(() async {
      await _authorizeOpenClose(memberId: createdBy, branchId: branchId);

      final shiftRow = await (_db.select(
        _db.shifts,
      )..where((t) => t.id.equals(shiftId))).getSingleOrNull();
      if (shiftRow == null ||
          shiftRow.branchId != branchId ||
          shiftRow.deviceId != deviceId) {
        throw const ShiftException(
          'الوردية غير موجودة على هذا الجهاز.',
          code: 'shift_not_found',
        );
      }
      if (_rejectedSyncStatuses.contains(shiftRow.syncStatus)) {
        throw const ShiftException(
          'لا يمكن إغلاق وردية مرفوضة من الخادم.',
          code: 'shift_sync_failed',
        );
      }

      final existingClose = await _activeCloseForShift(shiftId);
      if (existingClose != null) {
        throw const ShiftException(
          'تم إغلاق هذه الوردية بالفعل.',
          code: 'shift_already_closed',
        );
      }

      final summary = await _computeCashSummary(shiftRow);
      final expectedCash = summary.expectedCash;
      final difference = countedCash - expectedCash;
      final denomJson = encodeDenominationsJson(denominations);

      final committed = await _committer.commit<ShiftView>(
        docType: 'shift_close',
        collection: 'shiftCloses',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        explicitDocId: shiftId,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'shiftId': shiftId,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'openingCash': summary.openingCash,
          'cashSalesNet': summary.cashSalesNet,
          'cashRefunds': summary.cashRefunds,
          'cashIn': summary.cashIn,
          'cashOut': summary.cashOut,
          'cashVoucherReceipts': summary.cashVoucherReceipts,
          'cashVoucherPayments': summary.cashVoucherPayments,
          'cashExpenses': summary.cashExpenses,
          'expectedCash': expectedCash,
          'countedCash': countedCash,
          'difference': difference,
          'denominations': normalizedDenoms,
          'notes': cleanNotes,
        },
        writeDocument: (meta) async {
          await _db
              .into(_db.shiftCloses)
              .insert(
                ShiftClosesCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  shiftId: shiftId,
                  openingCash: summary.openingCash,
                  cashSalesNet: Value(summary.cashSalesNet),
                  cashRefunds: Value(summary.cashRefunds),
                  cashIn: Value(summary.cashIn),
                  cashOut: Value(summary.cashOut),
                  cashExpenses: Value(summary.cashExpenses),
                  expectedCash: expectedCash,
                  countedCash: countedCash,
                  difference: difference,
                  denominationsJson: Value(denomJson),
                  notes: Value(cleanNotes),
                ),
              );

          return _mapShift(
            shiftRow,
            ShiftCloseRow(
              id: meta.id,
              branchId: meta.branchId,
              deviceId: meta.deviceId,
              deviceSeq: meta.deviceSeq,
              deviceTime: meta.deviceTimeMs,
              businessDay: meta.businessDay,
              createdBy: meta.createdBy,
              payloadHash: meta.payloadHash,
              syncStatus: 'pending',
              shiftId: shiftId,
              openingCash: summary.openingCash,
              cashSalesNet: summary.cashSalesNet,
              cashRefunds: summary.cashRefunds,
              cashIn: summary.cashIn,
              cashOut: summary.cashOut,
              cashExpenses: summary.cashExpenses,
              expectedCash: expectedCash,
              countedCash: countedCash,
              difference: difference,
              denominationsJson: denomJson,
              notes: cleanNotes,
            ),
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return closed;
  }

  /// Records an immutable manual cash-drawer deposit (`cash_in`) or withdrawal
  /// (`cash_out`) during an open [shiftId] (`cashMovements/{id}`, `TAS2-44`).
  ///
  /// Enforces atomically inside ONE Drift transaction:
  /// - `amount > 0` and non-empty [reason].
  /// - `shifts.cash_in` (for deposits) or `shifts.cash_out` (for withdrawals)
  ///   directly on [createdBy], OR a verified short-lived [managerApproval]
  ///   issued after on-device Manager PIN check against the approver's stored
  ///   `pinHash`.
  /// - Target [shiftId] exists on `(branchId, deviceId)` and is still OPEN
  ///   (never closed).
  /// - Writes `sensitive_audit_logs/{auditLogId}` (`collection='auditLogs'`,
  ///   `entityType='cash_movement'`, `entityId=movementId`) and
  ///   `cash_movements/{movementId}` (`collection='cashMovements'` carrying
  ///   the bound HMAC `approvalProof`) together so a failed save can NEVER
  ///   leave a phantom audit row.
  Future<CashMovementView> recordCashMovement({
    required String shiftId,
    required String branchId,
    required String deviceId,
    required String createdBy,
    required CashMovementType type,
    required int amount,
    required String reason,
    String? approvedBy,
    ManagerPinVerification? managerApproval,
    String? actionLabelAr,
  }) async {
    _validateScope(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (!isValidUlid(shiftId)) {
      throw const ShiftException(
        'معرّف الوردية غير صالح.',
        code: 'invalid_shift',
      );
    }
    if (amount <= 0) {
      throw const ShiftException(
        'المبلغ يجب أن يكون أكبر من صفر.',
        code: 'invalid_amount',
      );
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ShiftException('السبب مطلوب.', code: 'empty_reason');
    }
    final cleanApprovedBy =
        _cleanOptional(approvedBy) ??
        _cleanOptional(managerApproval?.approverMemberId);
    if (cleanApprovedBy != null && !isValidUlid(cleanApprovedBy)) {
      throw const ShiftException(
        'معرّف المدير الموافق غير صالح.',
        code: 'invalid_approver',
      );
    }
    if (managerApproval != null &&
        cleanApprovedBy != null &&
        managerApproval.approverMemberId != cleanApprovedBy) {
      throw const ShiftException(
        'إثبات موافقة المدير لا يطابق المدير المحدد.',
        code: 'approval_proof_approver_mismatch',
      );
    }

    final requiredPerm = type == CashMovementType.cashIn
        ? AppPermission.shiftsCashIn
        : AppPermission.shiftsCashOut;
    final action = type == CashMovementType.cashOut
        ? 'shift.cash_out'
        : 'shift.cash_in';

    final movement = await _db.transaction<CashMovementView>(() async {
      final nowUtc = _now().toUtc();
      final nowMs = nowUtc.millisecondsSinceEpoch;

      final auth = await _authorizeMovementPermission(
        actorId: createdBy,
        approverId: cleanApprovedBy,
        managerApproval: managerApproval,
        branchId: branchId,
        permission: requiredPerm,
        nowMs: nowMs,
      );

      final shiftRow = await (_db.select(
        _db.shifts,
      )..where((t) => t.id.equals(shiftId))).getSingleOrNull();
      if (shiftRow == null ||
          shiftRow.branchId != branchId ||
          shiftRow.deviceId != deviceId ||
          _rejectedSyncStatuses.contains(shiftRow.syncStatus)) {
        throw const ShiftException(
          'الوردية غير موجودة على هذا الجهاز.',
          code: 'shift_not_found',
        );
      }

      final existingClose = await _activeCloseForShift(shiftId);
      if (existingClose != null) {
        throw const ShiftException(
          'لا يمكن تسجيل حركة درج على وردية مغلقة.',
          code: 'shift_closed',
        );
      }

      final auditLogId = _ulidFactory.next(nowMs);
      final movementId = _ulidFactory.next(nowMs);

      final ManagerApprovalProof? approvalProof;
      if (auth.approver != null && auth.verification != null) {
        approvalProof = buildCashMovementApprovalProof(
          verification: auth.verification!,
          branchId: branchId,
          deviceId: deviceId,
          shiftId: shiftId,
          movementId: movementId,
          typeCode: type.code,
          amount: amount,
          actorId: auth.actor.id,
          auditLogId: auditLogId,
        );
      } else {
        approvalProof = null;
      }

      final auditDetails = <String, Object?>{
        'shiftId': shiftId,
        'type': type.code,
        'amount': amount,
        'reason': cleanReason,
        'actionLabelAr': ?actionLabelAr,
      };

      // 1) Commit auditLogs/{auditLogId} FIRST inside this transaction so its
      //    outbox seq precedes cashMovements/{movementId} and rolls back
      //    atomically if the movement write fails (`TAS2-44`).
      await _committer.commit<void>(
        docType: 'audit_log',
        collection: 'auditLogs',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: auth.actor.id,
        explicitDocId: auditLogId,
        explicitDeviceTime: nowUtc,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeUtc,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'action': action,
          'permission': requiredPerm,
          'actorMemberId': auth.actor.id,
          'actorName': auth.actor.displayName,
          'approvedByMemberId': auth.approver?.id,
          'approvedByName': auth.approver?.displayName,
          'entityType': 'cash_movement',
          'entityId': movementId,
          'details': auditDetails,
          'hashVersion': hashVersion,
        },
        writeDocument: (meta) async {
          await _db
              .into(_db.sensitiveAuditLogs)
              .insert(
                SensitiveAuditLogsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  action: action,
                  permission: requiredPerm,
                  actorMemberId: auth.actor.id,
                  actorName: auth.actor.displayName,
                  approvedByMemberId: Value(auth.approver?.id),
                  approvedByName: Value(auth.approver?.displayName),
                  entityType: const Value('cash_movement'),
                  entityId: Value(movementId),
                  detailsJson: Value(jsonEncode(auditDetails)),
                ),
              );
        },
      );

      // 2) Commit cashMovements/{movementId} in the SAME transaction, carrying
      //    `auditLogId` and cryptographic `approvalProof` when overridden.
      final committed = await _committer.commit<CashMovementView>(
        docType: 'cash_movement',
        collection: 'cashMovements',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: auth.actor.id,
        explicitDocId: movementId,
        explicitDeviceTime: nowUtc,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'shiftId': shiftId,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'type': type.code,
          'amount': amount,
          'reason': cleanReason,
          'approvedBy': auth.approver?.id,
          'auditLogId': auditLogId,
          if (approvalProof != null) 'approvalProof': approvalProof.toJson(),
        },
        writeDocument: (meta) async {
          await _db
              .into(_db.cashMovements)
              .insert(
                CashMovementsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  shiftId: shiftId,
                  type: type.code,
                  amount: amount,
                  reason: cleanReason,
                  approvedBy: Value(auth.approver?.id),
                ),
              );
          return CashMovementView(
            id: meta.id,
            shiftId: shiftId,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            type: type,
            amount: amount,
            reason: cleanReason,
            createdBy: meta.createdBy,
            approvedBy: auth.approver?.id,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            syncStatus: 'pending',
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return movement;
  }

  /// Returns all active (non-`failed`, non-`poison`) manual drawer movements
  /// for [shiftId], newest first (`TAS2-44`).
  Future<List<CashMovementView>> getCashMovementsForShift(
    String shiftId,
  ) async {
    final rows =
        await (_db.select(_db.cashMovements)
              ..where(
                (t) =>
                    t.shiftId.equals(shiftId) &
                    t.syncStatus.isNotIn(_rejectedSyncStatuses),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.deviceTime)]))
            .get();
    return List<CashMovementView>.unmodifiable([
      for (final row in rows) _mapCashMovement(row),
    ]);
  }

  /// Watches active manual drawer movements for [shiftId], newest first
  /// (`TAS2-44`).
  Stream<List<CashMovementView>> watchCashMovementsForShift(String shiftId) {
    final query = _db.select(_db.cashMovements)
      ..where(
        (t) =>
            t.shiftId.equals(shiftId) &
            t.syncStatus.isNotIn(_rejectedSyncStatuses),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.deviceTime)]);
    return query.watch().map(
      (rows) => List<CashMovementView>.unmodifiable([
        for (final row in rows) _mapCashMovement(row),
      ]),
    );
  }

  /// Returns the currently open shift on [deviceId] in [branchId], or `null`.
  Future<ShiftView?> getActiveShift({
    required String branchId,
    required String deviceId,
  }) async {
    final row = await _findOpenShiftRow(branchId: branchId, deviceId: deviceId);
    if (row == null) return null;
    return _mapShift(row, null);
  }

  /// Watches the currently open shift on [deviceId] in [branchId] (reacting to
  /// both `shifts` and `shift_closes` changes).
  Stream<ShiftView?> watchActiveShift({
    required String branchId,
    required String deviceId,
  }) {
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

    return query.watch().map((rows) {
      if (rows.isEmpty) return null;
      return _mapShift(rows.first.readTable(_db.shifts), null);
    });
  }

  /// Watches recent shifts (open and closed) for [branchId], newest first.
  Stream<List<ShiftView>> watchShifts({
    required String branchId,
    int limit = 50,
  }) {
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
                _db.shifts.syncStatus.isNotIn(_rejectedSyncStatuses),
          )
          ..orderBy(<OrderingTerm>[OrderingTerm.desc(_db.shifts.deviceTime)])
          ..limit(limit);

    return query.watch().map(
      (rows) => List<ShiftView>.unmodifiable([
        for (final r in rows)
          _mapShift(
            r.readTable(_db.shifts),
            r.readTableOrNull(_db.shiftCloses),
          ),
      ]),
    );
  }

  /// Returns a single shift (open or closed) by [shiftId], or `null` if not
  /// found (`TAS2-45`).
  Future<ShiftView?> getShiftById(String shiftId) async {
    final openRow =
        await (_db.select(_db.shifts)..where(
              (t) =>
                  t.id.equals(shiftId) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .getSingleOrNull();
    if (openRow == null) return null;
    final closeRow = await _activeCloseForShift(shiftId);
    return _mapShift(openRow, closeRow);
  }

  /// Computes a complete immutable [ShiftZReportData] for [shiftId]
  /// (`TAS2-45`), aggregating sales by payment method, returns, discounts,
  /// expenses, manual cash-drawer movements, and expected/counted/variance
  /// figures from Drift.
  Future<ShiftZReportData> buildZReportData(
    String shiftId, {
    required String storeName,
    String? storeSubtitle,
    bool isCopy = false,
  }) async {
    final shift = await getShiftById(shiftId);
    if (shift == null) {
      throw const ShiftException(
        'الوردية غير موجودة.',
        code: 'shift_not_found',
      );
    }
    final summary = await getShiftCashSummary(shiftId);
    final movements = await getCashMovementsForShift(shiftId);

    String? closedByName;
    if (shift.closedBy != null) {
      final closer = await (_db.select(
        _db.members,
      )..where((t) => t.id.equals(shift.closedBy!))).getSingleOrNull();
      final name = closer?.displayName.trim();
      if (name != null && name.isNotEmpty) {
        closedByName = name;
      }
    }

    // Preserve any expenses recorded on the immutable shiftClose snapshot.
    final effectiveSummary = ShiftCashSummary(
      openingCash: shift.openingCash,
      cashSalesNet: summary.cashSalesNet,
      cardSales: summary.cardSales,
      walletSales: summary.walletSales,
      creditSales: summary.creditSales,
      discountsTotal: summary.discountsTotal,
      taxTotal: summary.taxTotal,
      cashRefunds: summary.cashRefunds,
      cardRefunds: summary.cardRefunds,
      walletRefunds: summary.walletRefunds,
      creditRefunds: summary.creditRefunds,
      cashIn: summary.cashIn,
      cashOut: summary.cashOut,
      cashVoucherReceipts: summary.cashVoucherReceipts,
      cashVoucherPayments: summary.cashVoucherPayments,
      cashExpenses: shift.isClosed ? shift.cashExpenses : summary.cashExpenses,
      salesCount: summary.salesCount,
      returnsCount: summary.returnsCount,
      voidsCount: summary.voidsCount,
      partialReturnsCount: summary.partialReturnsCount,
      cashInCount: summary.cashInCount,
      cashOutCount: summary.cashOutCount,
      voucherReceiptsCount: summary.voucherReceiptsCount,
      voucherPaymentsCount: summary.voucherPaymentsCount,
    );

    return ShiftZReportData(
      shift: shift,
      summary: effectiveSummary,
      storeName: storeName,
      storeSubtitle: storeSubtitle,
      closedByName: closedByName,
      movements: movements,
      isCopy: isCopy,
    );
  }

  /// Computes the current [ShiftCashSummary] for [shiftId] from immutable
  /// `sales`, `sale_returns`, and `cash_movements` rows linked to [shiftId].
  Future<ShiftCashSummary> getShiftCashSummary(String shiftId) async {
    final shiftRow = await (_db.select(
      _db.shifts,
    )..where((t) => t.id.equals(shiftId))).getSingleOrNull();
    if (shiftRow == null) {
      throw const ShiftException(
        'الوردية غير موجودة.',
        code: 'shift_not_found',
      );
    }
    return await _computeCashSummary(shiftRow);
  }

  /// Watches live [ShiftCashSummary] for [shiftId], recomputing whenever
  /// `sales`, `sale_returns`, `cash_movements`, `vouchers`, or `expenses`
  /// linked to [shiftId] change.
  Stream<ShiftCashSummary> watchShiftCashSummary(String shiftId) {
    return _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM ( '
          'SELECT id FROM sales WHERE shift_id = ? '
          'UNION ALL '
          'SELECT id FROM sale_returns WHERE shift_id = ? '
          'UNION ALL '
          'SELECT id FROM cash_movements WHERE shift_id = ? '
          'UNION ALL '
          'SELECT id FROM vouchers WHERE shift_id = ? '
          'UNION ALL '
          'SELECT id FROM expenses WHERE shift_id = ? '
          ')',
          variables: <Variable<Object>>[
            Variable.withString(shiftId),
            Variable.withString(shiftId),
            Variable.withString(shiftId),
            Variable.withString(shiftId),
            Variable.withString(shiftId),
          ],
          readsFrom: <TableInfo<Table, Object?>>{
            _db.shifts,
            _db.sales,
            _db.saleReturns,
            _db.cashMovements,
            _db.vouchers,
            _db.expenses,
          },
        )
        .watch()
        .asyncMap((_) => getShiftCashSummary(shiftId));
  }

  Future<ShiftCashSummary> _computeCashSummary(ShiftRow shiftRow) async {
    final saleRows =
        await (_db.select(_db.sales)..where(
              (t) =>
                  t.shiftId.equals(shiftRow.id) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();
    final returnRows =
        await (_db.select(_db.saleReturns)..where(
              (t) =>
                  t.shiftId.equals(shiftRow.id) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();
    final movementRows =
        await (_db.select(_db.cashMovements)..where(
              (t) =>
                  t.shiftId.equals(shiftRow.id) &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();
    final voucherRows =
        await (_db.select(_db.vouchers)..where(
              (t) =>
                  t.shiftId.equals(shiftRow.id) &
                  t.method.equals('cash') &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();
    final expenseRows =
        await (_db.select(_db.expenses)..where(
              (t) =>
                  t.shiftId.equals(shiftRow.id) &
                  t.source.equals('drawer') &
                  t.syncStatus.isNotIn(_rejectedSyncStatuses),
            ))
            .get();

    var cashSalesNet = 0;
    var cardSales = 0;
    var walletSales = 0;
    var creditSales = 0;
    var discountsTotal = 0;
    var salesTaxTotal = 0;

    for (final s in saleRows) {
      discountsTotal += s.discount;
      salesTaxTotal += s.tax;
      var remainingChange = s.changeDue;
      final payments = _decodePayments(s.paymentsJson);
      for (final p in payments) {
        var net = p.amount;
        if (p.method == SalePaymentMethod.cash && remainingChange > 0) {
          final deduction = net < remainingChange ? net : remainingChange;
          net -= deduction;
          remainingChange -= deduction;
        }
        if (net <= 0) continue;
        switch (p.method) {
          case SalePaymentMethod.cash:
            cashSalesNet += net;
          case SalePaymentMethod.card:
            cardSales += net;
          case SalePaymentMethod.wallet:
            walletSales += net;
          case SalePaymentMethod.credit:
            creditSales += net;
        }
      }
    }

    var cashRefunds = 0;
    var cardRefunds = 0;
    var walletRefunds = 0;
    var creditRefunds = 0;
    var returnsTaxTotal = 0;
    var voidsCount = 0;
    var partialReturnsCount = 0;

    for (final r in returnRows) {
      returnsTaxTotal += r.tax;
      if (r.kind == 'void') {
        voidsCount++;
      } else {
        partialReturnsCount++;
      }
      final refunds = _decodeRefunds(r.refundsJson, r.refundMethod, r.total);
      for (final ref in refunds) {
        if (ref.amount <= 0) continue;
        switch (ref.method) {
          case SalePaymentMethod.cash:
            cashRefunds += ref.amount;
          case SalePaymentMethod.card:
            cardRefunds += ref.amount;
          case SalePaymentMethod.wallet:
            walletRefunds += ref.amount;
          case SalePaymentMethod.credit:
            creditRefunds += ref.amount;
        }
      }
    }

    var cashIn = 0;
    var cashOut = 0;
    var cashInCount = 0;
    var cashOutCount = 0;
    for (final m in movementRows) {
      if (m.amount <= 0) continue;
      if (m.type == CashMovementType.cashOut.code) {
        cashOut += m.amount;
        cashOutCount++;
      } else if (m.type == CashMovementType.cashIn.code) {
        cashIn += m.amount;
        cashInCount++;
      }
    }

    var cashVoucherReceipts = 0;
    var cashVoucherPayments = 0;
    var voucherReceiptsCount = 0;
    var voucherPaymentsCount = 0;
    for (final v in voucherRows) {
      if (v.amount <= 0) continue;
      final isVoid = v.voidOfId != null && v.voidOfId!.trim().isNotEmpty;
      if (v.kind == 'receipt') {
        if (isVoid) {
          cashVoucherPayments += v.amount;
        } else {
          cashVoucherReceipts += v.amount;
          voucherReceiptsCount++;
        }
      } else if (v.kind == 'payment') {
        if (isVoid) {
          cashVoucherReceipts += v.amount;
        } else {
          cashVoucherPayments += v.amount;
          voucherPaymentsCount++;
        }
      }
    }

    var cashExpensesRaw = 0;
    for (final e in expenseRows) {
      cashExpensesRaw += e.amount;
    }
    final cashExpenses = cashExpensesRaw > 0 ? cashExpensesRaw : 0;

    return ShiftCashSummary(
      openingCash: shiftRow.openingCash,
      cashSalesNet: cashSalesNet,
      cardSales: cardSales,
      walletSales: walletSales,
      creditSales: creditSales,
      discountsTotal: discountsTotal,
      taxTotal: salesTaxTotal - returnsTaxTotal,
      cashRefunds: cashRefunds,
      cardRefunds: cardRefunds,
      walletRefunds: walletRefunds,
      creditRefunds: creditRefunds,
      cashIn: cashIn,
      cashOut: cashOut,
      cashVoucherReceipts: cashVoucherReceipts,
      cashVoucherPayments: cashVoucherPayments,
      cashExpenses: cashExpenses,
      salesCount: saleRows.length,
      returnsCount: returnRows.length,
      voidsCount: voidsCount,
      partialReturnsCount: partialReturnsCount,
      cashInCount: cashInCount,
      cashOutCount: cashOutCount,
      voucherReceiptsCount: voucherReceiptsCount,
      voucherPaymentsCount: voucherPaymentsCount,
    );
  }

  Future<ShiftRow?> _findOpenShiftRow({
    required String branchId,
    required String deviceId,
  }) async {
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
    if (rows.isEmpty) return null;
    final shift = rows.first.readTable(_db.shifts);
    return shift;
  }

  Future<ShiftCloseRow?> _activeCloseForShift(String shiftId) {
    return (_db.select(_db.shiftCloses)
          ..where(
            (t) =>
                t.shiftId.equals(shiftId) &
                t.syncStatus.isNotIn(_rejectedSyncStatuses),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  Future<void> _checkMaxOfflineHours() async {
    final pullRow = await (_db.select(
      _db.syncState,
    )..where((t) => t.key.equals(SyncStateKeys.lastPullAt))).getSingleOrNull();
    final lastPullMs = int.tryParse(pullRow?.value.trim() ?? '');
    if (lastPullMs == null || lastPullMs <= 0) return;

    final companyRow = await (_db.select(
      _db.company,
    )..limit(1)).getSingleOrNull();
    final maxHours = companyRow?.maxOfflineHours ?? 24;
    if (maxHours <= 0) return;

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final elapsedMs = nowMs - lastPullMs;
    if (elapsedMs > maxHours * 3600 * 1000) {
      throw ShiftException(
        'مضى أكثر من $maxHours ساعة بدون مزامنة. يرجى الاتصال بالإنترنت '
        'وإجراء المزامنة قبل فتح وردية جديدة.',
        code: 'offline_sync_required',
      );
    }
  }

  Future<MemberRow> _authorizeOpenClose({
    required String memberId,
    required String branchId,
  }) async {
    final modules = _enabledModules();
    if (!modules.contains(AppModule.cashShifts)) {
      throw const ShiftException(
        'وحدة الخزنة والورديات غير مفعّلة لهذه الشركة.',
        code: 'module_disabled',
      );
    }

    final member = await (_db.select(
      _db.members,
    )..where((t) => t.id.equals(memberId))).getSingleOrNull();
    if (member == null ||
        member.deletedAt != null ||
        member.status != 'active') {
      throw const ShiftException(
        'حساب المستخدم غير نشط أو غير موجود.',
        code: 'actor_inactive',
      );
    }

    final branchIds = _decodeStringList(member.branchIdsJson);
    if (branchIds.isNotEmpty && !branchIds.contains(branchId)) {
      throw const ShiftException(
        'لا تملك صلاحية الوصول إلى هذا الفرع.',
        code: 'actor_branch_forbidden',
      );
    }

    if (member.roleId.trim().isEmpty) {
      throw const ShiftException(
        'دور المستخدم غير موجود.',
        code: 'role_not_found',
      );
    }

    // Align owner handling with server (`functions/src/core/shifts.ts`):
    // active `owner` in branch is always authorized without requiring a local
    // role row.
    if (member.roleId == SystemRoleId.owner) {
      return member;
    }

    final role = await (_db.select(
      _db.roles,
    )..where((t) => t.id.equals(member.roleId))).getSingleOrNull();
    if (role == null || role.deletedAt != null) {
      throw const ShiftException(
        'دور المستخدم غير موجود.',
        code: 'role_not_found',
      );
    }

    final perms = _decodeStringList(role.permissionsJson).toSet();
    if (!perms.contains(AppPermission.shiftsOpenClose)) {
      throw const ShiftException(
        'لا تملك صلاحية فتح أو إغلاق الورديات.',
        code: 'shifts_open_close_forbidden',
      );
    }
    return member;
  }

  Future<
    ({
      MemberRow actor,
      MemberRow? approver,
      ManagerPinVerification? verification,
    })
  >
  _authorizeMovementPermission({
    required String actorId,
    required String? approverId,
    required ManagerPinVerification? managerApproval,
    required String branchId,
    required String permission,
    required int nowMs,
  }) async {
    final modules = _enabledModules();
    if (!modules.contains(AppModule.cashShifts)) {
      throw const ShiftException(
        'وحدة الخزنة والورديات غير مفعّلة لهذه الشركة.',
        code: 'module_disabled',
      );
    }

    final actorCheck = await _loadMemberWithShiftPermission(
      memberId: actorId,
      branchId: branchId,
      permission: permission,
    );
    if (actorCheck.hasPermission) {
      return (actor: actorCheck.member, approver: null, verification: null);
    }

    final isOut = permission == AppPermission.shiftsCashOut;
    if (approverId == null) {
      throw ShiftException(
        isOut
            ? 'لا تملك صلاحية سحب نقدي من الدرج. يلزم موافقة المدير.'
            : 'لا تملك صلاحية إيداع نقدي في الدرج.',
        code: isOut ? 'shifts_cash_out_forbidden' : 'shifts_cash_in_forbidden',
      );
    }
    if (managerApproval == null) {
      throw const ShiftException(
        'يلزم التحقق من رمز PIN المدير لاعتماد الحركة.',
        code: 'manager_approval_proof_required',
      );
    }
    if (managerApproval.approverMemberId != approverId) {
      throw const ShiftException(
        'إثبات موافقة المدير لا يطابق المدير المحدد.',
        code: 'approval_proof_approver_mismatch',
      );
    }
    if (managerApproval.isExpiredAt(nowMs)) {
      throw const ShiftException(
        'انتهت صلاحية موافقة المدير. يرجى إعادة إدخال رمز PIN.',
        code: 'approval_proof_expired',
      );
    }

    final approverCheck = await _loadMemberWithShiftPermission(
      memberId: approverId,
      branchId: branchId,
      permission: permission,
      isApprover: true,
    );
    if (!approverCheck.hasPermission) {
      throw ShiftException(
        isOut
            ? 'لا يملك المدير المختار صلاحية اعتماد السحب النقدي.'
            : 'لا يملك المدير المختار صلاحية اعتماد الإيداع النقدي.',
        code: isOut ? 'shifts_cash_out_forbidden' : 'shifts_cash_in_forbidden',
      );
    }

    final approvalParams = approverCheck.member.pinApprovalParams?.trim() ?? '';
    if (approvalParams.isEmpty) {
      throw const ShiftException(
        'لا توجد إعدادات اعتماد PIN مفعّلة لهذا المدير.',
        code: 'approver_pin_not_configured',
      );
    }
    final keyB64 = managerApproval.approvalKeyB64.trim();
    if (keyB64.isEmpty || _decodedKeyLength(keyB64) != 32) {
      throw const ShiftException(
        'إثبات موافقة المدير غير صالح.',
        code: 'approval_proof_invalid',
      );
    }

    return (
      actor: actorCheck.member,
      approver: approverCheck.member,
      verification: managerApproval,
    );
  }

  Future<({MemberRow member, bool hasPermission})>
  _loadMemberWithShiftPermission({
    required String memberId,
    required String branchId,
    required String permission,
    bool isApprover = false,
  }) async {
    final member = await (_db.select(
      _db.members,
    )..where((t) => t.id.equals(memberId))).getSingleOrNull();
    if (member == null ||
        member.deletedAt != null ||
        member.status != 'active') {
      if (isApprover) {
        throw const ShiftException(
          'المدير المختار غير نشط أو غير موجود.',
          code: 'approver_inactive',
        );
      }
      throw const ShiftException(
        'حساب المستخدم غير نشط أو غير موجود.',
        code: 'actor_inactive',
      );
    }
    final branchIds = _decodeStringList(member.branchIdsJson);
    if (branchIds.isNotEmpty && !branchIds.contains(branchId)) {
      if (isApprover) {
        throw const ShiftException(
          'المدير المختار لا يملك صلاحية هذا الفرع.',
          code: 'approver_branch_forbidden',
        );
      }
      throw const ShiftException(
        'لا تملك صلاحية الوصول إلى هذا الفرع.',
        code: 'actor_branch_forbidden',
      );
    }
    if (member.roleId.trim().isEmpty) {
      return (member: member, hasPermission: false);
    }
    // Align owner handling with server (`functions/src/core/shifts.ts`):
    // check `owner` BEFORE querying the local `roles` table.
    if (member.roleId == SystemRoleId.owner) {
      return (member: member, hasPermission: true);
    }
    final role = await (_db.select(
      _db.roles,
    )..where((t) => t.id.equals(member.roleId))).getSingleOrNull();
    if (role == null || role.deletedAt != null) {
      return (member: member, hasPermission: false);
    }
    final perms = _decodeStringList(role.permissionsJson).toSet();
    return (member: member, hasPermission: perms.contains(permission));
  }

  static CashMovementView _mapCashMovement(CashMovementRow row) {
    return CashMovementView(
      id: row.id,
      shiftId: row.shiftId,
      branchId: row.branchId,
      deviceId: row.deviceId,
      type: CashMovementType.parse(row.type),
      amount: row.amount,
      reason: row.reason,
      createdBy: row.createdBy,
      approvedBy: row.approvedBy,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      syncStatus: row.syncStatus,
    );
  }

  void _validateScope({
    required String branchId,
    required String deviceId,
    required String createdBy,
  }) {
    if (!isValidUlid(branchId)) {
      throw const ShiftException(
        'معرّف الفرع غير صالح.',
        code: 'invalid_branch',
      );
    }
    if (!isValidUlid(deviceId)) {
      throw const ShiftException(
        'معرّف الجهاز غير صالح.',
        code: 'invalid_device',
      );
    }
    if (!isValidUlid(createdBy)) {
      throw const ShiftException(
        'معرّف المستخدم غير صالح.',
        code: 'invalid_actor',
      );
    }
  }

  static ShiftView _mapShift(ShiftRow open, ShiftCloseRow? close) {
    return ShiftView(
      id: open.id,
      branchId: open.branchId,
      deviceId: open.deviceId,
      openedBy: open.createdBy,
      cashierName: open.cashierName,
      openedAtMs: open.deviceTime,
      businessDay: open.businessDay,
      openingCash: open.openingCash,
      openSyncStatus: open.syncStatus,
      openNotes: open.notes,
      closedAtMs: close?.deviceTime,
      closedBy: close?.createdBy,
      cashSalesNet: close?.cashSalesNet ?? 0,
      cashRefunds: close?.cashRefunds ?? 0,
      cashIn: close?.cashIn ?? 0,
      cashOut: close?.cashOut ?? 0,
      cashExpenses: close?.cashExpenses ?? 0,
      expectedCash: close?.expectedCash,
      countedCash: close?.countedCash,
      difference: close?.difference,
      denominations: decodeDenominationsJson(close?.denominationsJson),
      closeNotes: close?.notes,
      closeSyncStatus: close?.syncStatus,
    );
  }

  static List<SalePaymentSnapshot> _decodePayments(String raw) {
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final item in list)
          SalePaymentSnapshot.fromJson(
            (item as Map<Object?, Object?>).cast<String, Object?>(),
          ),
      ];
    } on Object {
      return const <SalePaymentSnapshot>[];
    }
  }

  static List<SaleRefundSnapshot> _decodeRefunds(
    String raw,
    String fallbackMethod,
    int fallbackTotal,
  ) {
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      if (list.isEmpty && fallbackTotal > 0) {
        return <SaleRefundSnapshot>[
          SaleRefundSnapshot(
            lineNo: 1,
            method: SalePaymentMethod.parse(fallbackMethod),
            amount: fallbackTotal,
          ),
        ];
      }
      return [
        for (final item in list)
          SaleRefundSnapshot.fromJson(
            (item as Map<Object?, Object?>).cast<String, Object?>(),
          ),
      ];
    } on Object {
      return const <SaleRefundSnapshot>[];
    }
  }

  static List<String> _decodeStringList(String raw) {
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final v in list)
          if (v is String) v,
      ];
    } on Object {
      return const <String>[];
    }
  }

  static int _decodedKeyLength(String b64) {
    try {
      return base64Decode(b64).length;
    } on FormatException {
      return -1;
    }
  }

  static String? _cleanOptional(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }
}
