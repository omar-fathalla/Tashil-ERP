import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/drift_member_store.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/auth/presentation/pin_login_screen.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/sales/data/sales_service.dart';

import '../../helpers/test_env.dart';

const String _ownerId = '01J00000000000000000000001';
const String _cashierId = '01J00000000000000000000002';

Member _buildMember({
  required String id,
  required String name,
  required String roleId,
  required String pin,
  MemberStatus status = MemberStatus.active,
}) {
  return Member(
    id: id,
    displayName: name,
    roleId: roleId,
    pinHash: hashPin(pin, iterations: kMinPinIterations),
    status: status,
    createdAtMs: 1700000000000,
    updatedAtMs: 1700000000000,
  );
}

Future<void> _tapPinDigits(WidgetTester tester, String digits) async {
  for (final char in digits.split('')) {
    await tester.tap(find.byKey(Key('pin_key_$char')));
    await tester.pump();
  }
}

Widget _wrapSunmiApp({required Widget home, required List<dynamic> overrides}) {
  return ProviderScope(
    overrides: [
      // Inside Flutter's fake-async `testWidgets` zone, run real PBKDF2
      // crypto synchronously so `pumpAndSettle` never races an OS isolate.
      // Production and non-widget tests use the default `Isolate.run` path.
      pinVerifierProvider.overrideWithValue(
        (pin, hash) async => verifyPin(pin, hash),
      ),
      pinHasherProvider.overrideWithValue(
        (pin, {iterations = kMinPinIterations}) async =>
            hashPin(pin, iterations: iterations),
      ),
      ...overrides,
    ].cast(),
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      home: home,
    ),
  );
}

