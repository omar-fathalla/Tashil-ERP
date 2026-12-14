import 'dart:async';

import 'package:firebase_remote_config/firebase_remote_config.dart';

import 'app_flavor.dart';

/// Feature flags for gradual rollout of Tashil ERP modules via Remote Config.
enum FeatureFlag {
  creditModule('flag_credit_module', false),
  expensesModule('flag_expenses_module', false),
  reportsModule('flag_reports_module', false),
  etaModule('flag_eta_module', false),
  bluetoothScanner('flag_bluetooth_scanner', true);

  const FeatureFlag(this.key, this.defaultValue);

  final String key;
  final bool defaultValue;
}

/// Canonical Firebase Remote Config parameter keys.
abstract final class RemoteConfigKeys {
  static const String minAppVersion = 'min_app_version';
  static const String maxOfflineHours = 'max_offline_hours';
  static const String syncBatchLimit = 'sync_batch_limit';
  static const String announcementAr = 'announcement_ar';
  static const String announcementEn = 'announcement_en';
}

/// Local offline-first defaults matching `remoteconfig.template.json`.
abstract final class RemoteConfigDefaults {
  static const String minAppVersion = '1.0.0';
  static const int maxOfflineHours = 72;
  static const int syncBatchLimit = 50;
  static const String announcementAr = '';
  static const String announcementEn = '';

  static const int minOfflineHoursBound = 1;
  static const int maxOfflineHoursBound = 720;
  static const int minSyncBatchLimit = 1;
  static const int maxSyncBatchLimit = 200;

  static final Map<String, Object> values = Map<String, Object>.unmodifiable({
    RemoteConfigKeys.minAppVersion: minAppVersion,
    RemoteConfigKeys.maxOfflineHours: maxOfflineHours,
    RemoteConfigKeys.syncBatchLimit: syncBatchLimit,
    RemoteConfigKeys.announcementAr: announcementAr,
    RemoteConfigKeys.announcementEn: announcementEn,
    for (final flag in FeatureFlag.values) flag.key: flag.defaultValue,
  });
}

/// Compares semantic versions (`major.minor.patch`, ignoring optional `+build`).
///
/// Returns `true` when [currentVersion] >= [minVersion]. Falls back to `true`
/// if either string cannot be parsed so a malformed remote value never locks
/// out a cashier offline.
bool isAppVersionSupported(String currentVersion, String minVersion) {
  final current = _parseSemVer(currentVersion);
  final minimum = _parseSemVer(minVersion);
  if (current == null || minimum == null) {
    return true;
  }
  for (var i = 0; i < 3; i++) {
    if (current[i] != minimum[i]) {
      return current[i] > minimum[i];
    }
  }
  return true;
}

List<int>? _parseSemVer(String raw) {
  final clean = raw.trim().split('+').first.split('-').first;
  final parts = clean.split('.');
  if (parts.isEmpty || parts.length > 3) return null;
  final parsed = <int>[];
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0) return null;
    parsed.add(value);
  }
  while (parsed.length < 3) {
    parsed.add(0);
  }
  return parsed;
}

/// Immutable, validated snapshot of active Remote Config settings & flags.
class RemoteConfigSnapshot {
  RemoteConfigSnapshot({
    required this.minAppVersion,
    required int maxOfflineHours,
    required int syncBatchLimit,
    required this.announcementAr,
    required this.announcementEn,
    required Map<FeatureFlag, bool> flags,
  }) : maxOfflineHours = maxOfflineHours.clamp(
         RemoteConfigDefaults.minOfflineHoursBound,
         RemoteConfigDefaults.maxOfflineHoursBound,
       ),
       syncBatchLimit = syncBatchLimit.clamp(
         RemoteConfigDefaults.minSyncBatchLimit,
         RemoteConfigDefaults.maxSyncBatchLimit,
       ),
       flags = Map<FeatureFlag, bool>.unmodifiable(flags);

