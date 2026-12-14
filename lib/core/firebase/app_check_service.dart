import 'package:firebase_app_check/firebase_app_check.dart';

import '../config/app_flavor.dart';

/// App Check attestation mode resolved from the current [AppConfig].
enum AppCheckMode {
  /// Production Play Integrity attestation for real Android / SUNMI V3 builds.
  playIntegrity,

  /// Debug provider for `dev` builds connected to `tashil-erp-dev`.
  debug,

  /// Disabled when running against the local Firebase Emulator Suite.
  disabled,
}

/// Resolves which App Check mode applies to [config].
///
/// - Local emulator runs (`useEmulator == true`) skip external attestation.
/// - `prod` always uses Play Integrity (never the debug provider).
/// - `dev` (non-emulator) uses the Android debug provider.
AppCheckMode resolveAppCheckMode(AppConfig config) {
  if (config.useEmulator) {
    return AppCheckMode.disabled;
  }
  return config.isProd ? AppCheckMode.playIntegrity : AppCheckMode.debug;
}

/// Activates Firebase App Check so Firestore and Cloud Functions accept traffic
/// only from genuine builds of Tashil ERP.
abstract interface class AppCheckService {
  AppCheckMode get mode;
  bool get isActivated;

  Future<void> activate();
}

/// Production/dev [AppCheckService] backed by `firebase_app_check`.
class FirebaseAppCheckService implements AppCheckService {
  FirebaseAppCheckService({
    required this.config,
    FirebaseAppCheck? appCheck,
    String? debugToken,
  }) : _appCheck = appCheck ?? FirebaseAppCheck.instance,
       _debugToken =
           debugToken ??
           const String.fromEnvironment(
             'APP_CHECK_DEBUG_TOKEN',
             defaultValue: '',
           );

  final AppConfig config;
  final FirebaseAppCheck _appCheck;
  final String _debugToken;

  bool _activated = false;

  @override
  AppCheckMode get mode => resolveAppCheckMode(config);

  @override
  bool get isActivated => _activated;

  @override
  Future<void> activate() async {
    final resolvedMode = mode;
    if (resolvedMode == AppCheckMode.disabled) {
      return;
    }

    final trimmedToken = _debugToken.trim();
    final AndroidAppCheckProvider androidProvider = switch (resolvedMode) {
      AppCheckMode.playIntegrity => const AndroidPlayIntegrityProvider(),
      AppCheckMode.debug => AndroidDebugProvider(
        debugToken: trimmedToken.isEmpty ? null : trimmedToken,
      ),
      AppCheckMode.disabled => throw StateError(
        'Unreachable: disabled AppCheckMode returns before provider selection.',
      ),
    };

    await _appCheck.activate(providerAndroid: androidProvider);
    await _appCheck.setTokenAutoRefreshEnabled(true);
    _activated = true;
  }
}

/// Safe no-op [AppCheckService] for unit/widget tests.
class NoopAppCheckService implements AppCheckService {
  const NoopAppCheckService({this.mode = AppCheckMode.disabled});

  @override
  final AppCheckMode mode;

  @override
  bool get isActivated => false;

  @override
  Future<void> activate() async {}
}
