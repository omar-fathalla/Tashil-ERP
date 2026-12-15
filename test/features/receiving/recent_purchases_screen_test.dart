import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/receiving/data/purchase_service.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/presentation/recent_purchases_screen.dart';

const _nowMs = 1765792800000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _storekeeperId = '01J0000000MEMBER0000000002';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';

final _identity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
  branchName: 'الفرع الرئيسي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _nowMs,
);

class _FixedActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _FixedSession extends MemberSessionNotifier {
  new(this._member);
  final Member _member;

  @override
  MemberSessionState build() => MemberSessionState(activeMember: _member);
}

Future<CommittedPurchase> _seedPurchase(AppDatabase db) async {
  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitPiece,
          name: 'قطعة',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodMilk,
          name: 'لبن جهينة 1 لتر',
          baseUnitId: _unitPiece,
          sellingPrice: 4500,
          costPrice: const Value(1000),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  return await PurchaseService(
    db,
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
  ).commitPurchase(
    branchId: _branchId,
    deviceId: _deviceId,
    createdBy: _ownerId,
    supplierName: 'شركة الألبان المتحدة',
    invoicePrefix: 'PUR-D1',
    lines: const <PurchaseLineInput>[
      PurchaseLineInput(
        productId: _prodMilk,
        quantityMilli: 10000,
        purchaseUnitCost: 1000,
      ),
    ],
  );
}

Widget _buildHost({required AppDatabase db, required Member member}) {
  final roles = <Role>[
    Role(
      id: SystemRoleId.owner,
      name: 'المالك',
      permissions: AppPermission.all.toList(),
      maxDiscountBp: 10000,
      isSystem: true,
      createdAtMs: _nowMs,
      updatedAtMs: _nowMs,
    ),
    const Role(
      id: SystemRoleId.storekeeper,
      name: 'أمين مخزن',
      permissions: <String>[
        AppPermission.receivingView,
        AppPermission.receivingCreate,
      ],
      maxDiscountBp: 0,
      isSystem: true,
      createdAtMs: _nowMs,
      updatedAtMs: _nowMs,
    ),
  ];

  return ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(
        () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      ),
      isOnlineProvider.overrideWithValue(false),
      enabledModulesProvider.overrideWithValue(const <String>{
        AppModule.core,
        AppModule.products,
        AppModule.inventory,
        AppModule.receiving,
      }),
      deviceActivationProvider.overrideWith(
        () => _FixedActivation(DeviceActivationState.fromIdentity(_identity)),
      ),
      roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository(roles)),
      memberRepositoryProvider.overrideWithValue(
        InMemoryMemberRepository(<Member>[member]),
      ),
      memberSessionProvider.overrideWith(() => _FixedSession(member)),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: const Size(360, 780)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: const RecentPurchasesScreen(),
    ),
  );
}

void main() {
  group('RecentPurchasesScreen void flow (SUNMI V3 360dp RTL, TAS2-20)', () {
    testWidgets(
      'owner voids invoice with reason, marks it cancelled without deleting, '
      'and reverses local stock',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final purchase = await _seedPurchase(db);

        const owner = Member(
          id: _ownerId,
          displayName: 'أحمد المالك',
          roleId: SystemRoleId.owner,
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );

        await tester.pumpWidget(_buildHost(db: db, member: owner));
        await tester.pumpAndSettle();

        expect(
          find.byKey(Key('recent_purchase_card_${purchase.id}')),
          findsOneWidget,
        );
        expect(find.text('نشطة'), findsOneWidget);

        // Open details sheet and tap "إلغاء فاتورة".
        await tester.tap(
          find.byKey(Key('recent_purchase_card_${purchase.id}')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('purchase_details_void_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('purchase_details_void_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('purchase_void_confirm_dialog')),
          findsOneWidget,
        );
        // Dismiss button is explicitly labeled "رجوع" (not ambiguous "إلغاء")
        // and closes the dialog without voiding.
        expect(
          find.descendant(
            of: find.byKey(const Key('purchase_void_cancel_button')),
            matching: find.text('رجوع'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('purchase_void_cancel_button')));
        await tester.pumpAndSettle();
        expect(await db.select(db.purchaseVoids).get(), isEmpty);

        // Re-open details -> void confirm -> enter reason -> confirm!
        await tester.tap(
          find.byKey(Key('recent_purchase_card_${purchase.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('purchase_details_void_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('purchase_void_reason_field')),
          'خطأ إدخال كمية',
        );
        await tester.tap(find.byKey(const Key('purchase_void_confirm_button')));
        await tester.pumpAndSettle();

        // Invoice stays visible (never deleted) and updates live to "ملغاة"!
        expect(
          find.byKey(Key('recent_purchase_card_${purchase.id}')),
          findsOneWidget,
        );
        expect(find.text('ملغاة'), findsOneWidget);

        // Stock restored 10000 -> 0 and purchase_voids row written.
        expect(
          await StockReader(db)
              .available(branchId: _branchId, productId: _prodMilk),
          0,
        );
        expect(await db.select(db.purchaseVoids).get(), hasLength(1));
        expect(await db.select(db.purchases).get(), hasLength(1));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets('hides void button for storekeeper lacking receiving.void', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final purchase = await _seedPurchase(db);

      const storekeeper = Member(
        id: _storekeeperId,
        displayName: 'كريم أمين المخزن',
        roleId: SystemRoleId.storekeeper,
        status: MemberStatus.active,
        createdAtMs: _nowMs,
        updatedAtMs: _nowMs,
      );

      await tester.pumpWidget(_buildHost(db: db, member: storekeeper));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(Key('recent_purchase_card_${purchase.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('purchase_details_sheet')), findsOneWidget);
      expect(
        find.byKey(const Key('purchase_details_void_button')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });
  });
}