  factory RemoteConfigSnapshot.defaults() => RemoteConfigSnapshot(
    minAppVersion: RemoteConfigDefaults.minAppVersion,
    maxOfflineHours: RemoteConfigDefaults.maxOfflineHours,
    syncBatchLimit: RemoteConfigDefaults.syncBatchLimit,
    announcementAr: RemoteConfigDefaults.announcementAr,
    announcementEn: RemoteConfigDefaults.announcementEn,
    flags: {for (final flag in FeatureFlag.values) flag: flag.defaultValue},
  );

  factory RemoteConfigSnapshot.fromMap(Map<String, Object?> map) {
    final rawVersion = map[RemoteConfigKeys.minAppVersion];
    final version = rawVersion is String && rawVersion.trim().isNotEmpty
        ? rawVersion.trim()
        : RemoteConfigDefaults.minAppVersion;

    return RemoteConfigSnapshot(
      minAppVersion: version,
      maxOfflineHours: _readInt(
        map[RemoteConfigKeys.maxOfflineHours],
        RemoteConfigDefaults.maxOfflineHours,
      ),
      syncBatchLimit: _readInt(
        map[RemoteConfigKeys.syncBatchLimit],
        RemoteConfigDefaults.syncBatchLimit,
      ),
      announcementAr: _readString(
        map[RemoteConfigKeys.announcementAr],
        RemoteConfigDefaults.announcementAr,
      ),
      announcementEn: _readString(
        map[RemoteConfigKeys.announcementEn],
        RemoteConfigDefaults.announcementEn,
      ),
      flags: {
        for (final flag in FeatureFlag.values)
          flag: _readBool(map[flag.key], flag.defaultValue),
      },
    );
  }

  final String minAppVersion;
  final int maxOfflineHours;
  final int syncBatchLimit;
  final String announcementAr;
  final String announcementEn;
  final Map<FeatureFlag, bool> flags;

  bool isFeatureEnabled(FeatureFlag flag) => flags[flag] ?? flag.defaultValue;

  /// Returns the localized announcement banner, falling back to Arabic first
  /// (per Tashil ERP Arabic-first UX) when the requested locale is empty.
  String announcementForLocale(String languageCode) {
    if (languageCode.toLowerCase().startsWith('en') &&
        announcementEn.isNotEmpty) {
      return announcementEn;
    }
    return announcementAr.isNotEmpty ? announcementAr : announcementEn;
  }

  static int _readInt(Object? value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }

  static String _readString(Object? value, String fallback) {
    if (value is String) return value.trim();
    return fallback;
  }

  static bool _readBool(Object? value, bool fallback) {
    if (value is bool) return value;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    return fallback;
  }
}

/// Offline-first Remote Config contract for feature flags and operational limits.
abstract interface class RemoteConfigService {
  RemoteConfigSnapshot get current;
  Stream<RemoteConfigSnapshot> get snapshots;

  /// Loads in-app defaults and activates any locally cached values immediately
  /// without blocking offline startup; schedules a background fetch when online.
  Future<void> initialize();

  /// Attempts to fetch and activate new values; returns `false` on offline/error.
  Future<bool> refresh();

  Future<void> dispose();
}

/// Production/dev [RemoteConfigService] backed by `firebase_remote_config`.
class FirebaseRemoteConfigService implements RemoteConfigService {
  FirebaseRemoteConfigService({
    required this.config,
    FirebaseRemoteConfig? remoteConfig,
  }) : _remoteConfig = remoteConfig ?? FirebaseRemoteConfig.instance;

  final AppConfig config;
  final FirebaseRemoteConfig _remoteConfig;
  final StreamController<RemoteConfigSnapshot> _controller =
      StreamController<RemoteConfigSnapshot>.broadcast();
  StreamSubscription<RemoteConfigUpdate>? _updateSub;

  RemoteConfigSnapshot _current = RemoteConfigSnapshot.defaults();

  @override
  RemoteConfigSnapshot get current => _current;

  @override
  Stream<RemoteConfigSnapshot> get snapshots => _controller.stream;

