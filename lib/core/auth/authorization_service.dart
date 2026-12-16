import 'package:tashil_erp/core/auth/manager_approval_proof.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';

/// Decision returned by [AuthorizationService] when evaluating or authorizing
/// a sensitive operation (`TAS2-36`).
enum AuthorizationStatus { allowed, needsManagerOverride, denied }

/// Immutable outcome of a permission check or Manager PIN Override attempt.
class AuthorizationResult {
  const new _({
    required this.status,
    this.actor,
    this.approvedBy,
    this.auditEntry,
    this.pinResult,
    this.pinVerification,
    this.messageAr,
  });

  factory allowed({
    required Member actor,
    Member? approvedBy,
    SensitiveAuditEntry? auditEntry,
    ManagerPinVerification? pinVerification,
  }) => AuthorizationResult._(
    status: AuthorizationStatus.allowed,
    actor: actor,
    approvedBy: approvedBy,
    auditEntry: auditEntry,
    pinVerification: pinVerification,
  );

  factory needsManagerOverride({
    required Member actor,
    required String messageAr,
  }) => AuthorizationResult._(
    status: AuthorizationStatus.needsManagerOverride,
    actor: actor,
    messageAr: messageAr,
  );

  factory denied({
    required String messageAr,
    Member? actor,
    PinLoginResult? pinResult,
  }) => AuthorizationResult._(
    status: AuthorizationStatus.denied,
    actor: actor,
    pinResult: pinResult,
    messageAr: messageAr,
  );

  final AuthorizationStatus status;
  final Member? actor;
  final Member? approvedBy;
  final SensitiveAuditEntry? auditEntry;
  final PinLoginResult? pinResult;
  final ManagerPinVerification? pinVerification;
  final String? messageAr;

  bool get isAllowed => status == AuthorizationStatus.allowed;
  bool get requiresOverride =>
      status == AuthorizationStatus.needsManagerOverride;
  bool get usedManagerOverride => approvedBy != null;
}

/// Derives the ephemeral base64 32-byte Manager PIN Override approval key from
/// a just-typed plaintext [pin] and public [pinApprovalParams].
///
/// Defaults to [derivePinApprovalKeyAsync] (`Isolate.run`) in production and
/// can be overridden in widget tests so fake-async `pumpAndSettle` never blocks
/// on a real OS isolate while a spinner animates.
typedef PinApprovalKeyDeriverFn = Future<String?> Function(
  String pin,
  String pinApprovalParams,
);

/// Evaluates fine-grained role permissions, enforces discount caps, verifies
/// Manager PIN Overrides offline, manages role updates, and writes append-only
/// sensitive operation audit logs (`TAS2-36`, `core-schema §2.4`).
class AuthorizationService {
  new({
    required this.roleRepository,
    required this.auditRepository,
    required this.sessionService,
    required this.enabledModules,
    DateTime Function()? now,
    UlidFactory? ulidFactory,
    PinApprovalKeyDeriverFn? approvalKeyDeriver,
  }) : _now = now ?? DateTime.now,
       _ulidFactory = ulidFactory ?? UlidFactory(),
       _deriveApprovalKey = approvalKeyDeriver ?? derivePinApprovalKeyAsync;

  final RoleRepository roleRepository;
  final SensitiveAuditRepository auditRepository;
  final MemberSessionService sessionService;
  final Iterable<String> Function() enabledModules;
  final DateTime Function() _now;
  final UlidFactory _ulidFactory;
  final PinApprovalKeyDeriverFn _deriveApprovalKey;

  /// Resolves the active [Role] for [member], falling back to `null` if the
  /// role does not exist or is soft-deleted.
  Future<Role?> roleForMember(Member member) =>
      roleRepository.findById(member.roleId);

  /// Returns `true` if [member] directly holds [permission] under the
  /// company's currently enabled modules. When [permission] is
  /// [AppPermission.posDiscount] and [requestedDiscountBp] is provided, also
  /// checks `maxDiscountBp`.
  Future<bool> canMemberPerform({
    required Member member,
    required String permission,
    int? requestedDiscountBp,
  }) async {
    if (!member.isActive) return false;
    final mods = enabledModules();
    if (member.roleId == SystemRoleId.owner) {
      return hasPermission(
        roleId: SystemRoleId.owner,
        rolePermissions: const <String>[],
        enabledModules: mods,
        permission: permission,
      );
    }

    final role = await roleRepository.findById(member.roleId);
    if (role == null) return false;

    if (permission == AppPermission.posDiscount &&
        requestedDiscountBp != null) {
      return role.grantsDiscount(requestedDiscountBp, enabledModules: mods);
    }
    return role.grantsPermission(permission, enabledModules: mods);
  }

