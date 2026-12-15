import 'package:tashil_erp/core/auth/member.dart';

/// Persistence boundary for local offline [Member] records (`TAS2-6`).
///
/// Backed by [InMemoryMemberRepository] in Step 03 (`03-core-tenancy.md`) and
/// swapped to the Drift `members` table in Step 04 (`TAS2-107`) + pull cursor
/// in Step 05 (`TAS2-78`).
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

/// In-memory [MemberRepository] implementation for Step 03 and tests.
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

/// Storage boundary for per-member PIN lockout counters.
abstract interface class PinLockoutStore {
  PinLockoutRecord? read(String memberId);
  void write(String memberId, PinLockoutRecord record);
  void clear(String memberId);
}

/// In-memory [PinLockoutStore] keeping lockout state across screen navigation.
class InMemoryPinLockoutStore implements PinLockoutStore {
  final Map<String, PinLockoutRecord> _records = <String, PinLockoutRecord>{};

  @override
  PinLockoutRecord? read(String memberId) => _records[memberId];

  @override
  void write(String memberId, PinLockoutRecord record) {
    _records[memberId] = record;
  }

  @override
  void clear(String memberId) {
    _records.remove(memberId);
  }
}
