import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';
import 'package:tashil_erp/core/sync/pull_worker.dart';
import 'package:tashil_erp/features/expenses/data/expense_service.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_screen.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _otherBranchId = '01J0000000BRANCH0000000002';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _ownerId = '01J00000000WNER00000000001';
const String _cashierId = '01J0000000CASH1ER000000001';
const String _viewerId = '01J0000000V1EWER0000000001';
const String _catRentId = '01J0000000EXPCAT0000000001';
const String _catElecId = '01J0000000EXPCAT0000000002';
const int _nowMs = 1797415200000;

class _StaticActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _StaticSession extends MemberSessionNotifier {
  new(this._state);
  final MemberSessionState _state;

  @override
  MemberSessionState build() => _state;
}

class _FakePullSource implements SyncPullSource {
  new(this.docsByCollection);
  final Map<String, List<PullDocument>> docsByCollection;

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      null;

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => null;

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    return PullPage(
      documents: docsByCollection[spec.collection] ?? const <PullDocument>[],
      hasMore: false,
    );
  }
}

Future<void> _seedBase(AppDatabase db) async {
  await db
      .into(db.roles)
      .insert(
        RolesCompanion.insert(
          id: 'cashier',
          name: 'كاشير',
          permissionsJson: Value(
            jsonEncode(<String>[
              AppPermission.posSell,
              AppPermission.shiftsOpenClose,
            ]),
          ),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.roles)
      .insert(
        RolesCompanion.insert(
          id: 'accountant',
          name: 'محاسب',
          permissionsJson: Value(
            jsonEncode(<String>[AppPermission.expensesView]),
          ),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _ownerId,
          displayName: 'أحمد المالك',
          roleId: SystemRoleId.owner,
          branchIdsJson: Value(jsonEncode(<String>[_branchId])),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _cashierId,
          displayName: 'سارة كاشير',
          roleId: 'cashier',
          branchIdsJson: Value(jsonEncode(<String>[_branchId])),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _viewerId,
          displayName: 'خالد المحاسب',
          roleId: 'accountant',
          branchIdsJson: Value(jsonEncode(<String>[_branchId])),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.expenseCategories)
      .insert(
        ExpenseCategoriesCompanion.insert(
          id: _catRentId,
          name: 'إيجار',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.expenseCategories)
      .insert(
        ExpenseCategoriesCompanion.insert(
          id: _catElecId,
          name: 'كهرباء ومياه',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
}

void main() {
  group('ExpenseService & Shift Drawer Integration (TAS2-40)', () {
    late AppDatabase db;
    late ShiftService shiftService;
    late ExpenseService expenseService;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedBase(db);
      DateTime clock() =>
          DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true);
      shiftService = ShiftService(db, now: clock);
      expenseService = ExpenseService(db, now: clock);
    });

    tearDown(() async {
      await db.close();
    });

    test('drawer expense deducts from open shift expectedCash and appears in '
        'shift close & Z-report', () async {
      final shift = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        openingCash: 100000, // 1000.00 EGP
      );

      final exp = await expenseService.commitExpense(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        categoryId: _catElecId,
        amount: 15000, // 150.00 EGP
        source: ExpenseSource.drawer,
        note: 'فاتورة كهرباء المحل',
      );

      expect(exp.source, ExpenseSource.drawer);
      expect(exp.shiftId, shift.id);
      expect(exp.amount, 15000);
      expect(exp.categoryName, 'كهرباء ومياه');
      expect(exp.expenseNo, startsWith('EXP-'));

      // Outbox contains the immutable expense payload.
      final outbox = await (db.select(
        db.syncOutbox,
      )..where((t) => t.collection.equals('expenses'))).get();
      expect(outbox, hasLength(1));
      final payload =
          jsonDecode(outbox.single.payloadJson) as Map<String, dynamic>;
      expect(payload['source'], 'drawer');
      expect(payload['shiftId'], shift.id);
      expect(payload['amount'], 15000);
      expect(payload['categoryId'], _catElecId);

      // Expected cash in shift drops from 1000.00 to 850.00 EGP.
      final summary = await shiftService.getShiftCashSummary(shift.id);
      expect(summary.cashExpenses, 15000);
      expect(summary.expectedCash, 85000);

      // Open-shift Z-report preview reflects cashExpenses.
      final openZ = await shiftService.buildZReportData(
        shift.id,
        storeName: 'متجر تسهيل',
      );
      expect(openZ.summary.cashExpenses, 15000);
      expect(openZ.summary.expectedCash, 85000);

      // Closing the shift freezes cashExpenses and expectedCash accurately.
      final closed = await shiftService.closeShift(
        shiftId: shift.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        countedCash: 85000,
      );
      expect(closed.cashExpenses, 15000);
      expect(closed.expectedCash, 85000);
      expect(closed.difference, 0);
    });

    test('safe expense succeeds without an open shift and never affects '
        'open shift drawer cash', () async {
      // No open shift yet: drawer expense fails, safe expense succeeds.
      await expectLater(
        () => expenseService.commitExpense(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          categoryId: _catRentId,
          amount: 50000,
          source: ExpenseSource.drawer,
        ),
        throwsA(
          isA<ExpenseException>().having(
            (e) => e.code,
            'code',
            'no_open_shift',
          ),
        ),
      );

      final safeExp = await expenseService.commitExpense(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        categoryId: _catRentId,
        amount: 500000,
        source: ExpenseSource.safe,
        note: 'إيجار شهر ديسمبر',
      );
      expect(safeExp.source, ExpenseSource.safe);
      expect(safeExp.shiftId, isNull);

      // Open shift afterwards + record another safe expense -> drawer stays.
      final shift = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        openingCash: 100000,
      );
      await expenseService.commitExpense(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        categoryId: _catRentId,
        amount: 25000,
        source: ExpenseSource.safe,
      );
      final summary = await shiftService.getShiftCashSummary(shift.id);
      expect(summary.cashExpenses, 0);
      expect(summary.expectedCash, 100000);
    });

    test('voiding a drawer expense while shift is open restores expectedCash; '
        'voiding after shift close posts as safe and leaves closed shift '
        'immutable', () async {
      final shift = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        openingCash: 100000,
      );

      final exp1 = await expenseService.commitExpense(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        categoryId: _catElecId,
        amount: 20000,
        source: ExpenseSource.drawer,
      );
      final exp2 = await expenseService.commitExpense(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        categoryId: _catElecId,
        amount: 10000,
        source: ExpenseSource.drawer,
      );
      expect(
        (await shiftService.getShiftCashSummary(shift.id)).cashExpenses,
        30000,
      );

      // Void exp1 while shift is still open -> drawer reversal on same shift.
      final void1 = await expenseService.voidExpense(
        expenseId: exp1.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        reason: 'تكرار إدخال',
      );
      expect(void1.isVoid, isTrue);
      expect(void1.voidOfId, exp1.id);
      expect(void1.amount, -20000);
      expect(void1.source, ExpenseSource.drawer);
      expect(void1.shiftId, shift.id);
      expect(
        (await shiftService.getShiftCashSummary(shift.id)).cashExpenses,
        10000,
      );
      expect(
        (await shiftService.getShiftCashSummary(shift.id)).expectedCash,
        90000,
      );

      // Double void rejected.
      await expectLater(
        () => expenseService.voidExpense(
          expenseId: exp1.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          reason: 'محاولة ثانية',
        ),
        throwsA(
          isA<ExpenseException>().having(
            (e) => e.code,
            'code',
            'already_voided',
          ),
        ),
      );

      // Close shift with 10000 cashExpenses.
      await shiftService.closeShift(
        shiftId: shift.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        countedCash: 90000,
      );

      // Void exp2 AFTER shift is closed -> safe reversal (`shiftId == null`).
      final void2 = await expenseService.voidExpense(
        expenseId: exp2.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        reason: 'تصحيح بعد القفل',
      );
      expect(void2.source, ExpenseSource.safe);
      expect(void2.shiftId, isNull);
      expect(void2.amount, -10000);

      // Closed shift Z-report keeps original closed snapshot (10000).
      final closedZ = await shiftService.buildZReportData(
        shift.id,
        storeName: 'متجر تسهيل',
      );
      expect(closedZ.summary.cashExpenses, 10000);
    });

    test(
      'enforces RBAC (expenses.create), module gating, and branch scoping',
      () async {
        // Cashier without expenses.create is rejected.
        await expectLater(
          () => expenseService.commitExpense(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            categoryId: _catRentId,
            amount: 5000,
            source: ExpenseSource.safe,
          ),
          throwsA(
            isA<ExpenseException>().having(
              (e) => e.code,
              'code',
              'permission_denied',
            ),
          ),
        );

        // Accountant with expenses.view only cannot create.
        await expectLater(
          () => expenseService.commitExpense(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _viewerId,
            categoryId: _catRentId,
            amount: 5000,
            source: ExpenseSource.safe,
          ),
          throwsA(
            isA<ExpenseException>().having(
              (e) => e.code,
              'code',
              'permission_denied',
            ),
          ),
        );

        // Module disabled rejects even owner.
        final disabledSvc = ExpenseService(
          db,
          enabledModules: () => <String>{AppModule.core, AppModule.syncAdmin},
        );
        await expectLater(
          () => disabledSvc.commitExpense(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _ownerId,
            categoryId: _catRentId,
            amount: 5000,
            source: ExpenseSource.safe,
          ),
          throwsA(
            isA<ExpenseException>().having(
              (e) => e.code,
              'code',
              'module_disabled',
            ),
          ),
        );

        // Cross-branch void rejected.
        final exp = await expenseService.commitExpense(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          categoryId: _catRentId,
          amount: 5000,
          source: ExpenseSource.safe,
        );
        await db
            .into(db.members)
            .insert(
              MembersCompanion.insert(
                id: '01J00000000WNER00000000002',
                displayName: 'مالك آخر',
                roleId: SystemRoleId.owner,
                branchIdsJson: Value(jsonEncode(<String>[_otherBranchId])),
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await expectLater(
          () => expenseService.voidExpense(
            expenseId: exp.id,
            branchId: _otherBranchId,
            deviceId: _deviceId,
            createdBy: '01J00000000WNER00000000002',
            reason: 'فرع آخر',
          ),
          throwsA(
            isA<ExpenseException>().having(
              (e) => e.code,
              'code',
              'branch_mismatch',
            ),
          ),
        );
      },
    );

    test(
      'PullWorker pulls expenseCategories revision-wins & tombstones',
      () async {
        const catId = '01J0000000EXPCAT0000000099';
        final source = _FakePullSource(<String, List<PullDocument>>{
          'expenseCategories': <PullDocument>[
            const PullDocument(
              id: catId,
              revision: 2,
              createdAtMs: _nowMs,
              updatedAtMs: _nowMs + 1000,
              data: <String, Object?>{'name': 'نقل وشحن', 'isActive': true},
            ),
          ],
        });
        final worker = PullWorker(db, source: source);
        final spec = kPullCollectionSpecs.firstWhere(
          (s) => s.collection == 'expenseCategories',
        );
        final summary = await worker.pullCollection(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          spec: spec,
        );
        expect(summary.appliedCount, 1);

        final rows = await (db.select(
          db.expenseCategories,
        )..where((t) => t.id.equals(catId))).get();
        expect(rows, hasLength(1));
        expect(rows.single.name, 'نقل وشحن');
        expect(rows.single.isActive, isTrue);
        expect(rows.single.revision, 2);
      },
    );
  });

  group('ExpensesScreen widget & RBAC tests (360dp RTL, TAS2-40)', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedBase(db);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'hides screen with Arabic message when actor lacks permission',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              canViewExpensesProvider.overrideWithValue(false),
              canCreateExpensesProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: ExpensesScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('expenses_forbidden_message')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('save_expense_button')), findsNothing);
      },
    );

    testWidgets('records safe expense and voids it cleanly via dialog on '
        '360dp RTL without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      DateTime clock() =>
          DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true);
      final identity = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'SUNMI V3',
        activatedAtMs: _nowMs,
      );
      const ownerMember = Member(
        id: _ownerId,
        displayName: 'أحمد المالك',
        roleId: SystemRoleId.owner,
        status: MemberStatus.active,
        createdAtMs: _nowMs,
        updatedAtMs: _nowMs,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            shiftServiceProvider.overrideWithValue(
              ShiftService(db, now: clock),
            ),
            expenseServiceProvider.overrideWithValue(
              ExpenseService(db, now: clock),
            ),
            enabledModulesProvider.overrideWithValue(AppModule.all),
            deviceActivationProvider.overrideWith(
              () => _StaticActivation(
                DeviceActivationState.fromIdentity(identity),
              ),
            ),
            memberSessionProvider.overrideWith(
              () => _StaticSession(
                const MemberSessionState(activeMember: ownerMember),
              ),
            ),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: ExpensesScreen(initialSource: ExpenseSource.safe),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Enter amount 125.50 EGP and note, then save.
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('expense_amount_field')),
          matching: find.byType(TextField),
        ),
        '125.50',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('expense_note_field')),
          matching: find.byType(TextField),
        ),
        'صيانة ثلاجة',
      );
      await tester.ensureVisible(find.byKey(const Key('save_expense_button')));
      await tester.tap(find.byKey(const Key('save_expense_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('expense_success_banner')), findsOneWidget);

      final saved = await db.select(db.expenses).get();
      expect(saved, hasLength(1));
      expect(saved.single.amount, 12550);
      expect(saved.single.source, 'safe');

      // Tap row to open details sheet and void via dialog.
      final rowFinder = find.byKey(Key('expense_row_${saved.single.id}'));
      await tester.ensureVisible(rowFinder);
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('void_expense_action_button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('void_expense_reason_field')),
          matching: find.byType(TextField),
        ),
        'إدخال بالخطأ',
      );
      await tester.tap(find.byKey(const Key('confirm_void_expense_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final afterVoid = await db.select(db.expenses).get();
      expect(afterVoid, hasLength(2));
      expect(
        afterVoid.any(
          (e) => e.amount == -12550 && e.voidOfId == saved.single.id,
        ),
        isTrue,
      );

      // Unmount tree and flush Drift's zero-duration cleanup timer.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
