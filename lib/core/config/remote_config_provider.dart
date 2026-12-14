import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tashil_erp/core/config/remote_config_service.dart';

/// Active [RemoteConfigService] instance (overridden by
/// `buildBootstrappedApp`).
final remoteConfigServiceProvider = Provider<RemoteConfigService>((ref) {
  final service = InMemoryRemoteConfigService();
  ref.onDispose(service.dispose);
  return service;
});

/// Live stream of [RemoteConfigSnapshot] updates from
/// [remoteConfigServiceProvider].
final remoteConfigUpdatesProvider = StreamProvider<RemoteConfigSnapshot>(
  (ref) => ref.watch(remoteConfigServiceProvider).snapshots,
);

/// Synchronous access to the latest active [RemoteConfigSnapshot].
///
/// Falls back immediately to `service.current` (local defaults or cached
/// values)
/// so offline UI never blocks on a loading state.
final remoteConfigProvider = Provider<RemoteConfigSnapshot>((ref) {
  final service = ref.watch(remoteConfigServiceProvider);
  final latest = ref.watch(remoteConfigUpdatesProvider);
  return latest.asData?.value ?? service.current;
});
