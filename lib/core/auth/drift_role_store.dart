import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';

/// Drift/SQLite-backed [RoleRepository] (`local_roles` table, `TAS2-36`).
///
/// Idempotently seeds the 5 canonical system roles (`owner`, `manager`,
/// `cashier`, `storekeeper`, `accountant`) when the table is empty so offline
/// POS terminals always have working role definitions across restarts until
/// Step 05 pull syncs `companies/{cid}/roles`.
class DriftRoleRepository implements RoleRepository {
  new(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  Future<void> _ensureSeeded() async {
    final existingCount = await (_db.select(_db.localRoles)..limit(1)).get();
    if (existingCount.isNotEmpty) return;

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    await _db.batch((batch) {
      for (final template in kSystemRoles) {
        final role = Role.fromSystemTemplate(template, nowMs);
        batch.insert(
          _db.localRoles,
          _toCompanion(role),
          mode: InsertMode.insertOrIgnore,
        );
      }
    });
  }

  @override
  Future<List<Role>> listRoles() async {
    await _ensureSeeded();
    final rows = await (_db.select(
      _db.localRoles,
    )..where((t) => t.deletedAtMs.isNull())).get();
    final roles = rows.map(_fromRow).toList()..sort(compareRoles);
    return List<Role>.unmodifiable(roles);
  }

  @override
  Future<Role?> findById(String roleId) async {
    await _ensureSeeded();
    final row =
        await (_db.select(_db.localRoles)
              ..where((t) => t.id.equals(roleId) & t.deletedAtMs.isNull()))
            .getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  @override
  Future<void> saveRole(Role role) async {
    await _ensureSeeded();
    await _db.into(_db.localRoles).insertOnConflictUpdate(_toCompanion(role));
  }

  LocalRolesCompanion _toCompanion(Role role) {
    return LocalRolesCompanion.insert(
      id: role.id,
      name: role.name,
      nameEn: Value(role.nameEn),
      isSystem: Value(role.isSystem),
      permissionsJson: Value(jsonEncode(role.permissions)),
      maxDiscountBp: Value(role.maxDiscountBp),
      revision: Value(role.revision),
      createdAtMs: role.createdAtMs,
      updatedAtMs: role.updatedAtMs,
      deletedAtMs: Value(role.deletedAtMs),
    );
  }

  Role _fromRow(LocalRole row) {
    final decoded = jsonDecode(row.permissionsJson);
    final permissions = decoded is List
        ? decoded.whereType<String>().toList(growable: false)
        : const <String>[];
    return Role(
      id: row.id,
      name: row.name,
      nameEn: row.nameEn,
      isSystem: row.isSystem,
      permissions: List<String>.unmodifiable(permissions),
      maxDiscountBp: row.maxDiscountBp,
      revision: row.revision,
      createdAtMs: row.createdAtMs,
      updatedAtMs: row.updatedAtMs,
      deletedAtMs: row.deletedAtMs,
    );
  }
}

/// Drift/SQLite-backed append-only Document store for sensitive operations and
/// Manager PIN Overrides (`sensitive_audit_logs` + `sync_outbox`, `TAS2-36`).
///
/// Every [append] executes inside ONE Drift transaction writing:
/// 1. One `sync_outbox` row (`EntityType.auditLog`, canonical JSON `hash_v1`).
/// 2. One immutable `sensitive_audit_logs` document row carrying
///    `DocumentColumns` (`branchId`, `deviceId`, `deviceSeq`, `deviceTime`,
///    `businessDay`, `createdBy`, `payloadHash`, `syncStatus='pending'`).
class DriftSensitiveAuditRepository implements SensitiveAuditRepository {
  new(
    this._db, {
    String Function()? branchId,
    String Function()? deviceId,
    DateTime Function()? now,
  }) : _branchId = branchId ?? _defaultLocalId,
       _deviceId = deviceId ?? _defaultLocalId,
       _now = now ?? DateTime.now;

  static String _defaultLocalId() => 'local';

  final AppDatabase _db;
  final String Function() _branchId;
  final String Function() _deviceId;
  final DateTime Function() _now;

  @override
  Future<void> append(SensitiveAuditEntry entry) {
    return _db.transaction(() async {
      final branchId = _branchId();
      final deviceId = _deviceId();
      final occurredUtc = DateTime.fromMillisecondsSinceEpoch(
        entry.occurredAtMs,
        isUtc: true,
      );

      final payload = <String, Object?>{
        'id': entry.id,
        'collection': 'auditLogs',
        'docType': 'audit_log',
        'branchId': branchId,
        'deviceId': deviceId,
        'deviceTime': occurredUtc,
        'businessDay': entry.businessDay,
        'createdBy': entry.actorMemberId,
        'action': entry.action,
        'permission': entry.permission,
        'actorMemberId': entry.actorMemberId,
        'actorName': entry.actorName,
        'approvedByMemberId': entry.approvedByMemberId,
        'approvedByName': entry.approvedByName,
        'entityType': entry.entityType,
        'entityId': entry.entityId,
        'details': entry.details,
        'hashVersion': hashVersion,
      };
      final canonical = canonicalJson(payload);
      final payloadHash = sha256Hex(canonical);

      final outboxSeq = await _db
          .into(_db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              entityType: EntityType.auditLog,
              entityUuid: entry.id,
              operation: OutboxOperation.create,
              payloadJson: canonical,
              createdAt: _now(),
            ),
          );

      await _db
          .into(_db.sensitiveAuditLogs)
          .insert(
            SensitiveAuditLogsCompanion.insert(
              id: entry.id,
              branchId: branchId,
              deviceId: deviceId,
              deviceSeq: outboxSeq,
              deviceTime: entry.occurredAtMs,
              businessDay: entry.businessDay,
              createdBy: entry.actorMemberId,
              payloadHash: payloadHash,
              action: entry.action,
              permission: entry.permission,
              actorMemberId: entry.actorMemberId,
              actorName: entry.actorName,
              approvedByMemberId: Value(entry.approvedByMemberId),
              approvedByName: Value(entry.approvedByName),
              entityType: Value(entry.entityType),
              entityId: Value(entry.entityId),
              detailsJson: Value(
                entry.details == null ? null : jsonEncode(entry.details),
              ),
            ),
          );
    });
  }

  @override
  Future<List<SensitiveAuditEntry>> listRecent({
    int limit = 100,
    bool onlyManagerOverrides = false,
  }) async {
    final query = _db.select(_db.sensitiveAuditLogs)
      ..orderBy([
        (t) => OrderingTerm.desc(t.deviceTime),
        (t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit);
    if (onlyManagerOverrides) {
      query.where((t) => t.approvedByMemberId.isNotNull());
    }
    final rows = await query.get();
    return List<SensitiveAuditEntry>.unmodifiable(rows.map(_fromRow));
  }

  SensitiveAuditEntry _fromRow(SensitiveAuditLog row) {
    Map<String, Object?>? details;
    if (row.detailsJson != null && row.detailsJson!.isNotEmpty) {
      final decoded = jsonDecode(row.detailsJson!);
      if (decoded is Map) {
        details = Map<String, Object?>.unmodifiable(
          decoded.cast<String, Object?>(),
        );
      }
    }
    return SensitiveAuditEntry(
      id: row.id,
      action: row.action,
      permission: row.permission,
      actorMemberId: row.actorMemberId,
      actorName: row.actorName,
      approvedByMemberId: row.approvedByMemberId,
      approvedByName: row.approvedByName,
      entityType: row.entityType,
      entityId: row.entityId,
      details: details,
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
    );
  }
}
