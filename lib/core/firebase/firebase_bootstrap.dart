import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../../main.dart' show TashilApp;
import '../config/app_flavor.dart';
import '../telemetry/firebase_telemetry_service.dart';
import '../telemetry/telemetry_provider.dart';
import '../telemetry/telemetry_service.dart';

/// Active [AppConfig] exposed to the widget tree and services via Riverpod.
///
/// Must be overridden by [buildBootstrappedApp] so code never silently falls
/// back to the wrong environment.
final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError(
    'appConfigProvider must be overridden by buildBootstrappedApp.',
  ),
);

/// Initializes Firebase SDKs (emulators + telemetry) before `runApp` and
/// returns the active [TelemetryService].
///
/// Injectable so widget tests can boot [TashilApp] with a fake implementation
/// without platform channels or network access.
abstract interface class FirebaseBootstrapper {
  Future<TelemetryService> initialize(AppConfig config);
}

/// Default production/development Firebase bootstrapper.
class DefaultFirebaseBootstrapper implements FirebaseBootstrapper {
  const DefaultFirebaseBootstrapper();

  @override
  Future<TelemetryService> initialize(AppConfig config) async {
    await Firebase.initializeApp(options: config.firebaseOptions);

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

    try {
      final telemetry = FirebaseTelemetryService(config: config);
      await telemetry.initialize();
      return telemetry;
    } catch (error) {
      // Telemetry failures must never block the POS from booting.
      debugPrint(
        'Telemetry initialization failed; falling back to Noop: $error',
      );
      return const NoopTelemetryService();
    }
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
  final telemetry = await runner.initialize(config);
  stopwatch.stop();
  try {
    await telemetry.recordBootstrapInit(
      durationMs: stopwatch.elapsedMilliseconds,
      flavor: config.flavor.name,
    );
  } catch (error) {
    debugPrint('Telemetry ignored bootstrap_init failure: $error');
  }
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      telemetryServiceProvider.overrideWithValue(telemetry),
      ...overrides,
    ],
    child: TashilApp(config: config),
  );
}

/// Entry-point helper shared by `main_dev.dart`, `main_prod.dart`, and `main.dart`.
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