  /// Lists active members with PINs who are authorized to approve [permission]
  /// (and [requestedDiscountBp] if applicable) via Manager PIN Override.
  Future<List<Member>> listEligibleApprovers({
    required String permission,
    int? requestedDiscountBp,
    String? branchId,
  }) async {
    final candidates = await sessionService.listAvailableMembers(
      branchId: branchId,
    );
    final eligible = <Member>[];
    for (final candidate in candidates) {
      final canApprove = await canMemberPerform(
        member: candidate,
        permission: permission,
        requestedDiscountBp: requestedDiscountBp,
      );
      if (canApprove) {
        eligible.add(candidate);
      }
    }
    return List<Member>.unmodifiable(eligible);
  }

  /// Evaluates whether [actor] may perform [permission] directly.
  ///
  /// - If [actor] is `null`, returns [AuthorizationStatus.denied].
  /// - If [actor] directly holds [permission] (and within `maxDiscountBp`),
  ///   records a [SensitiveAuditEntry] (when [logIfAllowed] is `true`) and
  ///   returns [AuthorizationStatus.allowed].
  /// - If [actor] lacks the permission (or exceeds their discount cap), returns
  ///   [AuthorizationStatus.needsManagerOverride] without writing an audit row.
  Future<AuthorizationResult> authorizeOrRequireOverride({
    required Member? actor,
    required String permission,
    required String action,
    String? actionLabelAr,
    int? requestedDiscountBp,
    String? entityType,
    String? entityId,
    Map<String, Object?>? details,
    bool logIfAllowed = true,
  }) async {
    if (actor == null) {
      return AuthorizationResult.denied(messageAr: 'سجّل دخول بالـ PIN أولاً');
    }

    final mods = enabledModules();
    final requiredModule = moduleForPermission(permission);
    if (requiredModule == null || !mods.contains(requiredModule)) {
      return AuthorizationResult.denied(
        actor: actor,
        messageAr: 'هذه الميزة غير مفعّلة في باقة الشركة الحالية.',
      );
    }

    final allowed = await canMemberPerform(
      member: actor,
      permission: permission,
      requestedDiscountBp: requestedDiscountBp,
    );
    if (allowed) {
      SensitiveAuditEntry? entry;
      if (logIfAllowed) {
        entry = await recordAuditEvent(
          action: action,
          permission: permission,
          actor: actor,
          actionLabelAr: actionLabelAr,
          entityType: entityType,
          entityId: entityId,
          details: <String, Object?>{
            ...?details,
            'requestedDiscountBp': ?requestedDiscountBp,
          },
        );
      }
      return AuthorizationResult.allowed(actor: actor, auditEntry: entry);
    }

    final label =
        actionLabelAr ?? permissionMetaFor(permission)?.labelAr ?? action;
    final discountNote = requestedDiscountBp != null && requestedDiscountBp > 0
        ? ' (${formatDiscountBp(requestedDiscountBp)})'
        : '';
    return AuthorizationResult.needsManagerOverride(
      actor: actor,
      messageAr: 'يتطلب موافقة المدير بالـ PIN لتنفيذ: $label$discountNote',
    );
  }

