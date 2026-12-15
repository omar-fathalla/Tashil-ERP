import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/color_schemes.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/auth/presentation/device_activation_screen.dart';
import 'package:tashil_erp/features/auth/presentation/pin_login_screen.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/playground/playground_screen.dart';

class _TestCrashTelemetry extends NoopTelemetryService {
  int testCrashCalls = 0;

  @override
  void triggerTestCrash() {
    testCrashCalls++;
  }
}

void main() {
  group('HomeScreen (v1 LowStockItem & states)', () {
    testWidgets('renders LowStockItem rows formatting integer, fractional, '
        'and negative *Milli quantities in RTL 360dp', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final identity = DeviceIdentity(
        companyId: '01J0000000C0MPANYA00000001',
        deviceId: '01J0000000DEV1CE0000000001',
        branchId: '01J0000000BRANCH0000000001',
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: 1700000000000,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialDeviceIdentityProvider.overrideWithValue(identity),
            memberRepositoryProvider.overrideWithValue(
              InMemoryMemberRepository(),
            ),
            pinLockoutStoreProvider.overrideWithValue(
              InMemoryPinLockoutStore(),
            ),
            roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository()),
            sensitiveAuditRepositoryProvider.overrideWithValue(
              InMemorySensitiveAuditRepository(),
            ),
            lowStockProvider.overrideWith(
              (_) => Stream.value(const <LowStockItem>[
                LowStockItem(
                  productId: '01J000000000000000000000P1',
                  name: 'لبن 1 لتر',
                  minStockMilli: 5000,
                  availableMilli: 2000,
                  unitName: 'قطعة',
                ),
                LowStockItem(
                  productId: '01J000000000000000000000P2',
                  name: 'جبنة رومي',
                  minStockMilli: 2500,
                  availableMilli: 1250,
                  unitName: 'كجم',
                ),
                LowStockItem(
                  productId: '01J000000000000000000000P3',
                  name: 'زيت ذرة',
                  minStockMilli: 3000,
                  availableMilli: -500,
                  unitName: 'زجاجة',
                ),
              ]),
            ),
            pendingSyncCountProvider.overrideWith((_) => Stream.value(4)),
            syncStatusSnapshotProvider.overrideWith(
              (_) => Stream.value(
                SyncStatusSnapshot(
                  pendingCount: 4,
                  poisonCount: 1,
                  failedCount: 2,
                  lastSyncAtMs: DateTime.utc(
                    2026,
                    12,
                    15,
                    10,
                    30,
                  ).millisecondsSinceEpoch,
                  clockSkew: true,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('4'), findsOneWidget);
      expect(find.textContaining('آخر مزامنة:'), findsOneWidget);
      expect(find.textContaining('متوقفة: 1'), findsOneWidget);
      expect(find.textContaining('فشل: 2'), findsOneWidget);
      expect(find.textContaining('ساعة الجهاز غير مضبوطة'), findsOneWidget);
      // Falls back to identity.label when branchName is null.
      expect(find.text('كاشير 1'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('لبن 1 لتر'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('لبن 1 لتر'), findsOneWidget);
      expect(find.text('الحد الأدنى: 5'), findsOneWidget);
      expect(find.text('2 قطعة'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('زيت ذرة'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('جبنة رومي'), findsOneWidget);
      expect(find.text('الحد الأدنى: 2.5'), findsOneWidget);
      expect(find.text('1.25 كجم'), findsOneWidget);

      expect(find.text('زيت ذرة'), findsOneWidget);
      expect(find.text('-0.5 زجاجة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'renders loading, error, revoked states and navigation actions',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final spyTelemetry = _TestCrashTelemetry();
        final revokedIdentity = DeviceIdentity(
          companyId: '01J0000000C0MPANYA00000001',
          deviceId: '01J0000000DEV1CE0000000001',
          branchId: '01J0000000BRANCH0000000001',
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: 1700000000000,
          isRevoked: true,
        );

        final lowController = StreamController<List<LowStockItem>>();
        addTearDown(lowController.close);
        final colorController = TashilColorController();
        addTearDown(colorController.dispose);

        await tester.pumpWidget(
          ProviderScope(
            retry: (retryCount, error) => null,
            overrides: [
              initialDeviceIdentityProvider.overrideWithValue(revokedIdentity),
              telemetryServiceProvider.overrideWithValue(spyTelemetry),
              memberRepositoryProvider.overrideWithValue(
                InMemoryMemberRepository(),
              ),
              pinLockoutStoreProvider.overrideWithValue(
                InMemoryPinLockoutStore(),
              ),
              roleRepositoryProvider.overrideWithValue(
                InMemoryRoleRepository(),
              ),
              sensitiveAuditRepositoryProvider.overrideWithValue(
                InMemorySensitiveAuditRepository(),
              ),
              lowStockProvider.overrideWith((_) => lowController.stream),
              pendingSyncCountProvider.overrideWith(
                (_) => Stream<int>.error('sync-err'),
              ),
              syncStatusSnapshotProvider.overrideWith(
                (_) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
              ),
            ],
            child: TashilColorScope(
              controller: colorController,
              builder: (context, themes) => MaterialApp(
                locale: TashilLocale.arabic,
                supportedLocales: TashilLocale.supported,
                localizationsDelegates: TashilLocale.delegates,
                theme: themes.light,
                home: const HomeScreen(),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('تم إلغاء تفعيل الجهاز'), findsOneWidget);
        expect(find.text('لم تتم المزامنة بعد'), findsOneWidget);
        expect(find.text('!'), findsOneWidget);

        // Push error into lowStock stream.
        lowController.addError('db-failed');
        await tester.pump();
        await tester.pump();
        await tester.scrollUntilVisible(
          find.text('db-failed'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        expect(find.text('db-failed'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('لم يتم تسجيل دخول كاشير'),
          -120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();

        // Trigger Crashlytics test action.
        await tester.tap(find.byTooltip('اختبار Crashlytics (Dev)'));
        await tester.pump();
        expect(spyTelemetry.testCrashCalls, 1);

        // Open PlaygroundScreen and return.
        await tester.tap(find.byTooltip('مكونات Material 3'));
        await tester.pumpAndSettle();
        expect(find.byType(PlaygroundScreen), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();

        // Open DeviceActivationScreen from app bar icon and return.
        await tester.tap(find.byTooltip('تفعيل الجهاز'));
        await tester.pumpAndSettle();
        expect(find.byType(DeviceActivationScreen), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();

        // Open PinLoginScreen from the member card.
        await tester.tap(find.text('لم يتم تسجيل دخول كاشير'));
        await tester.pumpAndSettle();
        expect(find.byType(PinLoginScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
