import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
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
    overrides: overrides.cast(),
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
      container.read(memberSessionProvider.notifier).refreshLockout();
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
      'sales and stock movements attribute operations to active member ULID',
      () async {
        final env = TestEnv();
        addTearDown(env.dispose);

        var activeId = _cashierId;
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

        await sales.createSale(
          SaleDraft(lines: [SaleLine(productId: p.id, quantity: 2)]),
        );

        activeId = _ownerId;
        await inventory.adjustStock(p.id, 7, note: 'جرد يومي');

        final outboxRows = await env.db.select(env.db.syncOutbox).get();
        final saleRow = outboxRows.firstWhere(
          (r) => r.entityType == EntityType.sale,
        );
        final saleJson =
            jsonDecode(saleRow.payloadJson) as Map<String, dynamic>;
        expect(saleJson['cashierMemberId'], _cashierId);
        expect(saleJson['createdBy'], _cashierId);

        final movementRows = outboxRows
            .where((r) => r.entityType == EntityType.stockMovement)
            .toList();
        final saleOutMovement = jsonDecode(
          movementRows[movementRows.length - 2].payloadJson,
        ) as Map<String, dynamic>;
        final adjustMovement =
            jsonDecode(movementRows.last.payloadJson) as Map<String, dynamic>;

        expect(saleOutMovement['createdBy'], _cashierId);
        expect(adjustMovement['createdBy'], _ownerId);
      },
    );
  });
}
