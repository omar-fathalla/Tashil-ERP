import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';

/// Drift/SQLite-backed [RoleRepository] (`roles` table, `core-schema §2.4`).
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
    final existingCount = await (_db.select(_db.roles)..limit(1)).get();
    if (existingCount.isNotEmpty) return;

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    await _db.batch((batch) {
      for (final template in kSystemRoles) {
        final role = Role.fromSystemTemplate(template, nowMs);
        batch.insert(
          _db.roles,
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
      _db.roles,
    )..where((t) => t.deletedAt.isNull())).get();
    final roles = rows.map(_fromRow).toList()..sort(compareRoles);
    return List<Role>.unmodifiable(roles);
  }

  @override
  Future<Role?> findById(String roleId) async {
    await _ensureSeeded();
    final row =
        await (_db.select(_db.roles)
              ..where((t) => t.id.equals(roleId) & t.deletedAt.isNull()))
            .getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  @override
  Future<void> saveRole(Role role) async {
    await _ensureSeeded();
    await _db.into(_db.roles).insertOnConflictUpdate(_toCompanion(role));
  }

  RolesCompanion _toCompanion(Role role) {
    return RolesCompanion.insert(
      id: role.id,
      name: role.name,
      nameEn: Value(role.nameEn),
      isSystem: Value(role.isSystem),
      permissionsJson: Value(jsonEncode(role.permissions)),
      maxDiscountBp: Value(role.maxDiscountBp),
      revision: role.revision,
      createdAt: role.createdAtMs,
      updatedAt: role.updatedAtMs,
      deletedAt: Value(role.deletedAtMs),
    );
  }

  Role _fromRow(RoleRow row) {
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
      createdAtMs: row.createdAt,
      updatedAtMs: row.updatedAt,
      deletedAtMs: row.deletedAt,
    );
  }
}

/// Drift/SQLite-backed append-only Document store for sensitive operations and
/// Manager PIN Overrides (`sensitive_audit_logs` + `sync_outbox §6.3`,
/// `TAS2-36` / `TAS2-107`).
///
/// Every [append] executes inside ONE Drift transaction:
/// 1. Allocates monotonic `seq` from `sync_state.next_seq` and reads
///    `sync_state.last_hash` for the hash chain.
/// 2. Serializes canonical JSON (`hash_v1`) and computes SHA-256 `payloadHash`.
/// 3. Inserts one `sync_outbox` row (`docType='audit_log'`,
///    `collection='auditLogs'`, `docId=entry.id`, `prevHash`).
/// 4. Advances `sync_state.next_seq` and `sync_state.last_hash`.
/// 5. Inserts one immutable `sensitive_audit_logs` document row carrying
///    `DocumentColumns`.
class DriftSensitiveAuditRepository implements SensitiveAuditRepository {
  new(
    this._db, {
    String Function()? branchId,
    String Function()? deviceId,
    DateTime Function()? now,
    DocumentCommitter? committer,
  }) : _branchId = branchId ?? _defaultLocalId,
       _deviceId = deviceId ?? _defaultLocalId,
       _committer = committer ?? DocumentCommitter(_db, now: now);

  static String _defaultLocalId() => 'local';

  final AppDatabase _db;
  final String Function() _branchId;
  final String Function() _deviceId;
  final DocumentCommitter _committer;

  @override
  Future<void> append(SensitiveAuditEntry entry) async {
    final branchId = _branchId();
    final deviceId = _deviceId();
    final occurredUtc = DateTime.fromMillisecondsSinceEpoch(
      entry.occurredAtMs,
      isUtc: true,
    );

    await _committer.commit<void>(
      docType: 'audit_log',
      collection: 'auditLogs',
      branchId: branchId,
      deviceId: deviceId,
      createdBy: entry.actorMemberId,
      explicitDocId: entry.id,
      explicitDeviceTime: occurredUtc,
      buildPayload: (env) => <String, Object?>{
        'id': env.id,
        'branchId': env.branchId,
        'deviceId': env.deviceId,
        'deviceSeq': env.deviceSeq,
        'deviceTime': env.deviceTimeUtc,
        'businessDay': entry.businessDay,
        'createdBy': env.createdBy,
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
                businessDay: entry.businessDay,
                createdBy: meta.createdBy,
                payloadHash: meta.payloadHash,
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
      },
    );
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

  SensitiveAuditEntry _fromRow(SensitiveAuditLogRow row) {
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
