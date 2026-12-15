import 'package:tashil_erp/core/auth/permissions.dart';

/// Company role with fine-grained permissions and discount threshold
/// (`companies/{cid}/roles/{roleId}`, `core-schema §2.4`, `TAS2-36`).
class Role {
  const new({
    required this.id,
    required this.name,
    required this.isSystem,
    required this.permissions,
    required this.maxDiscountBp,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.nameEn,
    this.revision = 1,
    this.deletedAtMs,
  });

  factory fromSystemTemplate(SystemRoleTemplate template, int nowMs) {
    final sortedPerms = List<String>.of(template.permissions)..sort();
    return Role(
      id: template.id,
      name: template.name,
      nameEn: template.nameEn,
      isSystem: true,
      permissions: List<String>.unmodifiable(sortedPerms),
      maxDiscountBp: template.maxDiscountBp,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );
  }

  /// System role id (`owner`, `manager`, `cashier`, `storekeeper`,
  /// `accountant`) or monotonic 26-char ULID for custom roles.
  final String id;
  final String name;
  final String? nameEn;
  final bool isSystem;

  /// Canonical permission identifiers (`module.action`). Empty for `owner`,
  /// which implicitly holds every permission for enabled modules.
  final List<String> permissions;

  /// Maximum invoice discount allowed without Manager PIN Override, in basis
  /// points (`0..10000`, e.g. `1000` = 10%).
  final int maxDiscountBp;

  /// Reference-table sync metadata (`core-schema §1.6`).
  final int revision;
  final int createdAtMs;
  final int updatedAtMs;
  final int? deletedAtMs;

  bool get isOwner => id == SystemRoleId.owner;
  bool get isDeleted => deletedAtMs != null;

  bool grantsPermission(
    String permission, {
    required Iterable<String> enabledModules,
  }) => hasPermission(
    roleId: id,
    rolePermissions: permissions,
    enabledModules: enabledModules,
    permission: permission,
  );

  bool grantsDiscount(
    int requestedDiscountBp, {
    required Iterable<String> enabledModules,
  }) => hasDiscountPermission(
    roleId: id,
    rolePermissions: permissions,
    maxDiscountBp: maxDiscountBp,
    enabledModules: enabledModules,
    requestedDiscountBp: requestedDiscountBp,
  );

  Role copyWith({
    String? name,
    String? nameEn,
    List<String>? permissions,
    int? maxDiscountBp,
    int? revision,
    int? updatedAtMs,
    int? deletedAtMs,
  }) {
    return Role(
      id: id,
      name: name ?? this.name,
      nameEn: nameEn ?? this.nameEn,
      isSystem: isSystem,
      permissions: permissions ?? this.permissions,
      maxDiscountBp: maxDiscountBp ?? this.maxDiscountBp,
      revision: revision ?? this.revision,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: deletedAtMs ?? this.deletedAtMs,
    );
  }
}

/// Immutable append-only audit record for sensitive operations and Manager PIN
/// Overrides (`TAS2-36`, `core-schema §7`).
class SensitiveAuditEntry {
  const new({
    required this.id,
    required this.action,
    required this.permission,
    required this.actorMemberId,
    required this.actorName,
    required this.occurredAtMs,
    required this.businessDay,
    this.approvedByMemberId,
    this.approvedByName,
    this.entityType,
    this.entityId,
    this.details,
  });

  /// Monotonic 26-char Crockford ULID.
  final String id;

  /// Canonical action identifier (e.g. `pos.cancel`, `pos.price_override`,
  /// `pos.discount`, `device.deactivate`, `role.update`).
  final String action;

  /// Required permission code (e.g. `AppPermission.posCancel`).
  final String permission;

  /// Member who initiated/performed the action.
  final String actorMemberId;
  final String actorName;

  /// Authorizing manager/owner when executed via Manager PIN Override.
  /// `null` when [actorMemberId] already held the required permission.
  final String? approvedByMemberId;
  final String? approvedByName;

  final String? entityType;
  final String? entityId;
  final Map<String, Object?>? details;

  /// Epoch milliseconds UTC.
  final int occurredAtMs;

  /// `yyyyMMdd` business day in `Africa/Cairo`.
  final String businessDay;

  bool get usedManagerOverride => approvedByMemberId != null;

  /// Human-readable Arabic title for display in the audit log UI.
  String get actionLabelAr {
    final overrideLabel = details?['actionLabelAr'];
    if (overrideLabel is String && overrideLabel.trim().isNotEmpty) {
      return overrideLabel.trim();
    }
    return switch (action) {
      'role.create' => 'إنشاء دور جديد',
      'role.update' => 'تعديل صلاحيات دور',
      'device.deactivate' => 'فصل الجهاز محلياً',
      'sale.cancel' => 'إلغاء فاتورة',
      'sale.refund' => 'مرتجع مبيعات',
      'sale.price_override' => 'تعديل السعر وقت البيع',
      'sale.discount' => 'خصم فوق الحد المسموح',
      'inventory.adjust' => 'تسوية مخزون',
      _ => permissionMetaFor(permission)?.labelAr ?? action,
    };
  }
}

/// Computes the `yyyyMMdd` business day in `Africa/Cairo` (`UTC+2` standard
/// offset; Egypt DST `UTC+3` runs from last Friday of April to last Thursday of
/// October) from UTC [utcTime].
String cairoBusinessDay(DateTime utcTime) {
  final cairo = toCairoLocalTime(utcTime);
  final y = cairo.year.toString().padLeft(4, '0');
  final m = cairo.month.toString().padLeft(2, '0');
  final d = cairo.day.toString().padLeft(2, '0');
  return '$y$m$d';
}

/// Converts [utcTime] to `Africa/Cairo` wall-clock components (expressed as a
/// UTC [DateTime] holding Cairo local year/month/day/hour/minute so formatting
/// is deterministic regardless of host OS timezone).
DateTime toCairoLocalTime(DateTime utcTime) {
  final utc = utcTime.toUtc();
  final offsetHours = _isEgyptDst(utc) ? 3 : 2;
  return utc.add(Duration(hours: offsetHours));
}

bool _isEgyptDst(DateTime utc) {
  // Egypt Law 24/2023: DST starts last Friday of April 00:00 EET (22:00 UTC
  // Thursday) and ends last Thursday of October 24:00 EEST (21:00 UTC).
  final start = _lastWeekdayOfMonth(utc.year, 4, DateTime.friday);
  final startUtc = DateTime.utc(utc.year, 4, start.day - 1, 22);
  final end = _lastWeekdayOfMonth(utc.year, 10, DateTime.thursday);
  final endUtc = DateTime.utc(utc.year, 10, end.day, 21);
  return !utc.isBefore(startUtc) && utc.isBefore(endUtc);
}

DateTime _lastWeekdayOfMonth(int year, int month, int weekday) {
  final lastDay = DateTime.utc(year, month + 1, 0);
  final diff = (lastDay.weekday - weekday) % 7;
  return DateTime.utc(year, month, lastDay.day - diff);
}

/// Formats [occurredAtMs] as `yyyy-MM-dd HH:mm` in `Africa/Cairo` using
/// Western ASCII digits (`0-9`).
String formatCairoTimestamp(int occurredAtMs) {
  final cairo = toCairoLocalTime(
    DateTime.fromMillisecondsSinceEpoch(occurredAtMs, isUtc: true),
  );
  final y = cairo.year.toString().padLeft(4, '0');
  final m = cairo.month.toString().padLeft(2, '0');
  final d = cairo.day.toString().padLeft(2, '0');
  final hh = cairo.hour.toString().padLeft(2, '0');
  final mm = cairo.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}
