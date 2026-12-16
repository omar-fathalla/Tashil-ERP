import 'package:tashil_erp/core/auth/permissions.dart';

/// Member account lifecycle status (`core-schema §2.5`).
enum MemberStatus {
  invited('invited'),
  active('active'),
  disabled('disabled');

  new(this.code);
  final String code;

  static MemberStatus fromCode(String raw) => MemberStatus.values.firstWhere(
    (s) => s.code == raw,
    orElse: () => MemberStatus.disabled,
  );
}

/// Company staff member (`companies/{cid}/members/{memberId}`, `core-schema §2.5`).
///
/// Carries the `ReferenceColumns` sync metadata (`revision`, epoch-ms UTC
/// timestamps, `deletedAtMs`) so the Step 04 Drift `members` table and Step 05
/// pull cursor map to this model 1-to-1 without adapters.
class Member {
  const new({
    required this.id,
    required this.displayName,
    required this.roleId,
    required this.status,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.uid,
    this.phone,
    this.branchIds = const <String>[],
    this.pinHash,
    this.pinApprovalParams,
    this.revision = 1,
    this.deletedAtMs,
  });

  /// Monotonic 26-char Crockford ULID (`core-schema §1.1`).
  final String id;

  /// Optional Firebase Auth UID (null for PIN-only cashiers).
  final String? uid;

  /// Name printed on receipts and shown in reports.
  final String displayName;
  final String? phone;

  /// Role ID (`owner`, `manager`, `cashier`, `storekeeper`, `accountant`, or
  /// custom role ULID).
  final String roleId;

  /// Empty list grants access to all branches (`core-schema §2.5`).
  final List<String> branchIds;

  /// Server-compatible PBKDF2-SHA256 PIN hash (`core-schema §2.5`).
  final String? pinHash;

  /// Public PBKDF2 salt + iteration params (`pbkdf2-sha256$<iter>$<salt>`)
  /// synced from Firestore for deriving ephemeral Manager PIN Override signing
  /// keys from the typed PIN; contains NO secret (`TAS2-44`).
  final String? pinApprovalParams;

  final MemberStatus status;

  /// Reference-table sync columns (`core-schema §1.6`).
  final int revision;
  final int createdAtMs;
  final int updatedAtMs;
  final int? deletedAtMs;

  bool get isDeleted => deletedAtMs != null;

  bool get isActive => status == MemberStatus.active && !isDeleted;

  bool get canLoginWithPin =>
      isActive && pinHash != null && pinHash!.trim().isNotEmpty;

  bool get isOwner => roleId == SystemRoleId.owner;

  bool get isManagerOrOwner =>
      roleId == SystemRoleId.owner || roleId == SystemRoleId.manager;

  bool allowedInBranch(String branchId) =>
      branchIds.isEmpty || branchIds.contains(branchId);

  /// Arabic label for built-in system roles.
  String get roleLabelAr => switch (roleId) {
    SystemRoleId.owner => 'المالك',
    SystemRoleId.manager => 'مدير',
    SystemRoleId.cashier => 'كاشير',
    SystemRoleId.storekeeper => 'أمين مخزن',
    SystemRoleId.accountant => 'محاسب',
    _ => roleId,
  };

  /// Up to 2 characters used inside avatar badges.
  String get initials {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return '?';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.substring(0, 1);
    }
    return '${parts.first.substring(0, 1)}${parts[1].substring(0, 1)}';
  }

  Member copyWith({
    String? displayName,
    String? uid,
    String? phone,
    String? roleId,
    List<String>? branchIds,
    String? pinHash,
    String? pinApprovalParams,
    MemberStatus? status,
    int? revision,
    int? updatedAtMs,
    int? deletedAtMs,
  }) {
    return Member(
      id: id,
      uid: uid ?? this.uid,
      displayName: displayName ?? this.displayName,
      phone: phone ?? this.phone,
      roleId: roleId ?? this.roleId,
      branchIds: branchIds ?? this.branchIds,
      pinHash: pinHash ?? this.pinHash,
      pinApprovalParams: pinApprovalParams ?? this.pinApprovalParams,
      status: status ?? this.status,
      revision: revision ?? this.revision,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: deletedAtMs ?? this.deletedAtMs,
    );
  }
}
