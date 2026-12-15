import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';

/// Drift/SQLite-backed [MemberRepository] (`local_members` table).
///
/// Persists local members across cold starts and force-stops so the temporary
/// first-run local manager setup runs only once on unactivated devices (until
/// Step 05 pull syncs `companies/{cid}/members` from Firestore).
class DriftMemberRepository implements MemberRepository {
  new(this._db);

  final AppDatabase _db;

  @override
  Future<List<Member>> listActiveMembers({String? branchId}) async {
    final rows =
        await (_db.select(_db.localMembers)
              ..where(
                (t) =>
                    t.status.equals(MemberStatus.active.code) &
                    t.deletedAtMs.isNull(),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.displayName)]))
            .get();

    final members = rows.map(_fromRow).where((m) {
      if (branchId != null && !m.allowedInBranch(branchId)) return false;
      return true;
    }).toList();
    return List<Member>.unmodifiable(members);
  }

  @override
  Future<Member?> findById(String memberId) async {
    final row = await (_db.select(
      _db.localMembers,
    )..where((t) => t.id.equals(memberId))).getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  @override
  Future<void> saveMember(Member member) async {
    await _db
        .into(_db.localMembers)
        .insertOnConflictUpdate(
          LocalMembersCompanion.insert(
            id: member.id,
            uid: Value(member.uid),
            displayName: member.displayName,
            phone: Value(member.phone),
            roleId: member.roleId,
            branchIdsJson: Value(jsonEncode(member.branchIds)),
            pinHash: Value(member.pinHash),
            status: Value(member.status.code),
            revision: Value(member.revision),
            createdAtMs: member.createdAtMs,
            updatedAtMs: member.updatedAtMs,
            deletedAtMs: Value(member.deletedAtMs),
          ),
        );
  }

  Member _fromRow(LocalMember row) {
    final decoded = jsonDecode(row.branchIdsJson);
    final branchIds = decoded is List
        ? decoded.whereType<String>().toList(growable: false)
        : const <String>[];
    return Member(
      id: row.id,
      uid: row.uid,
      displayName: row.displayName,
      phone: row.phone,
      roleId: row.roleId,
      branchIds: branchIds,
      pinHash: row.pinHash,
      status: MemberStatus.fromCode(row.status),
      revision: row.revision,
      createdAtMs: row.createdAtMs,
      updatedAtMs: row.updatedAtMs,
      deletedAtMs: row.deletedAtMs,
    );
  }
}

/// Drift/SQLite-backed [PinLockoutStore] (`pin_lockouts` table).
///
/// Persists failed PIN attempts and the 5-minute lockout timestamp so
/// force-stopping and restarting the app cannot bypass the device lockout
/// (`core-schema §2.5`).
class DriftPinLockoutStore implements PinLockoutStore {
  new(this._db);

  final AppDatabase _db;

  @override
  Future<PinLockoutRecord?> read(String memberId) async {
    final row = await (_db.select(
      _db.pinLockouts,
    )..where((t) => t.memberId.equals(memberId))).getSingleOrNull();
    if (row == null) return null;
    return PinLockoutRecord(
      failedAttempts: row.failedAttempts,
      lockedUntilMs: row.lockedUntilMs,
    );
  }

  @override
  Future<void> write(String memberId, PinLockoutRecord record) async {
    await _db
        .into(_db.pinLockouts)
        .insertOnConflictUpdate(
          PinLockoutsCompanion.insert(
            memberId: memberId,
            failedAttempts: Value(record.failedAttempts),
            lockedUntilMs: Value(record.lockedUntilMs),
          ),
        );
  }

  @override
  Future<void> clear(String memberId) async {
    await (_db.delete(
      _db.pinLockouts,
    )..where((t) => t.memberId.equals(memberId))).go();
  }
}
