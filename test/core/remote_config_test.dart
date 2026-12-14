import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/config/remote_config_provider.dart';
import 'package:tashil_erp/core/config/remote_config_service.dart';

void main() {
  group('RemoteConfigDefaults & template parity', () {
    test(
      'remoteconfig.template.json stays 1-to-1 with RemoteConfigDefaults',
      () {
        final file = File('remoteconfig.template.json');
        expect(file.existsSync(), isTrue);

        final decoded =
            jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        final parameters = decoded['parameters'] as Map<String, Object?>;

        expect(
          parameters.keys.toSet(),
          equals(RemoteConfigDefaults.values.keys.toSet()),
        );
      },
    );

    test('defaults are safe for offline cold start', () {
      final snapshot = RemoteConfigSnapshot.defaults();

      expect(snapshot.minAppVersion, '1.0.0');
      expect(snapshot.maxOfflineHours, 72);
      expect(snapshot.syncBatchLimit, 50);
      expect(snapshot.announcementAr, isEmpty);
      expect(snapshot.announcementEn, isEmpty);
      expect(snapshot.isFeatureEnabled(FeatureFlag.creditModule), isFalse);
      expect(snapshot.isFeatureEnabled(FeatureFlag.expensesModule), isFalse);
      expect(snapshot.isFeatureEnabled(FeatureFlag.reportsModule), isFalse);
      expect(snapshot.isFeatureEnabled(FeatureFlag.etaModule), isFalse);
      expect(snapshot.isFeatureEnabled(FeatureFlag.bluetoothScanner), isTrue);
    });
  });

  group('RemoteConfigSnapshot', () {
    test('clamps numeric bounds and parses feature flags safely', () {
      final snapshot = RemoteConfigSnapshot.fromMap({
        RemoteConfigKeys.minAppVersion: '1.2.0',
        RemoteConfigKeys.maxOfflineHours: 0,
        RemoteConfigKeys.syncBatchLimit: 999,
        RemoteConfigKeys.announcementAr: '  تحديث مهم  ',
        RemoteConfigKeys.announcementEn: 'Important update',
        FeatureFlag.creditModule.key: true,
        FeatureFlag.etaModule.key: 'true',
        FeatureFlag.bluetoothScanner.key: 'false',
      });

      expect(snapshot.minAppVersion, '1.2.0');
      expect(
        snapshot.maxOfflineHours,
        RemoteConfigDefaults.minOfflineHoursBound,
      );
      expect(snapshot.syncBatchLimit, RemoteConfigDefaults.maxSyncBatchLimit);
      expect(snapshot.announcementForLocale('ar'), 'تحديث مهم');
      expect(snapshot.announcementForLocale('en'), 'Important update');
      expect(snapshot.isFeatureEnabled(FeatureFlag.creditModule), isTrue);
      expect(snapshot.isFeatureEnabled(FeatureFlag.etaModule), isTrue);
      expect(snapshot.isFeatureEnabled(FeatureFlag.bluetoothScanner), isFalse);
    });

    test(
      'announcementForLocale falls back to Arabic when English is empty',
      () {
        final snapshot = RemoteConfigSnapshot.fromMap({
          RemoteConfigKeys.announcementAr: 'صيانة مجدولة',
          RemoteConfigKeys.announcementEn: '',
        });

        expect(snapshot.announcementForLocale('en'), 'صيانة مجدولة');
      },
    );
  });

  group('isAppVersionSupported', () {
    test(
      'compares semantic versions numerically and ignores build metadata',
      () {
        expect(isAppVersionSupported('1.0.0', '1.0.0'), isTrue);
        expect(isAppVersionSupported('1.0.0+12', '1.0.0'), isTrue);
        expect(isAppVersionSupported('1.10.0', '1.2.0'), isTrue);
        expect(isAppVersionSupported('1.2.0', '1.10.0'), isFalse);
        expect(isAppVersionSupported('2.0.0', '1.9.9'), isTrue);
        expect(isAppVersionSupported('0.9.9', '1.0.0'), isFalse);
      },
    );

    test('fails open when version string is malformed', () {
      expect(isAppVersionSupported('invalid', '1.0.0'), isTrue);
      expect(isAppVersionSupported('1.0.0', 'not-a-version'), isTrue);
    });
  });

  group('InMemoryRemoteConfigService & Riverpod', () {
    test(
      'serves offline defaults when refresh throws and emits on success',
      () async {
        var online = false;
        final service = InMemoryRemoteConfigService(
          onRefresh: () async {
            if (!online) throw const SocketException('offline');
            return {
              RemoteConfigKeys.syncBatchLimit: 80,
              FeatureFlag.creditModule.key: true,
            };
          },
        );

        final container = ProviderContainer(
          overrides: [remoteConfigServiceProvider.overrideWithValue(service)],
        );
        addTearDown(container.dispose);

        await service.initialize();
        expect(await service.refresh(), isFalse);
        expect(
          container.read(remoteConfigProvider).syncBatchLimit,
          RemoteConfigDefaults.syncBatchLimit,
        );

        online = true;
        final emitted = expectLater(
          service.snapshots,
          emits(
            isA<RemoteConfigSnapshot>()
                .having((s) => s.syncBatchLimit, 'syncBatchLimit', 80)
                .having(
                  (s) => s.isFeatureEnabled(FeatureFlag.creditModule),
                  'creditModule',
                  isTrue,
                ),
          ),
        );
        expect(await service.refresh(), isTrue);
        await emitted;
        await service.dispose();
      },
    );
  });
}
