import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/manager_approval_proof.dart';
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
import 'package:tashil_erp/features/shifts/data/shift_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

const _nowMs = 1797415200000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _storekeeperId = '01J0000000MEMBER0000000003';

final _testIdentity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
  branchName: 'فرع المعادي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _nowMs,
);

class _FixedDeviceActivationNotifier extends DeviceActivationNotifier {
  @override
  DeviceActivationState build() =>
      DeviceActivationState.fromIdentity(_testIdentity);
}

class _FixedMemberSessionNotifier extends MemberSessionNotifier {
  new(this._member, this._allMembers);
  final Member _member;
  final List<Member> _allMembers;

  @override
  MemberSessionState build() => MemberSessionState(
    members: _allMembers,
    activeMember: _member,
    selectedMemberId: _member.id,
    deviceActivated: true,
    isLoading: false,
  );
}

Future<({Member owner, Member cashier, List<Role> roles, ShiftView openShift})>
_seedDb(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'ماركت تسهيل',
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: _branchId,
          name: 'فرع المعادي',
          code: 'MAADI',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  final roles = <Role>[
    for (final template in kSystemRoles)
      Role.fromSystemTemplate(template, _nowMs),
  ];
  for (final role in kSystemRoles) {
    await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            id: role.id,
            name: role.name,
            isSystem: const Value(true),
            permissionsJson: Value(
              '[${role.permissions.map((p) => '"$p"').join(',')}]',
            ),
            maxDiscountBp: Value(role.maxDiscountBp),
            revision: 1,
            createdAt: _nowMs,
            updatedAt: _nowMs,
          ),
        );
  }

  final ownerPinHash = hashPin('1234', iterations: kMinPinIterations);
  final ownerApprovalParams = generatePinApprovalParams(
    iterations: kMinPinIterations,
  );
  final cashierPinHash = hashPin('5678', iterations: kMinPinIterations);
  final cashierApprovalParams = generatePinApprovalParams(
    iterations: kMinPinIterations,
  );
  final owner = Member(
    id: _ownerId,
    displayName: 'محمد المدير',
    roleId: SystemRoleId.owner,
    branchIds: const [_branchId],
    pinHash: ownerPinHash,
    pinApprovalParams: ownerApprovalParams,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  final cashier = Member(
    id: _cashierId,
    displayName: 'كريم الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const [_branchId],
    pinHash: cashierPinHash,
    pinApprovalParams: cashierApprovalParams,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  final storekeeper = Member(
    id: _storekeeperId,
    displayName: 'سامي المخزن',
    roleId: SystemRoleId.storekeeper,
    branchIds: const [_branchId],
    pinHash: cashierPinHash,
    pinApprovalParams: cashierApprovalParams,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  for (final m in [owner, cashier, storekeeper]) {
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: m.id,
            displayName: m.displayName,
            roleId: m.roleId,
            branchIdsJson: const Value('["$_branchId"]'),
            pinHash: Value(m.pinHash),
            pinApprovalParams: Value(m.pinApprovalParams),
            revision: 1,
            createdAt: _nowMs,
            updatedAt: _nowMs,
          ),
        );
  }

  final service = ShiftService(
    db,
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
  );
  final openShift = await service.openShift(
    branchId: _branchId,
    deviceId: _deviceId,
    createdBy: _cashierId,
    openingCash: 50000, // 500.00 EGP
  );

  return (owner: owner, cashier: cashier, roles: roles, openShift: openShift);
}

