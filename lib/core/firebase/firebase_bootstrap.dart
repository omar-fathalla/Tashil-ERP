import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/device_storage.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/config/remote_config_provider.dart';
import 'package:tashil_erp/core/config/remote_config_service.dart';
import 'package:tashil_erp/core/firebase/app_check_service.dart';
import 'package:tashil_erp/core/telemetry/firebase_telemetry_service.dart';
import 'package:tashil_erp/core/telemetry/telemetry_provider.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/main.dart' show TashilApp;

/// Active [AppConfig] exposed to the widget tree and services via Riverpod.
///
/// Must be overridden by [buildBootstrappedApp] so code never silently falls
/// back to the wrong environment.
final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError(
    'appConfigProvider must be overridden by buildBootstrappedApp.',
  ),
);

/// Active [AppCheckService] exposed via Riverpod.
final appCheckServiceProvider = Provider<AppCheckService>(
  (ref) => const NoopAppCheckService(),
);

/// Handles returned by [FirebaseBootstrapper.initialize] for Riverpod wiring.
class FirebaseBootstrapResult {
  const new({
    required this.telemetry,
    required this.appCheck,
    required this.remoteConfig,
    this.deviceStorage,
    this.initialDeviceIdentity,
  });

  final TelemetryService telemetry;
  final AppCheckService appCheck;
  final RemoteConfigService remoteConfig;
  final DeviceIdentityStorage? deviceStorage;
  final DeviceIdentity? initialDeviceIdentity;
}

/// Initializes Firebase SDKs (emulators, telemetry, App Check, Remote Config)
/// before `runApp` and returns the active service handles.
///
/// Injectable so widget tests can boot [TashilApp] with a fake implementation
/// without platform channels or network access.
abstract interface class FirebaseBootstrapper {
  Future<FirebaseBootstrapResult> initialize(AppConfig config);
}

/// Default production/development Firebase bootstrapper.
class DefaultFirebaseBootstrapper implements FirebaseBootstrapper {
  const new({
    this.telemetryFactory,
    this.appCheckFactory,
    this.remoteConfigFactory,
    this.deviceStorageFactory,
    this.skipFirebaseCoreInit = false,
    this.hasFirebaseApps,
    this.reuseDefaultFirebaseApp,
    this.initializeFirebaseApp,
  });

  final Future<TelemetryService> Function(AppConfig config)? telemetryFactory;
  final AppCheckService Function(AppConfig config)? appCheckFactory;
  final RemoteConfigService Function(AppConfig config)? remoteConfigFactory;
  final DeviceIdentityStorage Function(AppConfig config)? deviceStorageFactory;

  /// Test-only switch to exercise telemetry / App Check / Remote Config
  /// error-fallback paths without invoking native `Firebase.initializeApp`.
  final bool skipFirebaseCoreInit;

  /// Optional test hook overriding `Firebase.apps.isNotEmpty`.
  final bool Function()? hasFirebaseApps;

  /// Optional test hook overriding `Firebase.app` when reusing `[DEFAULT]`.
  final void Function()? reuseDefaultFirebaseApp;

  /// Optional test hook overriding `Firebase.initializeApp`.
  final Future<void> Function(FirebaseOptions options)? initializeFirebaseApp;

