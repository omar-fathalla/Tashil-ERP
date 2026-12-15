import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';
import 'package:tashil_erp/features/settings/presentation/settings_screen.dart';

import '../../goldens/harness.dart';

const String _companyId = '01J0000000C0MPANYA00000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _branchId = '01J0000000BRANCH0000000001';
final DateTime _fixedTime = DateTime.utc(2026, 12, 15, 11, 30);

class _SpyPrintTelemetry extends NoopTelemetryService {
  final List<String> printedDocTypes = [];
  final List<(String docType, String errorCode)> failedPrints = [];

  @override
  Future<void> logReceiptPrinted({
    required String documentType,
    required int attemptCount,
    required int durationMs,
  }) async {
    printedDocTypes.add(documentType);
  }

  @override
  Future<void> logPrintFailed({
    required String documentType,
    required String errorCode,
    required int attemptCount,
  }) async {
    failedPrints.add((documentType, errorCode));
  }
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 200 && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

void main() {
  setUpAll(loadCairoFont);

  group('Local settings domain & Drift repository (TAS2-5)', () {
    test('formatRateBp, formatAddressJson, and model value semantics', () {
      expect(formatRateBp(0), '0%');
      expect(formatRateBp(1400), '14%');
      expect(formatRateBp(1450), '14.5%');
      expect(formatRateBp(1425), '14.25%');
      expect(formatRateBp(-500), '-5%');

      expect(formatAddressJson(null), isNull);
      expect(formatAddressJson('   '), isNull);
      expect(formatAddressJson('{invalid'), isNull);
      expect(formatAddressJson('[]'), isNull);
      expect(
        formatAddressJson(
          '{"governorate":"القاهرة","regionCity":"مدينة نصر", '
          '"street":"شارع عباس العقاد","buildingNumber":"14"}',
        ),
        '14، شارع عباس العقاد، مدينة نصر، القاهرة',
      );

      expect(PrinterPaperWidth.fromCode('80'), PrinterPaperWidth.mm80);
      expect(PrinterPaperWidth.fromCode('58'), PrinterPaperWidth.mm58);
      expect(PrinterPaperWidth.fromCode(null), PrinterPaperWidth.mm58);

      const a = LocalDeviceSettings();
      final b = a.copyWith(paperWidth: PrinterPaperWidth.mm80);
      expect(a, isNot(equals(b)));
      expect(
        b,
        equals(const LocalDeviceSettings(paperWidth: PrinterPaperWidth.mm80)),
      );
      expect(
        b.hashCode,
        equals(
          const LocalDeviceSettings(paperWidth: PrinterPaperWidth.mm80)
              .hashCode,
        ),
      );
    });

    test('DriftLocalSettingsRepository persists local_settings and watches '
        'read-only company + branch profile', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final repo = DriftLocalSettingsRepository(db, now: () => _fixedTime);
      expect(await repo.loadSettings(), const LocalDeviceSettings());
      expect(await repo.watchCompanyProfile(branchId: _branchId).first, isNull);

      await repo.setPaperWidth(PrinterPaperWidth.mm80);
      await repo.setSoundOnScan(enabled: false);
      await repo.setAutoPrintReceipt(enabled: false);

      // Fresh repository instance over the same SQLite database (cold start).
      final repo2 = DriftLocalSettingsRepository(db, now: () => _fixedTime);
      final reloaded = await repo2.loadSettings();
      expect(reloaded.paperWidth, PrinterPaperWidth.mm80);
      expect(reloaded.soundOnScan, isFalse);
      expect(reloaded.autoPrintReceipt, isFalse);

      // Seed synced company + branch rows and verify read-only projection.
      final nowMs = _fixedTime.millisecondsSinceEpoch;
      await db
          .into(db.company)
          .insert(
            CompanyCompanion.insert(
              id: _companyId,
              code: 'TSH-001',
              legalName: 'شركة تسهيل للتجارة والتوزيع',
              tradeName: 'سوبر ماركت تسهيل',
              taxRegistrationNo: const Value('123-456-789'),
              commercialRegisterNo: const Value('987654'),
              addressJson: const Value(
                '{"governorate":"القاهرة","regionCity":"المعادي"}',
              ),
              defaultVatRateBp: const Value(1450),
              receiptFooter: const Value('شكراً لزيارتكم — تسهيل'),
              createdAt: nowMs,
              updatedAt: nowMs,
            ),
          );
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: _branchId,
              name: 'فرع مدينة نصر',
              code: 'NSR',
              phone: const Value('01001234567'),
              addressJson: const Value(
                '{"governorate":"القاهرة","regionCity":"مدينة نصر", '
                '"street":"عباس العقاد"}',
              ),
              revision: 1,
              createdAt: nowMs,
              updatedAt: nowMs,
            ),
          );

      final profile = await repo2
          .watchCompanyProfile(branchId: _branchId)
          .first;
      expect(profile, isNotNull);
      expect(profile!.tradeName, 'سوبر ماركت تسهيل');
      expect(profile.legalName, 'شركة تسهيل للتجارة والتوزيع');
      expect(profile.branchName, 'فرع مدينة نصر');
      expect(profile.branchPhone, '01001234567');
      expect(profile.addressFormatted, 'عباس العقاد، مدينة نصر، القاهرة');
      expect(profile.taxRegistrationNo, '123-456-789');
      expect(profile.formattedVatRate, '14.5%');

      // Without branchId, falls back to company address cleanly.
      final companyOnly = await repo2.watchCompanyProfile().first;
      expect(companyOnly?.addressFormatted, 'المعادي، القاهرة');
    });
  });

  group('SettingsScreen widget tests (RTL 360dp, TAS2-5)', () {
    testWidgets('renders read-only company/VAT/device info, persists local '
        'settings, and runs test print (success + failure)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final nowMs = _fixedTime.millisecondsSinceEpoch;
      final memRepo = InMemoryLocalSettingsRepository(
        companyProfile: const CompanyProfileView(
          tradeName: 'تسهيل ماركت',
          legalName: 'شركة تسهيل للتجارة',
          code: 'TSH-001',
          taxRegistrationNo: '456-789-123',
          commercialRegisterNo: '555111',
          addressFormatted: 'مدينة نصر، القاهرة',
          branchName: 'فرع مدينة نصر',
          branchPhone: '01009998877',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          currency: 'EGP',
          timezone: 'Africa/Cairo',
        ),
      );
      addTearDown(memRepo.dispose);

      final identity = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D2',
        label: 'كاشير 2',
        branchName: 'فرع مدينة نصر',
        activatedAtMs: nowMs,
      );
      final fakePrinter = FakeReceiptPrinter();
      final telemetry = _SpyPrintTelemetry();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localSettingsRepositoryProvider.overrideWithValue(memRepo),
            clockProvider.overrideWithValue(() => _fixedTime),
            initialDeviceIdentityProvider.overrideWithValue(identity),
            receiptPrinterProvider.overrideWithValue(fakePrinter),
            telemetryServiceProvider.overrideWithValue(telemetry),
            memberRepositoryProvider.overrideWithValue(
              InMemoryMemberRepository(),
            ),
            pinLockoutStoreProvider.overrideWithValue(
              InMemoryPinLockoutStore(),
            ),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify RTL directionality and zero overflow on 360dp SUNMI viewport.
      expect(
        Directionality.of(tester.element(find.byType(SettingsScreen))),
        TextDirection.rtl,
      );
      expect(find.text('الإعدادات'), findsOneWidget);
      expect(find.text('تسهيل ماركت'), findsOneWidget);
      expect(find.text('شركة تسهيل للتجارة'), findsOneWidget);
      expect(find.textContaining('456-789-123'), findsOneWidget);
      expect(find.textContaining('01009998877'), findsOneWidget);
      expect(find.text('مدينة نصر، القاهرة'), findsOneWidget);

      // Scroll to VAT + Device + Printer cards.
      await tester.scrollUntilVisible(
        find.byKey(const Key('settings_vat_info_card')),
        250,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('14%'), findsOneWidget);
      expect(find.text('الأسعار شاملة الضريبة'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('settings_device_info_card')),
        250,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('D2'), findsOneWidget);
      expect(find.textContaining('tashil_$_companyId.sqlite'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('settings_test_print_button')),
        250,
      );
      await tester.pumpAndSettle();

      // Verify SUNMI 48dp minimum touch target on test print button.
      final printBtnSize = tester.getSize(
        find.byKey(const Key('settings_test_print_button')),
      );
      expect(printBtnSize.height, greaterThanOrEqualTo(TashilSizes.minTouch));

      // 80mm segment is disabled ("قريباً"); 58mm stays selected, while sound
      // and auto-print switches toggle and persist cleanly.
      expect(find.text('58 مم'), findsOneWidget);
      expect(find.text('80 مم (قريباً)'), findsOneWidget);
      await tester.tap(find.text('80 مم (قريباً)'));
      await tester.pumpAndSettle();
      expect(memRepo.current.paperWidth, PrinterPaperWidth.mm58);

      await tester.tap(find.byKey(const Key('settings_sound_on_scan_switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_auto_print_switch')));
      await tester.pumpAndSettle();

      expect(memRepo.current.soundOnScan, isFalse);
      expect(memRepo.current.autoPrintReceipt, isFalse);

      // Run test print -> succeeds via FakeReceiptPrinter + logs telemetry.
      await tester.tap(find.byKey(const Key('settings_test_print_button')));
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('settings_test_print_success_banner'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(fakePrinter.printedBitmaps, hasLength(1));
      expect(fakePrinter.cutCount, 1);
      expect(
        find.byKey(const Key('settings_test_print_success_banner')),
        findsOneWidget,
      );
      expect(telemetry.printedDocTypes, ['test_receipt']);

      // Simulate outOfPaper failure -> shows Arabic error banner + telemetry.
      fakePrinter.failOnceWith(ReceiptPrinterStatus.outOfPaper);
      await tester.tap(find.byKey(const Key('settings_test_print_button')));
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('settings_test_print_error_banner'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('settings_test_print_error_banner')),
        findsOneWidget,
      );
      expect(
        find.text(ReceiptPrinterStatus.outOfPaper.labelAr),
        findsOneWidget,
      );
      expect(telemetry.failedPrints, [('test_receipt', 'OUTOFPAPER')]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows unsynced banner offline and navigates cleanly from '
        'HomeScreen', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final memRepo = InMemoryLocalSettingsRepository();
      addTearDown(memRepo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localSettingsRepositoryProvider.overrideWithValue(memRepo),
            lowStockProvider.overrideWith(
              (_) => Stream.value(const <LowStockItem>[]),
            ),
            pendingSyncCountProvider.overrideWith((_) => Stream.value(0)),
            syncStatusSnapshotProvider.overrideWith(
              (_) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
            ),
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

      await tester.tap(find.byKey(const Key('home_settings_button')));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(
        find.byKey(const Key('settings_company_unsynced_banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('settings_vat_unsynced_banner')),
        findsOneWidget,
      );
      // Never shows fabricated 14% VAT defaults before company sync completes.
      expect(find.textContaining('14%'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