void main() {
  group('PIN login & offline cashier session (TAS2-6)', () {
    testWidgets('logs in offline with 4-digit and 6-digit PINs at 360dp RTL', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final owner = _buildMember(
        id: _ownerId,
        name: 'أحمد علي',
        roleId: SystemRoleId.owner,
        pin: '1234',
      );
      final cashier = _buildMember(
        id: _cashierId,
        name: 'سارة محمود',
        roleId: SystemRoleId.cashier,
        pin: '049281',
      );

      final repo = InMemoryMemberRepository([owner, cashier]);
      final lockout = InMemoryPinLockoutStore();
      Member? signedIn;

      await tester.pumpWidget(
        _wrapSunmiApp(
          home: PinLoginScreen(onAuthenticated: (m) => signedIn = m),
          overrides: [
            memberRepositoryProvider.overrideWithValue(repo),
            pinLockoutStoreProvider.overrideWithValue(lockout),
            pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Verify RTL directionality and SUNMI 48dp+ touch targets on keypad.
      final dir = Directionality.of(
        tester.element(find.byType(PinLoginScreen)),
      );
      expect(dir, TextDirection.rtl);
      for (final digit in ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']) {
        final size = tester.getSize(find.byKey(Key('pin_key_$digit')));
        expect(size.height, greaterThanOrEqualTo(TashilSizes.minTouch));
      }

      // Select owner and enter 4-digit PIN offline.
      await tester.tap(find.byKey(const Key('member_tile_$_ownerId')));
      await tester.pump();
      await _tapPinDigits(tester, '1234');
      await tester.tap(find.byKey(const Key('pin_submit_button')));
      await tester.pumpAndSettle();

      expect(signedIn?.id, _ownerId);
      expect(tester.takeException(), isNull);

      // Fast-switch to cashier with 6-digit PIN.
      await tester.tap(find.byKey(const Key('member_tile_$_cashierId')));
      await tester.pump();
      await _tapPinDigits(tester, '049281');
      await tester.tap(find.byKey(const Key('pin_submit_button')));
      await tester.pumpAndSettle();

      expect(signedIn?.id, _cashierId);
      expect(tester.takeException(), isNull);
    });

    testWidgets('locks member 5 min after 5 wrong tries and unlocks', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var currentTime = DateTime.utc(2026, 12, 15, 10);
      final owner = _buildMember(
        id: _ownerId,
        name: 'أحمد علي',
        roleId: SystemRoleId.owner,
        pin: '1234',
      );
      final cashier = _buildMember(
        id: _cashierId,
        name: 'سارة محمود',
        roleId: SystemRoleId.cashier,
        pin: '5678',
      );
      final repo = InMemoryMemberRepository([owner, cashier]);
      final lockout = InMemoryPinLockoutStore();
      Member? signedIn;

      await tester.pumpWidget(
        _wrapSunmiApp(
          home: PinLoginScreen(onAuthenticated: (m) => signedIn = m),
          overrides: [
            clockProvider.overrideWithValue(() => currentTime),
            memberRepositoryProvider.overrideWithValue(repo),
            pinLockoutStoreProvider.overrideWithValue(lockout),
            pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Select owner and submit 4 wrong PINs (remaining attempts: 4, 3, 2, 1).
      await tester.tap(find.byKey(const Key('member_tile_$_ownerId')));
      await tester.pump();

      for (var attempt = 1; attempt <= 4; attempt++) {
        await _tapPinDigits(tester, '9999');
        await tester.tap(find.byKey(const Key('pin_submit_button')));
        await tester.pumpAndSettle();

        expect(signedIn, isNull);
        final banner = find.byKey(const Key('pin_error_banner'));
        expect(banner, findsOneWidget);
        expect(
          find.descendant(
            of: banner,
            matching: find.textContaining(
              'متبقي ${kMaxFailedPinAttempts - attempt}',
            ),
          ),
          findsOneWidget,
        );
      }

      // 5th wrong attempt triggers 5-minute lockout for owner.
      await _tapPinDigits(tester, '9999');
      await tester.tap(find.byKey(const Key('pin_submit_button')));
      await tester.pumpAndSettle();

      expect(signedIn, isNull);
      expect(find.byKey(const Key('pin_lockout_banner')), findsOneWidget);
      expect(find.textContaining('5:00'), findsOneWidget);

      // Keypad digit buttons are disabled while owner is locked.
      final key1 = tester.widget<FilledButton>(
        find.byKey(const Key('pin_key_1')),
      );
      expect(key1.onPressed, isNull);

      // Even calling the service directly with the RIGHT PIN is rejected
      // during the 5-minute lockout window.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PinLoginScreen)),
      );
      final blockedResult = await container
          .read(memberSessionServiceProvider)
          .signInWithPin(memberId: _ownerId, pin: '1234');
      expect(blockedResult.isLocked, isTrue);

      // Per-member isolation: cashier is NOT locked and can sign in now.
      await tester.tap(find.byKey(const Key('member_tile_$_cashierId')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pin_lockout_banner')), findsNothing);

      await _tapPinDigits(tester, '5678');
      await tester.tap(find.byKey(const Key('pin_submit_button')));
      await tester.pumpAndSettle();
      expect(signedIn?.id, _cashierId);

      // Advance clock by 4m59s — owner is still locked.
      currentTime = currentTime.add(const Duration(minutes: 4, seconds: 59));
      await tester.tap(find.byKey(const Key('member_tile_$_ownerId')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pin_lockout_banner')), findsOneWidget);

      // Advance clock past 5 minutes — owner unlocks and logs in cleanly.
      currentTime = currentTime.add(const Duration(seconds: 2));
      await container.read(memberSessionProvider.notifier).refreshLockout();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pin_lockout_banner')), findsNothing);

      await _tapPinDigits(tester, '1234');
      await tester.tap(find.byKey(const Key('pin_submit_button')));
      await tester.pumpAndSettle();
      expect(signedIn?.id, _ownerId);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'first run prompts for initial manager setup, validates inputs, hashes '
      'PIN with PBKDF2, and signs in',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = InMemoryMemberRepository();
        final lockout = InMemoryPinLockoutStore();
        Member? createdMember;

        await tester.pumpWidget(
          _wrapSunmiApp(
            home: PinLoginScreen(onAuthenticated: (m) => createdMember = m),
            overrides: [
              memberRepositoryProvider.overrideWithValue(repo),
              pinLockoutStoreProvider.overrideWithValue(lockout),
              pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('إعداد حساب المدير الأول'), findsOneWidget);

        // Empty name validation.
        await tester.tap(find.byKey(const Key('setup_submit_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('setup_error_banner')), findsOneWidget);

        // Mismatched PIN validation.
        await tester.enterText(
          find.byKey(const Key('setup_name_field')),
          'عمر فتح الله',
        );
        await tester.enterText(
          find.byKey(const Key('setup_pin_field')),
          '2468',
        );
        await tester.enterText(
          find.byKey(const Key('setup_confirm_pin_field')),
          '1111',
        );
        await tester.tap(find.byKey(const Key('setup_submit_button')));
        await tester.pumpAndSettle();
        expect(find.text('رمزا PIN غير متطابقين.'), findsOneWidget);

        // Matching 4-digit PIN succeeds and creates active owner with ULID.
        await tester.enterText(
          find.byKey(const Key('setup_confirm_pin_field')),
          '2468',
        );
        await tester.tap(find.byKey(const Key('setup_submit_button')));
        await tester.pumpAndSettle();

        expect(createdMember, isNotNull);
        expect(isValidUlid(createdMember!.id), isTrue);
        expect(createdMember!.displayName, 'عمر فتح الله');
        expect(createdMember!.roleId, SystemRoleId.owner);
        expect(createdMember!.isActive, isTrue);
        expect(createdMember!.pinHash, startsWith('$kPinHashScheme\$'));
        expect(verifyPin('2468', createdMember!.pinHash!), isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('HomeScreen supports fast user switching via PinLoginScreen', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final owner = _buildMember(
        id: _ownerId,
        name: 'أحمد علي',
        roleId: SystemRoleId.owner,
        pin: '1234',
      );
      final cashier = _buildMember(
        id: _cashierId,
        name: 'سارة محمود',
        roleId: SystemRoleId.cashier,
        pin: '5678',
      );
      final repo = InMemoryMemberRepository([owner, cashier]);
      final lockout = InMemoryPinLockoutStore();

      await tester.pumpWidget(
        _wrapSunmiApp(
          home: const HomeScreen(),
          overrides: [
            memberRepositoryProvider.overrideWithValue(repo),
            pinLockoutStoreProvider.overrideWithValue(lockout),
            pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
            lowStockProvider.overrideWith(
              (ref) => Stream.value(const <Product>[]),
            ),
            pendingSyncCountProvider.overrideWith((ref) => Stream.value(0)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('لم يتم تسجيل دخول كاشير'), findsOneWidget);

      await tester.tap(find.byKey(const Key('home_switch_user_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('member_tile_$_cashierId')));
      await tester.pump();
      await _tapPinDigits(tester, '5678');
      await tester.tap(find.byKey(const Key('pin_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('سارة محمود (كاشير)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test(
      'sales and stock movements persist member ULID, reject unsigned calls, '
      'and cancelSale preserves original cashier while recording cancelledBy',
      () async {
        final env = TestEnv();
        addTearDown(env.dispose);

        String? activeId;
        final sales = SalesService(
          env.db,
          env.clock,
          currentMemberId: () => activeId,
        );
        final inventory = InventoryService(
          env.db,
          env.clock,
          currentMemberId: () => activeId,
        );

        final p = await env.productWithStock(
          name: 'Milk',
          price: 4200,
          cost: 3000,
        );

        // Unsigned calls must be rejected (Finding 2).
        expect(
          () => sales.createSale(
            SaleDraft(lines: [SaleLine(productId: p.id, quantity: 1)]),
          ),
          throwsA(
            isA<InvalidOperationException>().having(
              (e) => e.message,
              'message',
              contains('PIN'),
            ),
          ),
        );
        expect(
          () => inventory.adjustStock(p.id, 9, note: 'جرد بدون مستخدم'),
          throwsA(
            isA<InvalidOperationException>().having(
              (e) => e.message,
              'message',
              contains('PIN'),
            ),
          ),
        );

        // Cashier A creates the sale.
        activeId = _cashierId;
        final created = await sales.createSale(
          SaleDraft(lines: [SaleLine(productId: p.id, quantity: 2)]),
        );
        expect(created.sale.createdByMemberId, _cashierId);

        // Unsigned cancelSale is also rejected.
        activeId = null;
        expect(
          () => sales.cancelSale(created.sale.id, reason: 'بدون تسجيل'),
          throwsA(isA<InvalidOperationException>()),
        );

        // Owner B cancels Cashier A's sale (Finding 1).
        activeId = _ownerId;
        final cancelled = await sales.cancelSale(
          created.sale.id,
          reason: 'مرتجع عميل',
        );
        expect(cancelled.createdByMemberId, _cashierId);

        // Owner B performs a manual stock adjustment.
        final adjust = await inventory.adjustStock(p.id, 7, note: 'جرد يومي');
        expect(adjust?.createdByMemberId, _ownerId);

        final outboxRows = await env.db.select(env.db.syncOutbox).get();
        final saleRows = outboxRows
            .where((r) => r.entityType == EntityType.sale)
            .toList();
        expect(saleRows, hasLength(2));

        final createPayload =
            jsonDecode(saleRows.first.payloadJson) as Map<String, dynamic>;
        expect(createPayload['cashierMemberId'], _cashierId);
        expect(createPayload['createdBy'], _cashierId);
        expect(createPayload.containsKey('cancelledBy'), isFalse);

        final cancelPayload =
            jsonDecode(saleRows.last.payloadJson) as Map<String, dynamic>;
        expect(cancelPayload['cashierMemberId'], _cashierId);
        expect(cancelPayload['createdBy'], _cashierId);
        expect(cancelPayload['cancelledBy'], _ownerId);

        final movementRows = outboxRows
            .where((r) => r.entityType == EntityType.stockMovement)
            .toList();
        final saleOut = jsonDecode(
          movementRows[movementRows.length - 3].payloadJson,
        ) as Map<String, dynamic>;
        final cancelReturn = jsonDecode(
          movementRows[movementRows.length - 2].payloadJson,
        ) as Map<String, dynamic>;
        final adjustPayload =
            jsonDecode(movementRows.last.payloadJson) as Map<String, dynamic>;

        expect(saleOut['createdBy'], _cashierId);
        expect(cancelReturn['createdBy'], _ownerId);
        expect(adjustPayload['createdBy'], _ownerId);
      },
    );

    test('lockout and first-run manager persist across cold restart (fresh '
        'ProviderContainer over the same SQLite database)', () async {
      final env = TestEnv();
      addTearDown(env.dispose);

      final currentTime = DateTime.utc(2026, 12, 15, 10);

      // First app session: create initial manager and trigger 5-try lockout.
      final container1 = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(env.db),
          clockProvider.overrideWithValue(() => currentTime),
          pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
        ],
      );
      addTearDown(container1.dispose);

      await container1.read(memberSessionProvider.notifier).loadMembers();
      expect(container1.read(memberSessionProvider).needsFirstRunSetup, isTrue);

      final created = await container1
          .read(memberSessionProvider.notifier)
          .setupInitialManager(displayName: 'مدير الفرع', pin: '2468');
      expect(created, isTrue);

      final ownerId = container1.read(memberSessionProvider).activeMember!.id;
      for (var i = 0; i < kMaxFailedPinAttempts; i++) {
        await container1.read(memberSessionProvider.notifier).submitPin('9999');
      }
      expect(
        container1.read(memberSessionProvider).isSelectedMemberLocked,
        isTrue,
      );

      // Simulated cold restart: brand-new ProviderContainer over same DB.
      final container2 = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(env.db),
          clockProvider.overrideWithValue(() => currentTime),
          pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
        ],
      );
      addTearDown(container2.dispose);

      await container2.read(memberSessionProvider.notifier).loadMembers();
      final restarted = container2.read(memberSessionProvider);

      // First-run setup does NOT reopen; created manager is persisted.
      expect(restarted.needsFirstRunSetup, isFalse);
      expect(restarted.members, hasLength(1));
      expect(restarted.members.single.id, ownerId);

      // 5-minute lockout survives cold restart even with the right PIN.
      expect(restarted.isSelectedMemberLocked, isTrue);
      final blocked = await container2
          .read(memberSessionProvider.notifier)
          .submitPin('2468');
      expect(blocked.isLocked, isTrue);
    });

    testWidgets(
      'activated device hides first-run manager setup when no synced members '
      'exist yet',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = InMemoryMemberRepository();
        final lockout = InMemoryPinLockoutStore();
        final identity = DeviceIdentity(
          companyId: '01J00000000000000000000010',
          deviceId: '01J00000000000000000000020',
          branchId: '01J00000000000000000000030',
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: DateTime.utc(2026, 12, 15).millisecondsSinceEpoch,
        );

        await tester.pumpWidget(
          _wrapSunmiApp(
            home: const PinLoginScreen(),
            overrides: [
              initialDeviceIdentityProvider.overrideWithValue(identity),
              memberRepositoryProvider.overrideWithValue(repo),
              pinLockoutStoreProvider.overrideWithValue(lockout),
              pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('awaiting_member_sync_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('setup_submit_button')), findsNothing);
        expect(find.text('إعداد حساب المدير الأول'), findsNothing);

        // Retry button reloads cleanly and setupInitialManager refuses on
        // activated devices.
        await tester.tap(find.text('إعادة المحاولة'));
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PinLoginScreen)),
        );
        final blocked = await container
            .read(memberSessionProvider.notifier)
            .setupInitialManager(displayName: 'Rogue', pin: '1234');
        expect(blocked, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supports backspace/clear keypad controls, isSwitching active-member '
      'banner, and signOut',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final owner = _buildMember(
          id: _ownerId,
          name: 'أحمد علي',
          roleId: SystemRoleId.owner,
          pin: '1234',
        );
        final cashier = _buildMember(
          id: _cashierId,
          name: 'سارة محمود',
          roleId: SystemRoleId.cashier,
          pin: '5678',
        );
        final repo = InMemoryMemberRepository([owner, cashier]);
        final lockout = InMemoryPinLockoutStore();

        await tester.pumpWidget(
          _wrapSunmiApp(
            home: const PinLoginScreen(isSwitching: true),
            overrides: [
              memberRepositoryProvider.overrideWithValue(repo),
              pinLockoutStoreProvider.overrideWithValue(lockout),
              pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // Exercise digit entry, backspace, and clear.
        await _tapPinDigits(tester, '1239');
        await tester.tap(find.byKey(const Key('pin_key_backspace')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('pin_key_clear')));
        await tester.pump();

        // Log in as owner, verify switching banner appears, then sign out.
        await tester.tap(find.byKey(const Key('member_tile_$_ownerId')));
        await tester.pump();
        await _tapPinDigits(tester, '1234');
        await tester.tap(find.byKey(const Key('pin_submit_button')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('المستخدم الحالي: أحمد علي'),
          findsOneWidget,
        );

        final container = ProviderScope.containerOf(
          tester.element(find.byType(PinLoginScreen)),
        );
        container.read(memberSessionProvider.notifier).signOut();
        await tester.pumpAndSettle();
        expect(container.read(memberSessionProvider).isSignedIn, isFalse);
      },
    );

    test(
      'Member model helpers, branch filtering, and invalid inputs',
      () async {
        final manager = Member(
          id: _ownerId,
          displayName: 'خالد',
          roleId: SystemRoleId.manager,
          branchIds: const ['B1'],
          pinHash: hashPin('1234', iterations: kMinPinIterations),
          status: MemberStatus.fromCode('active'),
          createdAtMs: 1000,
          updatedAtMs: 1000,
        );
        final storekeeper = manager.copyWith(
          displayName: 'محمود سعيد',
          roleId: SystemRoleId.storekeeper,
          status: MemberStatus.fromCode('invited'),
        );
        final accountant = manager.copyWith(
          displayName: '',
          roleId: SystemRoleId.accountant,
          status: MemberStatus.fromCode('unknown_status'),
        );
        final custom = manager.copyWith(roleId: 'custom_role');

        expect(manager.isOwner, isFalse);
        expect(manager.isManagerOrOwner, isTrue);
        expect(manager.allowedInBranch('B1'), isTrue);
        expect(manager.allowedInBranch('B2'), isFalse);
        expect(manager.roleLabelAr, 'مدير');
        expect(manager.initials, 'خ');
        expect(storekeeper.roleLabelAr, 'أمين مخزن');
        expect(storekeeper.initials, 'مس');
        expect(accountant.roleLabelAr, 'محاسب');
        expect(accountant.status, MemberStatus.disabled);
        expect(accountant.initials, '?');
        expect(custom.roleLabelAr, 'custom_role');

        // Drift branch filtering & MemberSessionService validation paths.
        final env = TestEnv();
        addTearDown(env.dispose);
        final driftRepo = DriftMemberRepository(env.db);
        final driftLockout = DriftPinLockoutStore(env.db);
        await driftRepo.saveMember(manager);

        expect(await driftRepo.listActiveMembers(branchId: 'B1'), hasLength(1));
        expect(await driftRepo.listActiveMembers(branchId: 'B2'), isEmpty);

        final service = MemberSessionService(
          repository: driftRepo,
          lockoutStore: driftLockout,
          hashIterations: kMinPinIterations,
        );
        final missing = await service.signInWithPin(
          memberId: '01JMISSING0000000000000000',
          pin: '1234',
        );
        expect(missing.outcome, PinLoginOutcome.memberUnavailable);

        await expectLater(
          () => service.createInitialManager(displayName: '   ', pin: '1234'),
          throwsFormatException,
        );
        await expectLater(
          () => service.createInitialManager(displayName: 'مدير', pin: '12'),
          throwsFormatException,
        );
      },
    );

    test(
      'AppDatabase v1 -> v2 migration creates auth tables & columns',
      () async {
        // Simulate a v1 database created before TAS2-6.
        final raw = sqlite.sqlite3.openInMemory()
          ..execute('PRAGMA user_version = 1;')
          ..execute('''
        CREATE TABLE sales (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          local_uuid TEXT NOT NULL UNIQUE,
          invoice_number TEXT NOT NULL UNIQUE,
          date INTEGER NOT NULL,
          sub_total INTEGER NOT NULL,
          discount INTEGER NOT NULL DEFAULT 0,
          tax INTEGER NOT NULL DEFAULT 0,
          total INTEGER NOT NULL,
          payment_method TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'completed',
          customer_name TEXT,
          notes TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          synced_at INTEGER
        );
      ''')
          ..execute('''
        CREATE TABLE stock_movements (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          local_uuid TEXT NOT NULL UNIQUE,
          product_id INTEGER NOT NULL,
          type TEXT NOT NULL,
          quantity REAL NOT NULL,
          unit_cost INTEGER NOT NULL DEFAULT 0,
          reference_type TEXT NOT NULL,
          reference_uuid TEXT,
          note TEXT,
          balance_after REAL NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          synced_at INTEGER
        );
      ''');

        final db = AppDatabase(NativeDatabase.opened(raw));
        addTearDown(db.close);

        // Opening triggers onUpgrade(1 -> 2): new tables and columns must work.
        final repo = DriftMemberRepository(db);
        await repo.saveMember(
          _buildMember(
            id: _ownerId,
            name: 'مدير قديم',
            roleId: SystemRoleId.owner,
            pin: '1234',
          ),
        );
        expect(await repo.listActiveMembers(), hasLength(1));

        final lockStore = DriftPinLockoutStore(db);
        await lockStore.write(
          _ownerId,
          const PinLockoutRecord(failedAttempts: 2),
        );
        expect((await lockStore.read(_ownerId))?.failedAttempts, 2);
        await lockStore.clear(_ownerId);
        expect(await lockStore.read(_ownerId), isNull);
      },
    );
  });
}