  /// Verifies a Manager PIN Override offline without changing the active
  /// cashier session (`TAS2-36`).
  ///
  /// Enforces:
  /// 1. Approver is active and actually holds [permission] (and
  ///    [requestedDiscountBp] cap) under enabled modules.
  /// 2. Approver PIN matches via [MemberSessionService.verifyMemberPin]
  ///    (off-UI-thread `Isolate.run` + persistent 5-try / 5-minute lockout).
  /// 3. On success, appends an immutable [SensitiveAuditEntry] recording both
  ///    [actor] and [approverMemberId].
  Future<AuthorizationResult> verifyManagerOverride({
    required Member actor,
    required String approverMemberId,
    required String pin,
    required String permission,
    required String action,
    String? actionLabelAr,
    int? requestedDiscountBp,
    String? entityType,
    String? entityId,
    Map<String, Object?>? details,
    bool recordAudit = true,
  }) async {
    final approver = await sessionService.repository.findById(approverMemberId);
    if (approver == null || !approver.canLoginWithPin) {
      return AuthorizationResult.denied(
        actor: actor,
        messageAr: 'هذا المدير غير متاح للموافقة بالـ PIN.',
      );
    }

    final canApprove = await canMemberPerform(
      member: approver,
      permission: permission,
      requestedDiscountBp: requestedDiscountBp,
    );
    if (!canApprove) {
      return AuthorizationResult.denied(
        actor: actor,
        messageAr: 'المستخدم المختار لا يملك صلاحية اعتماد هذه العملية.',
      );
    }

    final pinResult = await sessionService.verifyMemberPin(
      memberId: approverMemberId,
      pin: pin,
    );
    if (!pinResult.isSuccess || pinResult.member == null) {
      return AuthorizationResult.denied(
        actor: actor,
        pinResult: pinResult,
        messageAr: pinResult.messageAr ?? 'رمز PIN غير صحيح.',
      );
    }

    final verifiedApprover = pinResult.member!;
    final verifiedAtMs = _now().toUtc().millisecondsSinceEpoch;
    final approvalParams = verifiedApprover.pinApprovalParams?.trim() ?? '';
    final approvalKeyB64 = approvalParams.isEmpty
        ? null
        : await _deriveApprovalKey(pin, approvalParams);
    final pinVerification = approvalKeyB64 == null
        ? null
        : ManagerPinVerification(
            approverMemberId: verifiedApprover.id,
            approverName: verifiedApprover.displayName,
            approvalKeyB64: approvalKeyB64,
            verifiedAtMs: verifiedAtMs,
            expiresAtMs: verifiedAtMs + kManagerApprovalTtlMs,
          );
    SensitiveAuditEntry? entry;
    if (recordAudit) {
      entry = await recordAuditEvent(
        action: action,
        permission: permission,
        actor: actor,
        approvedBy: verifiedApprover,
        actionLabelAr: actionLabelAr,
        entityType: entityType,
        entityId: entityId,
        details: <String, Object?>{
          ...?details,
          'requestedDiscountBp': ?requestedDiscountBp,
        },
      );
    }

    return AuthorizationResult.allowed(
      actor: actor,
      approvedBy: verifiedApprover,
      auditEntry: entry,
      pinVerification: pinVerification,
    );
  }

  /// Creates or updates a local role on an unactivated offline device,
  /// enforcing owner immutability, permission-catalog validation, and
  /// privilege-escalation prevention, then appends an audit log entry.
  ///
  /// Throws [StateError] when [deviceActivated] is `true` so activated devices
  /// cannot silently mutate reference data locally (`core-schema §1.6(a)`).
  Future<Role> saveLocalRole({
    required Member actor,
    required String name,
    required Iterable<String> permissions,
    required int maxDiscountBp,
    required bool deviceActivated,
    String? roleId,
    String? nameEn,
    Member? approvedBy,
  }) async {
    if (deviceActivated) {
      throw StateError(
        'الجهاز مفعّل — يتم تعديل الأدوار من لوحة الإدارة '
        'والمزامنة عبر الخادم.',
      );
    }

    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const FormatException('يرجى إدخال اسم الدور.');
    }
    if (maxDiscountBp < 0 || maxDiscountBp > 10000) {
      throw const FormatException('حد الخصم يجب أن يكون بين 0% و100%.');
    }

    final effectiveAuthorizer = approvedBy ?? actor;
    final hasAdminRoles = await canMemberPerform(
      member: effectiveAuthorizer,
      permission: AppPermission.adminRoles,
    );
    if (!hasAdminRoles) {
      throw StateError('لا تملك صلاحية تعديل الأدوار والصلاحيات.');
    }

    final existing = roleId == null
        ? null
        : await roleRepository.findById(roleId);
    final isOwnerRole = roleId == SystemRoleId.owner;
    if (isOwnerRole && effectiveAuthorizer.roleId != SystemRoleId.owner) {
      throw StateError('المالك فقط يمكنه تعديل دور المالك.');
    }

