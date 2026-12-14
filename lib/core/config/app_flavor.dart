import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

import '../../firebase_options_dev.dart';
import '../../firebase_options_prod.dart';

/// Build flavor identifying which Firebase environment the app connects to.
enum AppFlavor { dev, prod }

/// Immutable runtime configuration for the current flavor and emulator mode.
class AppConfig {
  const AppConfig({
    required this.flavor,
    required this.firebaseOptions,
    this.useEmulator = false,
    this.emulatorHost = defaultEmulatorHost,
    this.functionsRegion = defaultFunctionsRegion,
  });

  /// Locked Cloud Functions & Firestore region (docs/decisions.md).
  static const String defaultFunctionsRegion = 'europe-west1';

  /// Default host loopback from an Android Emulator to the developer machine.
  /// Physical devices (SUNMI V3) can pass `--dart-define=EMULATOR_HOST=127.0.0.1`
  /// with `adb reverse` or the workstation LAN IP.
  static const String defaultEmulatorHost = '10.0.2.2';

  static const int authEmulatorPort = 9099;
  static const int firestoreEmulatorPort = 8080;
  static const int functionsEmulatorPort = 5001;

  /// Builds an [AppConfig] for [flavor] using `--dart-define` flags:
  /// - `USE_EMULATOR=true` (honored only in [AppFlavor.dev] for safety)
  /// - `EMULATOR_HOST=<host>` (defaults to `10.0.2.2`)
  factory AppConfig.fromEnvironment(
    AppFlavor flavor, {
    bool? useEmulator,
    String? emulatorHost,
    FirebaseOptions? firebaseOptions,
  }) {
    final requestedEmulator =
        useEmulator ??
        const bool.fromEnvironment('USE_EMULATOR', defaultValue: false);
    final rawHost =
        emulatorHost ??
        const String.fromEnvironment(
          'EMULATOR_HOST',
          defaultValue: defaultEmulatorHost,
        );
    final resolvedHost = rawHost.trim().isEmpty
        ? defaultEmulatorHost
        : rawHost.trim();

    final options =
        firebaseOptions ??
        switch (flavor) {
          AppFlavor.dev => DefaultFirebaseOptionsDev.android,
          AppFlavor.prod => DefaultFirebaseOptionsProd.android,
        };

    return AppConfig(
      flavor: flavor,
      firebaseOptions: options,
      // Guardrail: prod builds never connect to local emulators.
      useEmulator: flavor == AppFlavor.dev && requestedEmulator,
      emulatorHost: resolvedHost,
    );
  }

  final AppFlavor flavor;
  final FirebaseOptions firebaseOptions;
  final bool useEmulator;
  final String emulatorHost;
  final String functionsRegion;

  bool get isDev => flavor == AppFlavor.dev;
  bool get isProd => flavor == AppFlavor.prod;
  String get projectId => firebaseOptions.projectId;
}
