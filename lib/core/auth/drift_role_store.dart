import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';

const String _kNextSeqKey = 'next_seq';
const String _kLastHashKey = 'last_hash';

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
      revision: Value(role.revision),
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
      final nowMs = _now().toUtc().millisecondsSinceEpoch;
      final occurredUtc = DateTime.fromMillisecondsSinceEpoch(
        entry.occurredAtMs,
        isUtc: true,
      );

      final nextSeqRow = await (_db.select(
        _db.syncState,
      )..where((t) => t.key.equals(_kNextSeqKey))).getSingleOrNull();
      final lastHashRow = await (_db.select(
        _db.syncState,
      )..where((t) => t.key.equals(_kLastHashKey))).getSingleOrNull();

      final seq = nextSeqRow == null
          ? 1
          : (int.tryParse(nextSeqRow.value) ?? 1);
      final prevHash = lastHashRow?.value ?? '';

      final payload = <String, Object?>{
        'id': entry.id,
        'branchId': branchId,
        'deviceId': deviceId,
        'deviceSeq': seq,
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

      await _db
          .into(_db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              seq: Value(seq),
              docType: 'audit_log',
              collection: 'auditLogs',
              docId: entry.id,
              payloadJson: canonical,
              payloadHash: payloadHash,
              prevHash: prevHash,
              createdAt: nowMs,
            ),
          );

      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _kNextSeqKey,
              value: '${seq + 1}',
              updatedAt: nowMs,
            ),
          );
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _kLastHashKey,
              value: payloadHash,
              updatedAt: nowMs,
            ),
          );

      await _db
          .into(_db.sensitiveAuditLogs)
          .insert(
            SensitiveAuditLogsCompanion.insert(
              id: entry.id,
              branchId: branchId,
              deviceId: deviceId,
              deviceSeq: seq,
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
