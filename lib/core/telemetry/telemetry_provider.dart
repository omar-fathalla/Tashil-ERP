import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tashil_erp/core/telemetry/telemetry_service.dart';

/// Active [TelemetryService] exposed via Riverpod.
///
/// Defaults to [NoopTelemetryService] so isolated unit tests never touch
/// Firebase SDKs; `buildBootstrappedApp` overrides it with the initialized
/// [TelemetryService] at startup.
final telemetryServiceProvider = Provider<TelemetryService>(
  (ref) => const NoopTelemetryService(),
);
