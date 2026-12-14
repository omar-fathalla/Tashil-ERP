import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../../main.dart' show TashilApp;
import '../config/app_flavor.dart';
import '../config/remote_config_provider.dart';
import '../config/remote_config_service.dart';
import 'app_check_service.dart';

/// Active [AppConfig] exposed to the widget tree and services via Riverpod.
final appConfigProvider = Provider<AppConfig>(
  (ref) => AppConfig.fromEnvironment(AppFlavor.dev),
);

/// Active [AppCheckService] exposed via Riverpod.
final appCheckServiceProvider = Provider<AppCheckService>(
  (ref) => const NoopAppCheckService(),
);

/// Handles returned by [FirebaseBootstrapper.initialize] for Riverpod wiring.
class FirebaseBootstrapResult {
  const FirebaseBootstrapResult({
    required this.appCheck,
    required this.remoteConfig,
  });

  final AppCheckService appCheck;
  final RemoteConfigService remoteConfig;
}

/// Initializes Firebase SDKs (and optionally local emulators) before `runApp`.
///
/// Injectable so widget tests can boot [TashilApp] with a fake implementation
/// without platform channels or network access.
abstract interface class FirebaseBootstrapper {
  Future<FirebaseBootstrapResult> initialize(AppConfig config);
}

/// Default production/development Firebase bootstrapper.
class DefaultFirebaseBootstrapper implements FirebaseBootstrapper {
  const DefaultFirebaseBootstrapper();

  @override
  Future<FirebaseBootstrapResult> initialize(AppConfig config) async {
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

    final appCheck = FirebaseAppCheckService(config: config);
    await appCheck.activate();

    final remoteConfig = FirebaseRemoteConfigService(config: config);
    await remoteConfig.initialize();

    return FirebaseBootstrapResult(
      appCheck: appCheck,
      remoteConfig: remoteConfig,
    );
  }
}

/// Runs [bootstrapper] for [config] and returns the root [ProviderScope] widget.
Future<Widget> buildBootstrappedApp({
  required AppConfig config,
  FirebaseBootstrapper? bootstrapper,
  List<Override> overrides = const [],
}) async {
  final runner = bootstrapper ?? const DefaultFirebaseBootstrapper();
  final result = await runner.initialize(config);
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      appCheckServiceProvider.overrideWithValue(result.appCheck),
      remoteConfigServiceProvider.overrideWithValue(result.remoteConfig),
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
