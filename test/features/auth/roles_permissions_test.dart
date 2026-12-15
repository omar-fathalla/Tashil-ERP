import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/authorization_service.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/drift_member_store.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart'
    show lowStockProvider, pendingSyncCountProvider;
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';
import 'package:tashil_erp/features/auth/presentation/roles_permissions_screen.dart';
import 'package:tashil_erp/features/home/home_screen.dart';

const String _ownerId = '01J00000000000000000000001';
const String _managerId = '01J00000000000000000000002';
const String _cashierId = '01J00000000000000000000003';
const String _companyId = '01J00000000000000000000010';
const String _branchId = '01J00000000000000000000020';
const String _deviceId = '01J00000000000000000000030';

final DateTime _baseTime = DateTime.utc(2026, 12, 15, 10, 30);

Future<bool> _syncVerifyPin(String pin, String encodedHash) async =>
    verifyPin(pin, encodedHash);

Future<String> _syncHashPin(
  String pin, {
  int iterations = kDefaultPinIterations,
}) async => hashPin(pin, iterations: iterations);

List<Member> _sampleMembers() => <Member>[
  Member(
    id: _ownerId,
    displayName: 'أحمد علي',
    roleId: SystemRoleId.owner,
    pinHash: hashPin('1234', iterations: kMinPinIterations),
    status: MemberStatus.active,
    createdAtMs: _baseTime.millisecondsSinceEpoch,
    updatedAtMs: _baseTime.millisecondsSinceEpoch,
  ),
  Member(
    id: _managerId,
    displayName: 'خالد حسن',
    roleId: SystemRoleId.manager,
    pinHash: hashPin('2468', iterations: kMinPinIterations),
    status: MemberStatus.active,
    createdAtMs: _baseTime.millisecondsSinceEpoch,
    updatedAtMs: _baseTime.millisecondsSinceEpoch,
  ),
  Member(
    id: _cashierId,
    displayName: 'سارة محمود',
    roleId: SystemRoleId.cashier,
    pinHash: hashPin('5678', iterations: kMinPinIterations),
    status: MemberStatus.active,
    createdAtMs: _baseTime.millisecondsSinceEpoch,
    updatedAtMs: _baseTime.millisecondsSinceEpoch,
  ),
];

Widget _wrapSunmiApp({
  required Widget child,
  required List<Member> members,
  RoleRepository? roleRepository,
  SensitiveAuditRepository? auditRepository,
  PinLockoutStore? lockoutStore,
  DeviceIdentity? activatedDevice,
  Set<String>? enabledModules,
  DateTime Function()? clock,
  Member? signedInMember,
}) {
  return ProviderScope(
    overrides: [
      clockProvider.overrideWithValue(clock ?? () => _baseTime),
      memberRepositoryProvider.overrideWithValue(
        InMemoryMemberRepository(members),
      ),
      pinLockoutStoreProvider.overrideWithValue(
        lockoutStore ?? InMemoryPinLockoutStore(),
      ),
      roleRepositoryProvider.overrideWithValue(
        roleRepository ??
            InMemoryRoleRepository(null, clock ?? () => _baseTime),
      ),
      sensitiveAuditRepositoryProvider.overrideWithValue(
        auditRepository ?? InMemorySensitiveAuditRepository(),
      ),
      initialDeviceIdentityProvider.overrideWithValue(activatedDevice),
      if (enabledModules != null)
        enabledModulesProvider.overrideWithValue(enabledModules),
      pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
      pinVerifierProvider.overrideWithValue(_syncVerifyPin),
      pinHasherProvider.overrideWithValue(_syncHashPin),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      builder: (context, widget) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: const Size(360, 740)),
        child: widget!,
      ),
      home: _BootstrapSession(signedInMember: signedInMember, child: child),
    ),
  );
}

class _BootstrapSession extends ConsumerStatefulWidget {
  const new({required this.child, this.signedInMember});

  final Widget child;
  final Member? signedInMember;

  @override
  ConsumerState<_BootstrapSession> createState() => _BootstrapSessionState();
}

class _BootstrapSessionState extends ConsumerState<_BootstrapSession> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(Future<void>.microtask(_init));
  }

  Future<void> _init() async {
    final notifier = ref.read(memberSessionProvider.notifier);
    await notifier.loadMembers();
    final target = widget.signedInMember;
    if (target != null) {
      await notifier.selectMember(target.id);
      final pin = switch (target.id) {
        _ownerId => '1234',
        _managerId => '2468',
        _cashierId => '5678',
        _ => '1234',
      };
      await notifier.submitPin(pin);
    }
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: SizedBox.shrink());
    }
    return widget.child;
  }
}

