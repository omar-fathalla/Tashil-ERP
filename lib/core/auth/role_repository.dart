import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';

/// Persistence boundary for company roles and permissions (`core-schema §2.4`).
abstract interface class RoleRepository {
  /// Ensures the 5 canonical system roles exist and returns all active
  /// (non-deleted) roles sorted with system roles first.
  Future<List<Role>> listRoles();

  /// Returns the active role for [roleId], or `null` if missing/deleted.
  Future<Role?> findById(String roleId);

  /// Inserts or updates a role record.
  Future<void> saveRole(Role role);
}

/// Append-only persistence boundary for sensitive operation audit logs
/// (`TAS2-36`). Intentionally exposes NO update or delete methods.
abstract interface class SensitiveAuditRepository {
  /// Appends an immutable audit entry.
  Future<void> append(SensitiveAuditEntry entry);

  /// Lists recent audit entries ordered newest-first.
  Future<List<SensitiveAuditEntry>> listRecent({
    int limit = 100,
    bool onlyManagerOverrides = false,
  });
}

/// Deterministic role sort order: built-in system roles in canonical order
/// (`owner`, `manager`, `cashier`, `storekeeper`, `accountant`), followed by
/// custom roles alphabetically by Arabic name.
int compareRoles(Role a, Role b) {
  final aIdx = SystemRoleId.all.indexOf(a.id);
  final bIdx = SystemRoleId.all.indexOf(b.id);
  if (aIdx >= 0 && bIdx >= 0) return aIdx.compareTo(bIdx);
  if (aIdx >= 0) return -1;
  if (bIdx >= 0) return 1;
  return a.name.compareTo(b.name);
}

/// In-memory [RoleRepository] for deterministic unit/widget/golden tests.
class InMemoryRoleRepository implements RoleRepository {
  new([Iterable<Role>? initial, DateTime Function()? now])
    : _now = now ?? DateTime.now {
    if (initial != null) {
      for (final role in initial) {
        _roles[role.id] = role;
      }
    }
  }

  final DateTime Function() _now;
  final Map<String, Role> _roles = <String, Role>{};

  void _ensureSeeded() {
    if (_roles.isNotEmpty) return;
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    for (final template in kSystemRoles) {
      _roles[template.id] = Role.fromSystemTemplate(template, nowMs);
    }
  }

  @override
  Future<List<Role>> listRoles() async {
    _ensureSeeded();
    final active = _roles.values.where((r) => !r.isDeleted).toList()
      ..sort(compareRoles);
    return List<Role>.unmodifiable(active);
  }

  @override
  Future<Role?> findById(String roleId) async {
    _ensureSeeded();
    final role = _roles[roleId];
    if (role == null || role.isDeleted) return null;
    return role;
  }

  @override
  Future<void> saveRole(Role role) async {
    _ensureSeeded();
    _roles[role.id] = role;
  }
}

/// In-memory append-only [SensitiveAuditRepository] for unit/widget/golden
/// tests.
class InMemorySensitiveAuditRepository implements SensitiveAuditRepository {
  new([Iterable<SensitiveAuditEntry>? initial]) {
    if (initial != null) {
      _entries.addAll(initial);
    }
  }

  final List<SensitiveAuditEntry> _entries = <SensitiveAuditEntry>[];

  @override
  Future<void> append(SensitiveAuditEntry entry) async {
    _entries.add(entry);
  }

  @override
  Future<List<SensitiveAuditEntry>> listRecent({
    int limit = 100,
    bool onlyManagerOverrides = false,
  }) async {
    final filtered =
        _entries
            .where((e) => !onlyManagerOverrides || e.usedManagerOverride)
            .toList()
          ..sort((a, b) {
            final timeCmp = b.occurredAtMs.compareTo(a.occurredAtMs);
            if (timeCmp != 0) return timeCmp;
            return b.id.compareTo(a.id);
          });
    return List<SensitiveAuditEntry>.unmodifiable(filtered.take(limit));
  }
}