  @override
  Future<void> initialize() async {
    await _remoteConfig.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: config.isDev
            ? const Duration(minutes: 5)
            : const Duration(hours: 1),
      ),
    );
    await _remoteConfig.setDefaults(RemoteConfigDefaults.values);

    // Local emulator runs stay hermetic on in-app defaults.
    if (config.useEmulator) {
      _emit(_readSnapshot());
      return;
    }

    // Activate any values fetched in a previous session immediately (offline-safe).
    try {
      await _remoteConfig.activate();
    } catch (_) {
      // Keep local defaults if no prior cache exists.
    }
    _emit(_readSnapshot());

    // Subscribe to real-time config updates and trigger non-blocking refresh.
    _updateSub = _remoteConfig.onConfigUpdated.listen(
      (_) => unawaited(_activateAndEmit()),
      onError: (Object _, StackTrace _) {},
    );
    unawaited(refresh());
  }

  @override
  Future<bool> refresh() async {
    if (config.useEmulator) return false;
    try {
      final updated = await _remoteConfig.fetchAndActivate();
      _emit(_readSnapshot());
      return updated;
    } catch (_) {
      // Offline or transient network error: keep active defaults/cached values.
      return false;
    }
  }

  Future<void> _activateAndEmit() async {
    try {
      await _remoteConfig.activate();
      _emit(_readSnapshot());
    } catch (_) {
      // Ignore transient activation failures.
    }
  }

  RemoteConfigSnapshot _readSnapshot() => RemoteConfigSnapshot.fromMap({
    RemoteConfigKeys.minAppVersion: _remoteConfig.getString(
      RemoteConfigKeys.minAppVersion,
    ),
    RemoteConfigKeys.maxOfflineHours: _remoteConfig.getInt(
      RemoteConfigKeys.maxOfflineHours,
    ),
    RemoteConfigKeys.syncBatchLimit: _remoteConfig.getInt(
      RemoteConfigKeys.syncBatchLimit,
    ),
    RemoteConfigKeys.announcementAr: _remoteConfig.getString(
      RemoteConfigKeys.announcementAr,
    ),
    RemoteConfigKeys.announcementEn: _remoteConfig.getString(
      RemoteConfigKeys.announcementEn,
    ),
    for (final flag in FeatureFlag.values)
      flag.key: _remoteConfig.getBool(flag.key),
  });

  void _emit(RemoteConfigSnapshot snapshot) {
    _current = snapshot;
    if (!_controller.isClosed) {
      _controller.add(snapshot);
    }
  }

  @override
  Future<void> dispose() async {
    await _updateSub?.cancel();
    // Avoid awaiting broadcast StreamController.close() in case a paused
    // Riverpod StreamProvider listener hasn't drained yet.
    unawaited(_controller.close());
  }
}

/// Deterministic in-memory [RemoteConfigService] for unit/widget tests.
class InMemoryRemoteConfigService implements RemoteConfigService {
  InMemoryRemoteConfigService({RemoteConfigSnapshot? initial, this.onRefresh})
    : _current = initial ?? RemoteConfigSnapshot.defaults();

  final Future<Map<String, Object?>?> Function()? onRefresh;
  final StreamController<RemoteConfigSnapshot> _controller =
      StreamController<RemoteConfigSnapshot>.broadcast();

  RemoteConfigSnapshot _current;
  bool initialized = false;

  @override
  RemoteConfigSnapshot get current => _current;

  @override
  Stream<RemoteConfigSnapshot> get snapshots => _controller.stream;

  @override
  Future<void> initialize() async {
    initialized = true;
    if (!_controller.isClosed) {
      _controller.add(_current);
    }
  }

  @override
  Future<bool> refresh() async {
    final fetcher = onRefresh;
    if (fetcher == null) return false;
    try {
      final next = await fetcher();
      if (next == null) return false;
      _current = RemoteConfigSnapshot.fromMap(next);
      if (!_controller.isClosed) {
        _controller.add(_current);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    unawaited(_controller.close());
  }
}