    final validPermissions = <String>{};
    if (!isOwnerRole) {
      for (final perm in permissions) {
        if (!AppPermission.all.contains(perm)) {
          throw FormatException('صلاحية غير معروفة: $perm');
        }
        validPermissions.add(perm);
      }

      if (effectiveAuthorizer.roleId != SystemRoleId.owner) {
        final authorizerRole = await roleForMember(effectiveAuthorizer);
        final held = authorizerRole?.permissions.toSet() ?? const <String>{};
        final authorizerCap = authorizerRole?.maxDiscountBp ?? 0;
        for (final perm in validPermissions) {
          if (!held.contains(perm)) {
            throw StateError('لا يمكنك منح صلاحية لا تملكها ($perm).');
          }
        }
        if (existing != null) {
          for (final perm in existing.permissions) {
            if (!held.contains(perm)) {
              throw StateError(
                'لا يمكنك تعديل دور يملك صلاحية أعلى من صلاحياتك ($perm).',
              );
            }
          }
          if (existing.maxDiscountBp > authorizerCap) {
            throw StateError(
              'لا يمكنك تعديل دور يملك حد خصم أعلى من حد دورك '
              '(${formatDiscountBp(authorizerCap)}).',
            );
          }
        }
        if (maxDiscountBp > authorizerCap) {
          throw StateError(
            'لا يمكنك منح حد خصم أعلى من حد دورك '
            '(${formatDiscountBp(authorizerCap)}).',
          );
        }
      }
    }

    final sortedPerms = validPermissions.toList()..sort();
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final effectiveId = existing?.id ?? roleId ?? _ulidFactory.next(nowMs);
    final isCreate = existing == null;

    final saved = Role(
      id: effectiveId,
      name: trimmedName,
      nameEn: nameEn ?? existing?.nameEn,
      isSystem: existing?.isSystem ?? SystemRoleId.isSystemId(effectiveId),
      permissions: List<String>.unmodifiable(sortedPerms),
      maxDiscountBp: isOwnerRole ? 10000 : maxDiscountBp,
      revision: existing == null ? 1 : existing.revision + 1,
      createdAtMs: existing?.createdAtMs ?? nowMs,
      updatedAtMs: nowMs,
    );

    await roleRepository.saveRole(saved);

    await recordAuditEvent(
      action: isCreate ? 'role.create' : 'role.update',
      permission: AppPermission.adminRoles,
      actor: actor,
      approvedBy: approvedBy,
      actionLabelAr: isCreate
          ? 'إنشاء دور: ${saved.name}'
          : 'تعديل دور: ${saved.name}',
      entityType: 'role',
      entityId: saved.id,
      details: <String, Object?>{
        'roleName': saved.name,
        'permissionCount': saved.isOwner
            ? AppPermission.all.length
            : saved.permissions.length,
        'maxDiscountBp': saved.maxDiscountBp,
        if (existing != null) 'previousName': existing.name,
        if (existing != null)
          'previousPermissionCount': existing.permissions.length,
        if (existing != null) 'previousMaxDiscountBp': existing.maxDiscountBp,
      },
    );

    return saved;
  }

  /// Appends an immutable [SensitiveAuditEntry] with a monotonic ULID and
  /// `Africa/Cairo` business day (`yyyyMMdd`).
  Future<SensitiveAuditEntry> recordAuditEvent({
    required String action,
    required String permission,
    required Member actor,
    Member? approvedBy,
    String? actionLabelAr,
    String? entityType,
    String? entityId,
    Map<String, Object?>? details,
  }) async {
    final nowUtc = _now().toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final mergedDetails = <String, Object?>{
      ...?details,
      'actionLabelAr': ?actionLabelAr,
    };
    final entry = SensitiveAuditEntry(
      id: _ulidFactory.next(nowMs),
      action: action,
      permission: permission,
      actorMemberId: actor.id,
      actorName: actor.displayName,
      approvedByMemberId: approvedBy?.id,
      approvedByName: approvedBy?.displayName,
      entityType: entityType,
      entityId: entityId,
      details: mergedDetails.isEmpty
          ? null
          : Map<String, Object?>.unmodifiable(mergedDetails),
      occurredAtMs: nowMs,
      businessDay: cairoBusinessDay(nowUtc),
    );
    await auditRepository.append(entry);
    return entry;
  }
}