void main() {
  group('ShiftService.recordCashMovement (TAS2-44)', () {
    late AppDatabase db;
    late ShiftService service;
    late ShiftView openShift;
    late Member owner;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      final seeded = await _seedDb(db);
      openShift = seeded.openShift;
      owner = seeded.owner;
      service = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'records cash_in directly for cashier, blocks cash_out without manager '
      'override, updates expectedCash & shiftCloses, and rejects closed shifts',
      () async {
        // 1) Cashier deposits 200.00 EGP (فكة) -> allowed directly.
        final deposit = await service.recordCashMovement(
          shiftId: openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          type: CashMovementType.cashIn,
          amount: 20000,
          reason: 'فكة للدرج',
        );
        expect(deposit.type, CashMovementType.cashIn);
        expect(deposit.amount, 20000);
        expect(deposit.approvedBy, isNull);

        // Outbox has canonical cashMovements doc.
        final outbox = await (db.select(
          db.syncOutbox,
        )..where((t) => t.docId.equals(deposit.id))).getSingle();
        expect(outbox.collection, 'cashMovements');
        final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
        expect(payload['type'], 'cash_in');
        expect(payload['amount'], 20000);
        expect(payload['shiftId'], openShift.id);

        // 2) Cashier cannot withdraw without manager override.
        await expectLater(
          service.recordCashMovement(
            shiftId: openShift.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            type: CashMovementType.cashOut,
            amount: 15000,
            reason: 'توريد للمالك',
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'shifts_cash_out_forbidden',
            ),
          ),
        );

        // Storekeeper cannot deposit either.
        await expectLater(
          service.recordCashMovement(
            shiftId: openShift.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _storekeeperId,
            type: CashMovementType.cashIn,
            amount: 5000,
            reason: 'فكة',
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'shifts_cash_in_forbidden',
            ),
          ),
        );

        // 2b) Cashier cannot pass a bare approvedBy without PIN verification.
        await expectLater(
          service.recordCashMovement(
            shiftId: openShift.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            approvedBy: _ownerId,
            type: CashMovementType.cashOut,
            amount: 15000,
            reason: 'توريد للمالك',
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'manager_approval_proof_required',
            ),
          ),
        );

        final ownerApprovalKey = derivePinApprovalKey(
          '1234',
          owner.pinApprovalParams!,
        )!;
        expect(ownerApprovalKey, isNot(equals(owner.pinHash)));

        // 2c) Expired or malformed approval key is rejected.
        await expectLater(
          service.recordCashMovement(
            shiftId: openShift.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            approvedBy: _ownerId,
            managerApproval: ManagerPinVerification(
              approverMemberId: _ownerId,
              approverName: owner.displayName,
              approvalKeyB64: ownerApprovalKey,
              verifiedAtMs: _nowMs - kManagerApprovalTtlMs - 1000,
              expiresAtMs: _nowMs - 1000,
            ),
            type: CashMovementType.cashOut,
            amount: 15000,
            reason: 'توريد للمالك',
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'approval_proof_expired',
            ),
          ),
        );
        // Synced `pinHash` is NOT a valid 32-byte base64 approval key.
        await expectLater(
          service.recordCashMovement(
            shiftId: openShift.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            approvedBy: _ownerId,
            managerApproval: ManagerPinVerification(
              approverMemberId: _ownerId,
              approverName: owner.displayName,
              approvalKeyB64: owner.pinHash!,
              verifiedAtMs: _nowMs,
              expiresAtMs: _nowMs + kManagerApprovalTtlMs,
            ),
            type: CashMovementType.cashOut,
            amount: 15000,
            reason: 'توريد للمالك',
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'approval_proof_invalid',
            ),
          ),
        );

        // 3) Cashier withdraws 150.00 EGP with PIN-derived approval key ->
        //    succeeds, commits auditLogs BEFORE cashMovements in one tx.
        final validApproval = ManagerPinVerification(
          approverMemberId: _ownerId,
          approverName: owner.displayName,
          approvalKeyB64: ownerApprovalKey,
          verifiedAtMs: _nowMs,
          expiresAtMs: _nowMs + kManagerApprovalTtlMs,
        );
        final withdrawal = await service.recordCashMovement(
          shiftId: openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          approvedBy: _ownerId,
          managerApproval: validApproval,
          type: CashMovementType.cashOut,
          amount: 15000,
          reason: 'توريد للمالك',
        );
        expect(withdrawal.type, CashMovementType.cashOut);
        expect(withdrawal.approvedBy, _ownerId);

        // Verify outbox carries signed approvalProof referencing the atomic
        // auditLogs row whose seq precedes cashMovements.
        final outboxRows = await (db.select(
          db.syncOutbox,
        )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
        final withdrawalOutbox = outboxRows.singleWhere(
          (r) => r.docId == withdrawal.id,
        );
        final withdrawalPayload =
            jsonDecode(withdrawalOutbox.payloadJson) as Map<String, dynamic>;
        final proof =
            withdrawalPayload['approvalProof'] as Map<String, dynamic>;
        final auditLogId = proof['auditLogId'] as String;
        expect(proof['version'], kManagerApprovalProofVersion);
        expect(proof['approverId'], _ownerId);
        expect(
          proof['signature'],
          computeCashMovementApprovalSignature(
            approvalKeyB64: ownerApprovalKey,
            branchId: _branchId,
            deviceId: _deviceId,
            shiftId: openShift.id,
            movementId: withdrawal.id,
            typeCode: 'cash_out',
            amount: 15000,
            actorId: _cashierId,
            approverId: _ownerId,
            auditLogId: auditLogId,
            approvedAtMs: _nowMs,
            expiresAtMs: _nowMs + kManagerApprovalTtlMs,
          ),
        );
        final auditOutbox = outboxRows.singleWhere(
          (r) => r.docId == auditLogId && r.collection == 'auditLogs',
        );
        expect(auditOutbox.seq, lessThan(withdrawalOutbox.seq));
        final auditRow = await (db.select(
          db.sensitiveAuditLogs,
        )..where((t) => t.id.equals(auditLogId))).getSingle();
        expect(auditRow.entityType, 'cash_movement');
        expect(auditRow.entityId, withdrawal.id);
        expect(auditRow.approvedByMemberId, _ownerId);

        // Expected cash = 500 + 200 - 150 = 550.00 EGP (55000).
        final summary = await service.getShiftCashSummary(openShift.id);
        expect(summary.cashIn, 20000);
        expect(summary.cashOut, 15000);
        expect(summary.expectedCash, 55000);

        // Close shift snapshots cashIn/cashOut/expectedCash accurately.
        final closed = await service.closeShift(
          shiftId: openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          countedCash: 55000,
        );
        expect(closed.cashIn, 20000);
        expect(closed.cashOut, 15000);
        expect(closed.expectedCash, 55000);
        expect(closed.difference, 0);

        // Rejects movement on now-closed shift AND writes ZERO phantom audit.
        final auditCountBeforeFail =
            (await db.select(db.sensitiveAuditLogs).get()).length;
        await expectLater(
          service.recordCashMovement(
            shiftId: openShift.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _ownerId,
            type: CashMovementType.cashIn,
            amount: 1000,
            reason: 'متأخر',
          ),
          throwsA(
            isA<ShiftException>().having((e) => e.code, 'code', 'shift_closed'),
          ),
        );
        final auditCountAfterFail =
            (await db.select(db.sensitiveAuditLogs).get()).length;
        expect(auditCountAfterFail, auditCountBeforeFail);
      },
    );

    test(
      'aligns owner-role handling with server even when local owner role row '
      'is absent, and blocks inactive owners',
      () async {
        // Delete local `roles['owner']` row so owner must pass via roleId
        // shortcut before querying roles (matching `functions/src/core/shifts.ts`).
        await (db.delete(
          db.roles,
        )..where((t) => t.id.equals(SystemRoleId.owner))).go();

        // Owner can directly withdraw and approve cashier withdrawals.
        final directOut = await service.recordCashMovement(
          shiftId: openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          type: CashMovementType.cashOut,
          amount: 5000,
          reason: 'توريد مباشر',
        );
        expect(directOut.amount, 5000);

        final ownerApprovalKey = derivePinApprovalKey(
          '1234',
          owner.pinApprovalParams!,
        )!;
        final approvedOut = await service.recordCashMovement(
          shiftId: openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          approvedBy: _ownerId,
          managerApproval: ManagerPinVerification(
            approverMemberId: _ownerId,
            approverName: owner.displayName,
            approvalKeyB64: ownerApprovalKey,
            verifiedAtMs: _nowMs,
            expiresAtMs: _nowMs + kManagerApprovalTtlMs,
          ),
          type: CashMovementType.cashOut,
          amount: 3000,
          reason: 'اعتماد مالك',
        );
        expect(approvedOut.approvedBy, _ownerId);

        // Inactive owner is rejected both as actor and as approver.
        await (db.update(db.members)..where((t) => t.id.equals(_ownerId)))
            .write(const MembersCompanion(status: Value('disabled')));
        await expectLater(
          service.recordCashMovement(
            shiftId: openShift.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            approvedBy: _ownerId,
            managerApproval: ManagerPinVerification(
              approverMemberId: _ownerId,
              approverName: owner.displayName,
              approvalKeyB64: ownerApprovalKey,
              verifiedAtMs: _nowMs,
              expiresAtMs: _nowMs + kManagerApprovalTtlMs,
            ),
            type: CashMovementType.cashOut,
            amount: 2000,
            reason: 'مالك معطّل',
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'approver_inactive',
            ),
          ),
        );
      },
    );

    test(
      'matches canonical TypeScript PIN-derived approvalKey & HMAC vector',
      () {
        const params = r'pbkdf2-sha256$10000$MDEyMzQ1Njc4OWFiY2RlZg==';
        final keyB64 = derivePinApprovalKey('1234', params);
        expect(keyB64, 'ixxYM1J8PQqA5j6d5jAkX8XLxDakMhAO4cNeFjzkuVE=');

        final sig = computeCashMovementApprovalSignature(
          approvalKeyB64: keyB64!,
          branchId: _branchId,
          deviceId: _deviceId,
          shiftId: '01J0000000SH1FT00000000001',
          movementId: '01J0000000CASHMV0000000001',
          typeCode: 'cash_out',
          amount: 15000,
          actorId: _cashierId,
          approverId: _ownerId,
          auditLogId: '01J0000000AUD1T00000000001',
          approvedAtMs: 1797415200000,
          expiresAtMs: 1797415500000,
        );
        expect(sig, hasLength(64));
        expect(
          sig,
          '0fc518e8fdc9a9face28b7be5f4813a95a9db4e275a819aa8d1863438df4b207',
        );
      },
    );

    test('validates positive amount and non-empty reason', () async {
      await expectLater(
        service.recordCashMovement(
          shiftId: openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          type: CashMovementType.cashIn,
          amount: 0,
          reason: 'فكة',
        ),
        throwsA(
          isA<ShiftException>().having((e) => e.code, 'code', 'invalid_amount'),
        ),
      );
      await expectLater(
        service.recordCashMovement(
          shiftId: openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          type: CashMovementType.cashOut,
          amount: 5000,
          reason: '   ',
        ),
        throwsA(
          isA<ShiftException>().having((e) => e.code, 'code', 'empty_reason'),
        ),
      );
    });
  });

  group('ShiftScreen & CashMovementSheet UI + audit log (TAS2-44)', () {
    testWidgets(
      'cashier deposits directly and withdraws with Manager PIN Override; '
      'both update live expectedCash and write to sensitive_audit_logs',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        final auditRepo = DriftSensitiveAuditRepository(
          db,
          branchId: () => _branchId,
          deviceId: () => _deviceId,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final allMembers = <Member>[seeded.owner, seeded.cashier];
        final memberRepo = InMemoryMemberRepository(allMembers);
        final sessionService = MemberSessionService(
          repository: memberRepo,
          lockoutStore: InMemoryPinLockoutStore(),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
          hashIterations: kMinPinIterations,
          pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
        );

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              clockProvider.overrideWithValue(
                () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
              ),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              deviceActivationProvider.overrideWith(
                _FixedDeviceActivationNotifier.new,
              ),
              memberRepositoryProvider.overrideWithValue(memberRepo),
              roleRepositoryProvider.overrideWithValue(
                InMemoryRoleRepository(seeded.roles),
              ),
              sensitiveAuditRepositoryProvider.overrideWithValue(auditRepo),
              memberSessionServiceProvider.overrideWithValue(sessionService),
              pinApprovalKeyDeriverProvider.overrideWithValue(
                (pin, params) async => derivePinApprovalKey(pin, params),
              ),
              memberSessionProvider.overrideWith(
                () => _FixedMemberSessionNotifier(seeded.cashier, allMembers),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ShiftScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1) Deposit 100 EGP directly as cashier.
        await tester.tap(find.byKey(const Key('shift_cash_in_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('cash_movement_sheet')), findsOneWidget);

        await tester.tap(find.text('1'));
        await tester.tap(find.text('0'));
        await tester.tap(find.text('0'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('فكة للدرج'));
        await tester.tap(find.text('فكة للدرج'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('cash_movement_confirm_button')),
        );
        await tester.tap(find.byKey(const Key('cash_movement_confirm_button')));
        await tester.pumpAndSettle();

        // Expected cash updates 500.00 -> 600.00 EGP and audit log records it.
        expect(
          find.descendant(
            of: find.byKey(const Key('active_shift_expected_cash')),
            matching: find.textContaining('600.00'),
          ),
          findsOneWidget,
        );
        final auditsAfterIn = await auditRepo.listRecent();
        expect(auditsAfterIn, hasLength(1));
        expect(auditsAfterIn.single.action, 'shift.cash_in');
        expect(auditsAfterIn.single.actorMemberId, _cashierId);

        // 2) Withdraw 50 EGP as cashier -> prompts Manager PIN Override.
        await tester.tap(find.byKey(const Key('shift_cash_out_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('5'));
        await tester.tap(find.text('0'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('توريد للمالك'));
        await tester.tap(find.text('توريد للمالك'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('cash_movement_confirm_button')),
        );
        await tester.tap(find.byKey(const Key('cash_movement_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('manager_pin_override_dialog')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('override_pin_field')),
          '1234',
        );
        await tester.tap(find.byKey(const Key('override_confirm_button')));
        await tester.pumpAndSettle();

        // Expected cash updates 600.00 -> 550.00 EGP; audit records override.
        expect(
          find.descendant(
            of: find.byKey(const Key('active_shift_expected_cash')),
            matching: find.textContaining('550.00'),
          ),
          findsOneWidget,
        );
        final auditsAfterOut = await auditRepo.listRecent();
        expect(auditsAfterOut, hasLength(2));
        expect(auditsAfterOut.first.action, 'shift.cash_out');
        expect(auditsAfterOut.first.actorMemberId, _cashierId);
        expect(auditsAfterOut.first.approvedByMemberId, _ownerId);
        expect(auditsAfterOut.first.entityType, 'cash_movement');
        expect(auditsAfterOut.first.entityId, isNotNull);

        // 3) If commit fails AFTER Manager PIN Override (shift closed
        //    concurrently), ZERO phantom audit row is written.
        await tester.tap(find.byKey(const Key('shift_cash_out_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2'));
        await tester.tap(find.text('5'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('إيداع خزنة'));
        await tester.tap(find.text('إيداع خزنة'));
        await tester.pumpAndSettle();

        // Simulate concurrent shift close before the cashier confirms.
        final shiftService = ShiftService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        await shiftService.closeShift(
          shiftId: seeded.openShift.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          countedCash: 55000,
        );

        await tester.ensureVisible(
          find.byKey(const Key('cash_movement_confirm_button')),
        );
        await tester.tap(find.byKey(const Key('cash_movement_confirm_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('override_pin_field')),
          '1234',
        );
        await tester.tap(find.byKey(const Key('override_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('cash_movement_error_banner')),
          findsOneWidget,
        );
        final auditsAfterFailedSave = await auditRepo.listRecent();
        expect(auditsAfterFailedSave, hasLength(2));
      },
    );
  });
}