  @override
  Future<FirebaseBootstrapResult> initialize(AppConfig config) async {
    if (!skipFirebaseCoreInit) {
      final hasApps = hasFirebaseApps?.call() ?? Firebase.apps.isNotEmpty;
      if (hasApps) {
        (reuseDefaultFirebaseApp ?? Firebase.app)();
      } else {
        try {
          await (initializeFirebaseApp ??
              (options) => Firebase.initializeApp(options: options))(
            config.firebaseOptions,
          );
        } on FirebaseException catch (error) {
          if (error.code != 'duplicate-app') rethrow;
          (reuseDefaultFirebaseApp ?? Firebase.app)();
        }
      }

      if (config.useEmulator) {
        await FirebaseAuth.instance.useAuthEmulator(
          config.emulatorHost,
          AppConfig.authEmulatorPort,
        );
        FirebaseFirestore.instance.useFirestoreEmulator(
          config.emulatorHost,
          AppConfig.firestoreEmulatorPort,
        );
        FirebaseFunctions.instanceFor(region: config.functionsRegion)
            .useFunctionsEmulator(
              config.emulatorHost,
              AppConfig.functionsEmulatorPort,
            );
      }
    }

    // Initialize telemetry first (fail-open to Noop) so subsequent non-fatal
    // App Check or Remote Config setup errors can be recorded to Crashlytics.
    TelemetryService activeTelemetry;
    try {
      if (telemetryFactory != null) {
        activeTelemetry = await telemetryFactory!(config);
      } else {
        final telemetry = FirebaseTelemetryService(config: config);
        await telemetry.initialize();
        activeTelemetry = telemetry;
      }
    } on Object catch (error) {
      debugPrint(
        'Telemetry initialization failed; falling back to Noop: $error',
      );
      activeTelemetry = const NoopTelemetryService();
    }

    // Fail-open guards: neither App Check (e.g. Play Services unavailable) nor
    // Remote Config failures may ever prevent an offline cashier from opening
    // the POS.
    AppCheckService activeAppCheck;
    try {
      final candidate =
          appCheckFactory?.call(config) ??
          FirebaseAppCheckService(config: config);
      await candidate.activate();
      activeAppCheck = candidate;
    } on Object catch (error, stackTrace) {
      debugPrint('App Check activation failed; falling back to Noop: $error');
      await activeTelemetry.recordError(
        error,
        stackTrace,
        reason: 'App Check activation failed at startup',
      );
      activeAppCheck = const NoopAppCheckService();
    }

    RemoteConfigService activeRemoteConfig;
    try {
      final candidate =
          remoteConfigFactory?.call(config) ??
          FirebaseRemoteConfigService(config: config);
      await candidate.initialize();
      activeRemoteConfig = candidate;
    } on Object catch (error, stackTrace) {
      debugPrint(
        'Remote Config initialization failed; falling back to local defaults: '
        '$error',
      );
      await activeTelemetry.recordError(
        error,
        stackTrace,
        reason: 'Remote Config initialization failed at startup',
      );
      final fallback = InMemoryRemoteConfigService();
      await fallback.initialize();
      activeRemoteConfig = fallback;
    }

    final activeDeviceStorage =
        deviceStorageFactory?.call(config) ??
        (skipFirebaseCoreInit
            ? InMemoryDeviceIdentityStorage()
            : SecureDeviceIdentityStorage());
    DeviceIdentity? storedIdentity;
    try {
      storedIdentity = await activeDeviceStorage.read();
      if (storedIdentity != null) {
        await activeTelemetry.setDeviceContext(
          deviceId: storedIdentity.deviceId,
          companyId: storedIdentity.companyId,
          branchId: storedIdentity.branchId,
        );
      }
    } on Object catch (error) {
      debugPrint(
        'Device identity restoration failed; continuing unactivated: $error',
      );
    }

    return FirebaseBootstrapResult(
      telemetry: activeTelemetry,
      appCheck: activeAppCheck,
      remoteConfig: activeRemoteConfig,
      deviceStorage: activeDeviceStorage,
      initialDeviceIdentity: storedIdentity,
    );
  }
}

/// Runs [bootstrapper] for [config], records `bootstrap_init` timing safely,
/// and returns the root [ProviderScope] widget.
Future<Widget> buildBootstrappedApp({
  required AppConfig config,
  FirebaseBootstrapper? bootstrapper,
  List<Override> overrides = const [],
}) async {
  final stopwatch = Stopwatch()..start();
  final runner = bootstrapper ?? const DefaultFirebaseBootstrapper();
  final result = await runner.initialize(config);
  stopwatch.stop();
  try {
    await result.telemetry.recordBootstrapInit(
      durationMs: stopwatch.elapsedMilliseconds,
      flavor: config.flavor.name,
    );
  } on Object catch (error) {
    debugPrint('Telemetry ignored bootstrap_init failure: $error');
  }
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      telemetryServiceProvider.overrideWithValue(result.telemetry),
      appCheckServiceProvider.overrideWithValue(result.appCheck),
      remoteConfigServiceProvider.overrideWithValue(result.remoteConfig),
      if (result.deviceStorage != null)
        deviceIdentityStorageProvider.overrideWithValue(result.deviceStorage!),
      initialDeviceIdentityProvider.overrideWithValue(
        result.initialDeviceIdentity,
      ),
      ...overrides,
    ],
    child: TashilApp(config: config),
  );
}

/// Entry-point helper shared by `main_dev.dart`, `main_prod.dart`, and
/// `main.dart`.
Future<void> bootstrapAndRun(
  AppConfig config, {
  FirebaseBootstrapper? bootstrapper,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final app = await buildBootstrappedApp(
    config: config,
    bootstrapper: bootstrapper,
  );
  runApp(app);
}
