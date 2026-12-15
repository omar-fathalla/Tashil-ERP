import 'package:tashil_erp/core/auth/member.dart';

/// Persistence boundary for local offline [Member] records (`TAS2-6`).
///
/// Backed by `DriftMemberRepository` (`local_members` table in SQLite) in
/// production so the first-run local manager persists across cold starts.
/// Replaced/populated by Step 05 Firestore pull (`TAS2-78`) once sync lands.
abstract interface class MemberRepository {
  /// Returns active, non-deleted members eligible to sign in on this device.
  /// When [branchId] is provided, filters to members allowed in that branch.
  Future<List<Member>> listActiveMembers({String? branchId});

  /// Looks up a single member by ULID [memberId].
  Future<Member?> findById(String memberId);

  /// Inserts or updates a [Member] record locally (used by first-run owner
  /// setup and future sync pull).
  Future<void> saveMember(Member member);
}

/// In-memory [MemberRepository] implementation for fast unit/widget tests.
class InMemoryMemberRepository implements MemberRepository {
  new([Iterable<Member> initial = const <Member>[]]) {
    for (final member in initial) {
      _members[member.id] = member;
    }
  }

  final Map<String, Member> _members = <String, Member>{};

  @override
  Future<List<Member>> listActiveMembers({String? branchId}) async {
    final result = _members.values.where((m) {
      if (!m.isActive) return false;
      if (branchId != null && !m.allowedInBranch(branchId)) return false;
      return true;
    }).toList()..sort((a, b) => a.displayName.compareTo(b.displayName));
    return List<Member>.unmodifiable(result);
  }

  @override
  Future<Member?> findById(String memberId) async => _members[memberId];

  @override
  Future<void> saveMember(Member member) async {
    _members[member.id] = member;
  }
}

/// Per-member PIN failure & lockout state (`core-schema §2.5`: 5 tries / 5 min).
class PinLockoutRecord {
  const new({required this.failedAttempts, this.lockedUntilMs});

  final int failedAttempts;
  final int? lockedUntilMs;
}

/// Persistent storage boundary for per-member PIN lockout counters.
abstract interface class PinLockoutStore {
  Future<PinLockoutRecord?> read(String memberId);
  Future<void> write(String memberId, PinLockoutRecord record);
  Future<void> clear(String memberId);
}

/// In-memory [PinLockoutStore] for unit/widget tests.
class InMemoryPinLockoutStore implements PinLockoutStore {
  new([Map<String, PinLockoutRecord> initial = const {}])
    : _records = Map<String, PinLockoutRecord>.of(initial);

  final Map<String, PinLockoutRecord> _records;

  @override
  Future<PinLockoutRecord?> read(String memberId) async => _records[memberId];

  @override
  Future<void> write(String memberId, PinLockoutRecord record) async {
    _records[memberId] = record;
  }

  @override
  Future<void> clear(String memberId) async {
    _records.remove(memberId);
  }
}