void main() {
  group('Permissions catalog & discount math (TAS2-36)', () {
    test('catalog covers every canonical permission with valid module', () {
      final catalogCodes = kPermissionCatalog.map((m) => m.code).toSet();
      expect(catalogCodes, equals(AppPermission.all));
      expect(kPermissionCatalog.length, equals(AppPermission.all.length));
      for (final meta in kPermissionCatalog) {
        expect(moduleForPermission(meta.code), equals(meta.module));
        expect(meta.labelAr.trim(), isNotEmpty);
        expect(permissionMetaFor(meta.code)?.code, equals(meta.code));
      }
      expect(kSystemRoles.map((r) => r.id).toList(), equals(SystemRoleId.all));
    });

    test('computeDiscountBp uses exact integer ceiling (zero double)', () {
      expect(
        computeDiscountBp(subTotalPiastres: 10000, discountPiastres: 0),
        0,
      );
      expect(
        computeDiscountBp(subTotalPiastres: 10000, discountPiastres: 1000),
        1000,
      );
      // 1001 / 10000 = 10.01% -> must be 1001 bp, never rounded down to 1000.
      expect(
        computeDiscountBp(subTotalPiastres: 10000, discountPiastres: 1001),
        1001,
      );
      // Tiny non-zero discount (1 piastre on 10,000 EGP) -> 1 bp, never 0.
      expect(
        computeDiscountBp(subTotalPiastres: 1000000, discountPiastres: 1),
        1,
      );
      expect(formatDiscountBp(0), '0%');
      expect(formatDiscountBp(1000), '10%');
      expect(formatDiscountBp(1250), '12.5%');
      expect(formatDiscountBp(1005), '10.05%');
    });

    test('hasDiscountPermission enforces role cap and module gating', () {
      expect(
        hasDiscountPermission(
          roleId: SystemRoleId.cashier,
          rolePermissions: const [AppPermission.posDiscount],
          maxDiscountBp: 1000,
          enabledModules: AppModule.all,
          requestedDiscountBp: 1000,
        ),
        isTrue,
      );
      expect(
        hasDiscountPermission(
          roleId: SystemRoleId.cashier,
          rolePermissions: const [AppPermission.posDiscount],
          maxDiscountBp: 1000,
          enabledModules: AppModule.all,
          requestedDiscountBp: 1001,
        ),
        isFalse,
      );
      expect(
        hasDiscountPermission(
          roleId: SystemRoleId.owner,
          rolePermissions: const <String>[],
          maxDiscountBp: 0,
          enabledModules: AppModule.all,
          requestedDiscountBp: 5000,
        ),
        isTrue,
      );
      // Disabled `pos` module blocks even owner.
      expect(
        hasDiscountPermission(
          roleId: SystemRoleId.owner,
          rolePermissions: const <String>[],
          maxDiscountBp: 10000,
          enabledModules: const <String>[AppModule.core, AppModule.syncAdmin],
          requestedDiscountBp: 500,
        ),
        isFalse,
      );
    });

    test('cairoBusinessDay handles UTC+2 winter and UTC+3 summer midnight', () {
      // 2026-12-15 22:30 UTC == 2026-12-16 00:30 Africa/Cairo (EET UTC+2).
      expect(cairoBusinessDay(DateTime.utc(2026, 12, 15, 22, 30)), '20261216');
      // 2026-07-10 21:30 UTC == 2026-07-11 00:30 Africa/Cairo (EEST UTC+3).
      expect(cairoBusinessDay(DateTime.utc(2026, 7, 10, 21, 30)), '20260711');
      expect(
        formatCairoTimestamp(
          DateTime.utc(2026, 12, 15, 10, 30).millisecondsSinceEpoch,
        ),
        '2026-12-15 12:30',
      );
    });
  });

  group('Drift persistence & v2 -> v3 migration (TAS2-36)', () {
    test('DriftRoleRepository & DriftSensitiveAuditRepository persist across '
        'restarts', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final roleRepo1 = DriftRoleRepository(db, now: () => _baseTime);
      final seeded = await roleRepo1.listRoles();
      expect(seeded.map((r) => r.id), equals(SystemRoleId.all));

      final cashier = await roleRepo1.findById(SystemRoleId.cashier);
      expect(cashier, isNotNull);
      await roleRepo1.saveRole(
        cashier!.copyWith(
          permissions: const <String>[
            AppPermission.posSell,
            AppPermission.posDiscount,
          ],
          maxDiscountBp: 1000,
          revision: 2,
          updatedAtMs: _baseTime.millisecondsSinceEpoch + 1000,
        ),
      );

      final auditRepo1 = DriftSensitiveAuditRepository(
        db,
        branchId: () => _branchId,
        deviceId: () => _deviceId,
        now: () => _baseTime,
      );
      final auditId = UlidFactory().next(_baseTime.millisecondsSinceEpoch);
      await auditRepo1.append(
        SensitiveAuditEntry(
          id: auditId,
          action: 'sale.cancel',
          permission: AppPermission.posCancel,
          actorMemberId: _cashierId,
          actorName: 'سارة محمود',
          approvedByMemberId: _managerId,
          approvedByName: 'خالد حسن',
          entityType: 'sale',
          entityId: 'D1-20261215-0001',
          occurredAtMs: _baseTime.millisecondsSinceEpoch,
          businessDay: '20261215',
        ),
      );

      // Verify DocumentColumns + atomic sync_outbox row were written together.
      final docRows = await db.select(db.sensitiveAuditLogs).get();
      expect(docRows, hasLength(1));
      final doc = docRows.single;
      expect(doc.id, auditId);
      expect(doc.branchId, _branchId);
      expect(doc.deviceId, _deviceId);
      expect(doc.createdBy, _cashierId);
      expect(doc.syncStatus, 'pending');
      expect(doc.payloadHash, hasLength(64));

      final outboxRows = await db.select(db.syncOutbox).get();
      expect(outboxRows, hasLength(1));
      final outbox = outboxRows.single;
      expect(outbox.id, doc.deviceSeq);
      expect(outbox.entityType, EntityType.auditLog);
      expect(outbox.entityUuid, auditId);
      expect(outbox.operation, OutboxOperation.create);
      expect(sha256Hex(outbox.payloadJson), doc.payloadHash);

      // Re-instantiate repositories over the same SQLite database (cold start).
      final roleRepo2 = DriftRoleRepository(db, now: () => _baseTime);
      final reloadedCashier = await roleRepo2.findById(SystemRoleId.cashier);
      expect(reloadedCashier?.maxDiscountBp, 1000);
      expect(reloadedCashier?.permissions, contains(AppPermission.posDiscount));

      final auditRepo2 = DriftSensitiveAuditRepository(
        db,
        branchId: () => _branchId,
        deviceId: () => _deviceId,
        now: () => _baseTime,
      );
      final logs = await auditRepo2.listRecent(onlyManagerOverrides: true);
      expect(logs, hasLength(1));
      expect(logs.first.actorMemberId, _cashierId);
      expect(logs.first.approvedByMemberId, _managerId);
      expect(logs.first.usedManagerOverride, isTrue);
    });

    test('migrates existing v2 database to v3 without losing data', () async {
      final raw = NativeDatabase.memory(
        setup: (db) {
          db
            ..execute('PRAGMA user_version = 2;')
            ..execute('''
              CREATE TABLE local_members (
                id TEXT NOT NULL PRIMARY KEY,
                uid TEXT,
                display_name TEXT NOT NULL,
                phone TEXT,
                role_id TEXT NOT NULL,
                branch_ids_json TEXT NOT NULL DEFAULT '[]',
                pin_hash TEXT,
                status TEXT NOT NULL DEFAULT 'active',
                revision INTEGER NOT NULL DEFAULT 1,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL,
                deleted_at_ms INTEGER
              );
            ''')
            ..execute('''
              INSERT INTO local_members (id, display_name, role_id, created_at_ms, updated_at_ms)
              VALUES ('$_ownerId', 'أحمد علي', 'owner', 1700000000000, 1700000000000);
            ''')
            ..execute('''
              CREATE TABLE pin_lockouts (
                member_id TEXT NOT NULL PRIMARY KEY,
                failed_attempts INTEGER NOT NULL DEFAULT 0,
                locked_until_ms INTEGER
              );
            ''')
            ..execute('''
              CREATE TABLE sync_outbox (
                id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
                entity_type TEXT NOT NULL,
                entity_uuid TEXT NOT NULL,
                operation TEXT NOT NULL,
                payload_json TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'pending',
                attempts INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                created_at INTEGER NOT NULL
              );
            ''');
        },
      );

      final db = AppDatabase(raw);
      addTearDown(db.close);

      final roleRepo = DriftRoleRepository(db, now: () => _baseTime);
      final roles = await roleRepo.listRoles();
      expect(roles.length, 5);

      final memberRepo = DriftMemberRepository(db);
      final owner = await memberRepo.findById(_ownerId);
      expect(owner?.displayName, 'أحمد علي');

      final auditRepo = DriftSensitiveAuditRepository(db);
      await auditRepo.append(
        SensitiveAuditEntry(
          id: UlidFactory().next(_baseTime.millisecondsSinceEpoch),
          action: 'role.update',
          permission: AppPermission.adminRoles,
          actorMemberId: _ownerId,
          actorName: 'أحمد علي',
          occurredAtMs: _baseTime.millisecondsSinceEpoch,
          businessDay: '20261215',
        ),
      );
      expect((await auditRepo.listRecent()).length, 1);
    });
  });

  group('AuthorizationService & Manager PIN Override (TAS2-36)', () {
    test('enforces permissions, discount caps, manager override & persistent '
        '5-try lockout', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      var now = _baseTime;
      final members = _sampleMembers();
      final memberRepo = DriftMemberRepository(db);
      for (final m in members) {
        await memberRepo.saveMember(m);
      }
      final lockoutStore = DriftPinLockoutStore(db);
      final roleRepo = DriftRoleRepository(db, now: () => now);
      final auditRepo = DriftSensitiveAuditRepository(db);
      final sessionService = MemberSessionService(
        repository: memberRepo,
        lockoutStore: lockoutStore,
        now: () => now,
        hashIterations: kMinPinIterations,
      );
      final authService = AuthorizationService(
        roleRepository: roleRepo,
        auditRepository: auditRepo,
        sessionService: sessionService,
        enabledModules: () => AppModule.all,
        now: () => now,
      );

      final cashier = members[2];
      final manager = members[1];

      // Cashier lacks `pos.cancel` -> requires manager override.
      final cancelDecision = await authService.authorizeOrRequireOverride(
        actor: cashier,
        permission: AppPermission.posCancel,
        action: 'sale.cancel',
      );
      expect(cancelDecision.requiresOverride, isTrue);

      // Eligible approvers include owner + manager, NOT cashier.
      final approvers = await authService.listEligibleApprovers(
        permission: AppPermission.posCancel,
      );
      expect(approvers.map((m) => m.id), containsAll([_ownerId, _managerId]));
      expect(approvers.map((m) => m.id), isNot(contains(_cashierId)));

      // Defense-in-depth: cashier cannot approve their own override even with
      // their valid PIN.
      final selfApprove = await authService.verifyManagerOverride(
        actor: cashier,
        approverMemberId: cashier.id,
        pin: '5678',
        permission: AppPermission.posCancel,
        action: 'sale.cancel',
      );
      expect(selfApprove.isAllowed, isFalse);

      // 5 wrong manager PINs lock out the manager persistently for 5 minutes.
      for (var i = 0; i < kMaxFailedPinAttempts; i++) {
        final bad = await authService.verifyManagerOverride(
          actor: cashier,
          approverMemberId: manager.id,
          pin: '9999',
          permission: AppPermission.posCancel,
          action: 'sale.cancel',
        );
        expect(bad.isAllowed, isFalse);
        if (i == kMaxFailedPinAttempts - 1) {
          expect(bad.pinResult?.isLocked, isTrue);
        }
      }

      // Even correct manager PIN is rejected while locked out.
      final whileLocked = await authService.verifyManagerOverride(
        actor: cashier,
        approverMemberId: manager.id,
        pin: '2468',
        permission: AppPermission.posCancel,
        action: 'sale.cancel',
      );
      expect(whileLocked.isAllowed, isFalse);
      expect(whileLocked.pinResult?.isLocked, isTrue);

      // Advance clock past 5-minute lockout -> valid manager PIN succeeds.
      now = now.add(kPinLockoutDuration + const Duration(seconds: 1));
      final approved = await authService.verifyManagerOverride(
        actor: cashier,
        approverMemberId: manager.id,
        pin: '2468',
        permission: AppPermission.posCancel,
        action: 'sale.cancel',
        entityType: 'sale',
        entityId: 'D1-20261215-0009',
      );
      expect(approved.isAllowed, isTrue);
      expect(approved.usedManagerOverride, isTrue);
      expect(approved.approvedBy?.id, _managerId);
      expect(approved.auditEntry?.actorMemberId, _cashierId);
      expect(approved.auditEntry?.approvedByMemberId, _managerId);

      // Audit log recorded ONLY the successful approval, never failed tries.
      final entries = await auditRepo.listRecent();
      expect(entries, hasLength(1));
      expect(entries.first.entityId, 'D1-20261215-0009');
    });

    test('saveLocalRole enforces owner immutability, escalation guard, and '
        'activated-device read-only guard', () async {
      final members = _sampleMembers();
      final roleRepo = InMemoryRoleRepository(null, () => _baseTime);
      final auditRepo = InMemorySensitiveAuditRepository();
      final sessionService = MemberSessionService(
        repository: InMemoryMemberRepository(members),
        lockoutStore: InMemoryPinLockoutStore(),
        now: () => _baseTime,
        hashIterations: kMinPinIterations,
      );
      final authService = AuthorizationService(
        roleRepository: roleRepo,
        auditRepository: auditRepo,
        sessionService: sessionService,
        enabledModules: () => AppModule.all,
        now: () => _baseTime,
      );

      final owner = members[0];
      final manager = members[1];

      // Activated device blocks silent local mutation.
      await expectLater(
        () => authService.saveLocalRole(
          actor: owner,
          name: 'مشرف',
          permissions: const [AppPermission.posSell],
          maxDiscountBp: 500,
          deviceActivated: true,
        ),
        throwsStateError,
      );

      // Manager lacks `admin.roles` -> rejected.
      await expectLater(
        () => authService.saveLocalRole(
          actor: manager,
          name: 'مشرف',
          permissions: const [AppPermission.posSell],
          maxDiscountBp: 500,
          deviceActivated: false,
        ),
        throwsStateError,
      );

      // Owner creates custom supervisor role with ULID + logs `role.create`.
      final created = await authService.saveLocalRole(
        actor: owner,
        name: 'مشرف وردية',
        permissions: const [
          AppPermission.posSell,
          AppPermission.posDiscount,
          AppPermission.posCancel,
        ],
        maxDiscountBp: 1500,
        deviceActivated: false,
      );
      expect(isValidUlid(created.id), isTrue);
      expect(created.isSystem, isFalse);
      expect(created.maxDiscountBp, 1500);

      // Owner role rename keeps permissions=[] and maxDiscountBp=10000.
      final renamedOwner = await authService.saveLocalRole(
        actor: owner,
        roleId: SystemRoleId.owner,
        name: 'صاحب المحل',
        permissions: const [AppPermission.posSell],
        maxDiscountBp: 0,
        deviceActivated: false,
      );
      expect(renamedOwner.permissions, isEmpty);
      expect(renamedOwner.maxDiscountBp, 10000);

      // Non-owner with `admin.roles` and 5% cap (500 bp) cannot escalate
      // discount cap above 500 bp for self or another role.
      final supervisorRole = await authService.saveLocalRole(
        actor: owner,
        name: 'مشرف محدود',
        permissions: const [
          AppPermission.adminRoles,
          AppPermission.posSell,
          AppPermission.posDiscount,
        ],
        maxDiscountBp: 500,
        deviceActivated: false,
      );
      final supervisor = Member(
        id: '01J00000000000000000000009',
        displayName: 'مشرف 5%',
        roleId: supervisorRole.id,
        pinHash: hashPin('3333', iterations: kMinPinIterations),
        status: MemberStatus.active,
        createdAtMs: _baseTime.millisecondsSinceEpoch,
        updatedAtMs: _baseTime.millisecondsSinceEpoch,
      );

      // Escalating own role to 10000 bp is blocked.
      await expectLater(
        () => authService.saveLocalRole(
          actor: supervisor,
          roleId: supervisorRole.id,
          name: 'مشرف محدود',
          permissions: const [
            AppPermission.adminRoles,
            AppPermission.posSell,
            AppPermission.posDiscount,
          ],
          maxDiscountBp: 10000,
          deviceActivated: false,
        ),
        throwsStateError,
      );

      // Escalating another role above 500 bp is blocked.
      await expectLater(
        () => authService.saveLocalRole(
          actor: supervisor,
          roleId: SystemRoleId.cashier,
          name: 'كاشير',
          permissions: const [AppPermission.posSell, AppPermission.posDiscount],
          maxDiscountBp: 1000,
          deviceActivated: false,
        ),
        throwsStateError,
      );

      // Setting a new role within 500 bp cap succeeds.
      final subCashier = await authService.saveLocalRole(
        actor: supervisor,
        name: 'كاشير 5%',
        permissions: const [AppPermission.posSell, AppPermission.posDiscount],
        maxDiscountBp: 500,
        deviceActivated: false,
      );
      expect(subCashier.maxDiscountBp, 500);

      final logs = await auditRepo.listRecent();
      expect(logs, hasLength(4));
      expect(
        logs.map((e) => e.action),
        containsAll(['role.create', 'role.update']),
      );
    });
  });

  group('RolesPermissionsScreen & ManagerPinOverrideDialog widgets '
      '(360dp RTL, TAS2-36)', () {
    testWidgets('cashier discount above cap triggers Manager PIN Override, '
        'keeps cashier signed in, and logs in Audit tab', (tester) async {
      final members = _sampleMembers();
      final roleRepo = InMemoryRoleRepository(null, () => _baseTime);
      final auditRepo = InMemorySensitiveAuditRepository();
      AuthorizationResult? lastDecision;

      await tester.pumpWidget(
        _wrapSunmiApp(
          members: members,
          roleRepository: roleRepo,
          auditRepository: auditRepo,
          signedInMember: members[2], // Cashier
          child: Consumer(
            builder: (context, ref, _) {
              final active = ref.watch(memberSessionProvider).activeMember;
              return Scaffold(
                body: Column(
                  children: [
                    Text('active:${active?.id ?? 'none'}'),
                    FilledButton(
                      key: const Key('trigger_discount_button'),
                      onPressed: () async {
                        lastDecision = await authorizeSensitiveAction(
                          context,
                          ref,
                          permission: AppPermission.posDiscount,
                          action: 'sale.discount',
                          actionLabelAr: 'خصم 25% على الفاتورة',
                          requestedDiscountBp: 2500,
                          entityType: 'sale',
                          entityId: 'D1-20261215-0042',
                        );
                      },
                      child: const Text('تطبيق خصم 25%'),
                    ),
                    FilledButton(
                      key: const Key('open_audit_button'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const RolesPermissionsScreen(
                            initialTab: RolesPermissionsTab.audit,
                          ),
                        ),
                      ),
                      child: const Text('سجل العمليات'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('active:$_cashierId'), findsOneWidget);

      await tester.tap(find.byKey(const Key('trigger_discount_button')));
      await tester.pumpAndSettle();

      // Manager PIN Override dialog opens with eligible managers only.
      expect(
        find.byKey(const Key('manager_pin_override_dialog')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('override_approver_$_ownerId')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('override_approver_$_managerId')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('override_approver_$_cashierId')),
        findsNothing,
      );

      // Select manager and enter wrong PIN first.
      await tester.tap(find.byKey(const Key('override_approver_$_managerId')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('override_pin_field')),
        '0000',
      );
      await tester.tap(find.byKey(const Key('override_confirm_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('متبقي 4'), findsOneWidget);

      // Enter correct manager PIN (`2468`) -> approves & closes dialog.
      await tester.enterText(
        find.byKey(const Key('override_pin_field')),
        '2468',
      );
      await tester.tap(find.byKey(const Key('override_confirm_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('manager_pin_override_dialog')),
        findsNothing,
      );
      expect(lastDecision?.isAllowed, isTrue);
      expect(lastDecision?.usedManagerOverride, isTrue);
      expect(lastDecision?.approvedBy?.id, _managerId);

      // Cashier remains signed in (never silently switched to manager).
      expect(find.text('active:$_cashierId'), findsOneWidget);

      // Open Audit Log screen -> entry visible with approver badge.
      await tester.tap(find.byKey(const Key('open_audit_button')));
      await tester.pumpAndSettle();
      expect(find.text('خصم 25% على الفاتورة'), findsOneWidget);
      expect(find.textContaining('خالد حسن'), findsOneWidget);
      expect(find.textContaining('سارة محمود'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('RolesPermissionsScreen edits cashier role permissions + '
        'discount cap and logs a single role.update entry', (tester) async {
      final members = _sampleMembers();
      final roleRepo = InMemoryRoleRepository(null, () => _baseTime);
      final auditRepo = InMemorySensitiveAuditRepository();

      await tester.pumpWidget(
        _wrapSunmiApp(
          members: members,
          roleRepository: roleRepo,
          auditRepository: auditRepo,
          signedInMember: members[0], // Owner
          child: const RolesPermissionsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // All 5 canonical system roles listed.
      for (final id in SystemRoleId.all) {
        expect(find.byKey(Key('role_card_$id')), findsOneWidget);
      }

      // Open cashier role editor.
      await tester.tap(find.byKey(const Key('role_card_cashier')));
      await tester.pumpAndSettle();

      // Enable `pos.discount` (auto-defaults to 10% = 1000 bp) and select 15%.
      final editorScrollable = find.byType(Scrollable).last;
      final discountSwitch = find.byKey(
        const Key('perm_switch_${AppPermission.posDiscount}'),
      );
      await tester.scrollUntilVisible(
        discountSwitch,
        200,
        scrollable: editorScrollable,
      );
      await tester.tap(discountSwitch);
      await tester.pumpAndSettle();

      final cap1500 = find.byKey(const Key('discount_cap_1500'));
      await tester.drag(editorScrollable, const Offset(0, 400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(cap1500);
      await tester.pumpAndSettle();
      await tester.tap(cap1500);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('role_editor_save_button')));
      await tester.pumpAndSettle();

      final updated = await roleRepo.findById(SystemRoleId.cashier);
      expect(updated?.permissions, contains(AppPermission.posDiscount));
      expect(updated?.maxDiscountBp, 1500);

      final logs = await auditRepo.listRecent();
      expect(logs, hasLength(1));
      expect(logs.first.action, 'role.update');
      expect(logs.first.entityId, SystemRoleId.cashier);
      expect(tester.takeException(), isNull);
    });

    testWidgets('activated device shows read-only banner and hides add-role '
        'FAB when no online saver is attached', (tester) async {
      final members = _sampleMembers();
      final activated = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: _baseTime.millisecondsSinceEpoch,
      );

      await tester.pumpWidget(
        _wrapSunmiApp(
          members: members,
          signedInMember: members[0],
          activatedDevice: activated,
          child: const RolesPermissionsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('roles_activated_readonly_banner')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('add_role_fab')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('creates custom role via FAB, switches to audit tab, toggles '
        'override filters, and supports owner editor + disabled modules', (
      tester,
    ) async {
      final members = _sampleMembers();
      final roleRepo = InMemoryRoleRepository(null, () => _baseTime);
      final auditRepo = InMemorySensitiveAuditRepository();

      await tester.pumpWidget(
        _wrapSunmiApp(
          members: members,
          roleRepository: roleRepo,
          auditRepository: auditRepo,
          signedInMember: members[0], // Owner
          enabledModules: const <String>{
            AppModule.core,
            AppModule.syncAdmin,
            AppModule.products,
            AppModule.inventory,
            AppModule.cashShifts,
            AppModule.pos,
          },
          child: const RolesPermissionsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Open owner role editor -> full-access banner shown, switches locked.
      await tester.tap(find.byKey(const Key('role_card_owner')));
      await tester.pumpAndSettle();
      expect(find.textContaining('المالك يملك جميع الصلاحيات'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // Create custom role via FAB.
      await tester.tap(find.byKey(const Key('add_role_fab')));
      await tester.pumpAndSettle();

      // Blank name shows validation error.
      await tester.tap(find.byKey(const Key('role_editor_save_button')));
      await tester.pumpAndSettle();
      expect(find.text('يرجى إدخال اسم الدور.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('role_name_field')),
        'مشرف مبيعات',
      );
      final editorScrollable = find.byType(Scrollable).last;
      final cancelSwitch = find.byKey(
        const Key('perm_switch_${AppPermission.posCancel}'),
      );
      await tester.drag(editorScrollable, const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(cancelSwitch);
      await tester.pumpAndSettle();
      await tester.tap(cancelSwitch);
      await tester.pumpAndSettle();

      // Disabled module shows Arabic label further down the list.
      await tester.drag(editorScrollable, const Offset(0, -800));
      await tester.pumpAndSettle();
      expect(find.text('الموديول غير مفعّل'), findsWidgets);

      await tester.tap(find.byKey(const Key('role_editor_save_button')));
      await tester.pumpAndSettle();

      final allRoles = await roleRepo.listRoles();
      expect(allRoles.any((r) => r.name == 'مشرف مبيعات'), isTrue);

      // Switch to Audit tab via SegmentedButton and test filter chips.
      await tester.tap(find.text('سجل العمليات'));
      await tester.pumpAndSettle();
      expect(find.textContaining('مشرف مبيعات'), findsOneWidget);

      // Toggle to Manager Overrides only -> empty state shown since owner acted
      // directly.
      await tester.tap(find.byKey(const Key('audit_filter_overrides')));
      await tester.pumpAndSettle();
      expect(find.text('لا توجد موافقات مدير مسجّلة حتى الآن'), findsOneWidget);

      // Back to all entries.
      await tester.tap(find.byKey(const Key('audit_filter_all')));
      await tester.pumpAndSettle();
      expect(find.textContaining('مشرف مبيعات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cashier saving a role triggers Manager PIN Override and '
        'records exactly one role.update audit entry with approver', (
      tester,
    ) async {
      final members = _sampleMembers();
      final roleRepo = InMemoryRoleRepository(null, () => _baseTime);
      final auditRepo = InMemorySensitiveAuditRepository();

      await tester.pumpWidget(
        _wrapSunmiApp(
          members: members,
          roleRepository: roleRepo,
          auditRepository: auditRepo,
          signedInMember: members[2], // Cashier
          child: const RolesPermissionsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('role_card_storekeeper')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('role_editor_save_button')));
      await tester.pumpAndSettle();

      // Only owner holds `admin.roles` by default.
      expect(
        find.byKey(const Key('manager_pin_override_dialog')),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(const Key('override_pin_field')), '12');
      await tester.tap(find.byKey(const Key('override_confirm_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 إلى 6 أرقام'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('override_pin_field')),
        '1234',
      );
      await tester.tap(find.byKey(const Key('override_confirm_button')));
      await tester.pumpAndSettle();

      final logs = await auditRepo.listRecent();
      expect(logs, hasLength(1));
      expect(logs.first.action, 'role.update');
      expect(logs.first.actorMemberId, _cashierId);
      expect(logs.first.approvedByMemberId, _ownerId);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ManagerPinOverrideDialog shows no-approvers state and cancel '
        'button', (tester) async {
      final cashierOnly = <Member>[_sampleMembers()[2]];

      await tester.pumpWidget(
        _wrapSunmiApp(
          members: cashierOnly,
          signedInMember: cashierOnly.first,
          child: Scaffold(
            body: Center(
              child: ManagerPinOverrideDialog(
                actor: cashierOnly.first,
                permission: AppPermission.adminSettings,
                action: 'settings.update',
                actionLabelAr: 'تعديل الإعدادات',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('override_no_approvers_card')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('override_cancel_button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('online saver delegates role edits on activated device', (
      tester,
    ) async {
      var savedOnline = false;
      final members = _sampleMembers();
      final activated = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: _baseTime.millisecondsSinceEpoch,
      );
      await tester.pumpWidget(
        _wrapSunmiApp(
          members: members,
          signedInMember: members[0],
          activatedDevice: activated,
          child: RolesPermissionsScreen(
            onSaveRoleOnline:
                ({
                  required name,
                  required permissions,
                  required maxDiscountBp,
                  roleId,
                }) async {
                  savedOnline = true;
                },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('role_card_cashier')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('role_editor_save_button')));
      await tester.pumpAndSettle();
      expect(savedOnline, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('HomeScreen navigates to RolesPermissionsScreen and '
        'activeMemberRoleProvider resolves signed-in role', (tester) async {
      final members = _sampleMembers();
      Role? resolvedRole;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            clockProvider.overrideWithValue(() => _baseTime),
            lowStockProvider.overrideWithValue(const AsyncData(<Product>[])),
            pendingSyncCountProvider.overrideWithValue(const AsyncData(0)),
            memberRepositoryProvider.overrideWithValue(
              InMemoryMemberRepository(members),
            ),
            pinLockoutStoreProvider.overrideWithValue(
              InMemoryPinLockoutStore(),
            ),
            roleRepositoryProvider.overrideWithValue(
              InMemoryRoleRepository(null, () => _baseTime),
            ),
            sensitiveAuditRepositoryProvider.overrideWithValue(
              InMemorySensitiveAuditRepository(),
            ),
            pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
            pinVerifierProvider.overrideWithValue(_syncVerifyPin),
            pinHasherProvider.overrideWithValue(_syncHashPin),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: _BootstrapSession(
              signedInMember: members[1], // Manager
              child: Consumer(
                builder: (context, ref, _) {
                  resolvedRole = ref.watch(activeMemberRoleProvider).value;
                  return const HomeScreen();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(resolvedRole?.id, SystemRoleId.manager);
      expect(
        find.byKey(const Key('home_roles_permissions_tile')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('home_roles_permissions_tile')));
      await tester.pumpAndSettle();
      expect(find.text('الأدوار والصلاحيات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('covers AppModule labels, SensitiveAuditEntry action labels, and '
        'authorizeOrRequireOverride edge cases', () async {
      for (final mod in AppModule.all) {
        expect(AppModule.labelAr(mod), isNotEmpty);
      }
      expect(AppModule.labelAr('custom_mod'), 'custom_mod');
      expect(permissionMetaFor('unknown.perm'), isNull);

      for (final action in const <String>[
        'role.create',
        'role.update',
        'device.deactivate',
        'sale.cancel',
        'sale.refund',
        'sale.price_override',
        'sale.discount',
        'inventory.adjust',
        'custom.action',
      ]) {
        final entry = SensitiveAuditEntry(
          id: '01J00000000000000000000099',
          action: action,
          permission: AppPermission.posCancel,
          actorMemberId: _ownerId,
          actorName: 'أحمد',
          occurredAtMs: _baseTime.millisecondsSinceEpoch,
          businessDay: '20261215',
        );
        expect(entry.actionLabelAr, isNotEmpty);
      }

      final members = _sampleMembers();
      final authService = AuthorizationService(
        roleRepository: InMemoryRoleRepository(null, () => _baseTime),
        auditRepository: InMemorySensitiveAuditRepository(),
        sessionService: MemberSessionService(
          repository: InMemoryMemberRepository(members),
          lockoutStore: InMemoryPinLockoutStore(),
          now: () => _baseTime,
          hashIterations: kMinPinIterations,
        ),
        enabledModules: () => const <String>{
          AppModule.core,
          AppModule.syncAdmin,
        },
        now: () => _baseTime,
      );

      // Unsigned actor denied.
      final unsigned = await authService.authorizeOrRequireOverride(
        actor: null,
        permission: AppPermission.adminRoles,
        action: 'role.update',
      );
      expect(unsigned.status, AuthorizationStatus.denied);

      // Disabled module denied even for owner.
      final disabledMod = await authService.authorizeOrRequireOverride(
        actor: members[0],
        permission: AppPermission.posCancel,
        action: 'sale.cancel',
      );
      expect(disabledMod.status, AuthorizationStatus.denied);

      // Enabled core module allowed directly for owner and logged.
      final directAllow = await authService.authorizeOrRequireOverride(
        actor: members[0],
        permission: AppPermission.adminRoles,
        action: 'role.update',
      );
      expect(directAllow.isAllowed, isTrue);
      expect(directAllow.usedManagerOverride, isFalse);
      expect(directAllow.auditEntry, isNotNull);
    });
  });
}
