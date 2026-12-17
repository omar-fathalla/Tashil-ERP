import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart'
    show deviceEnabledModulesProvider, enabledModulesProvider;
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/providers.dart'
    show
        outboxBackupPathProvider,
        outboxBackupServiceProvider,
        outboxWriterProvider,
        productsFtsIndexProvider,
        telemetryServiceProvider;
import 'package:tashil_erp/core/sync/branch_directory_client.dart';
import 'package:tashil_erp/core/sync/connectivity_monitor.dart';
import 'package:tashil_erp/core/sync/firebase_sync_push_transport.dart';
import 'package:tashil_erp/core/sync/firestore_pull_source.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';
import 'package:tashil_erp/core/sync/pull_worker.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';

/// Injectable [ConnectivityMonitor] (defaults to `connectivity_plus`).
final connectivityMonitorProvider = Provider<ConnectivityMonitor>(
  (ref) => ConnectivityPlusMonitor(),
);

/// Streams live network reachability (`true` = online, `false` = offline)
/// backed by [connectivityMonitorProvider] (`TAS2-8`).
final connectivityStatusProvider = StreamProvider<bool>((ref) {
  return ref.watch(connectivityMonitorProvider).onOnlineChanged;
});

/// Current online/offline boolean for UI gating of online-only master-data
/// forms (`Step 07 AC #5`, `TAS2-8`). Defaults to `true` before the first
/// connectivity event arrives; override directly in tests.
final isOnlineProvider = Provider<bool>((ref) {
  return ref.watch(connectivityStatusProvider).value ?? true;
});

/// Injectable [SyncPullSource] (defaults to read-only Cloud Firestore).
final syncPullSourceProvider = Provider<SyncPullSource>(
  (ref) => FirestoreSyncPullSource(),
);

/// Injectable [CompanyBranchDirectoryClient] (`listCompanyBranches` in
/// `europe-west1`, `TAS2-41`).
final companyBranchDirectoryClientProvider =
    Provider<CompanyBranchDirectoryClient>(
      (ref) => FirebaseCompanyBranchDirectoryClient(),
    );

/// Injectable [MasterDataClient] (`upsertMaster` in `europe-west1`).
final masterDataClientProvider = Provider<MasterDataClient>(
  (ref) => FirebaseMasterDataClient(),
);

/// Canonical device [PullWorker] bound to the active company database
/// (`TAS2-78`).
final pullWorkerProvider = Provider<PullWorker>((ref) {
  final telemetry = ref.watch(telemetryServiceProvider);
  final authClient = ref.watch(deviceAuthClientProvider);
  return PullWorker(
    ref.watch(appDatabaseProvider),
    source: ref.watch(syncPullSourceProvider),
    branchDirectoryClient: ref.watch(companyBranchDirectoryClientProvider),
    ftsIndex: ref.watch(productsFtsIndexProvider),
    now: ref.watch(clockProvider),
    onRefreshDeviceClaims:
        ({expectedPermissionsVersion, permissionDenied = false}) async {
          if (authClient.currentUid == null) return null;
          final claims = await authClient.refreshIdTokenClaims();
          final rawMods = claims?['mods'];
          if (rawMods is! List) return null;
          final mods = rawMods
              .whereType<String>()
              .map((m) => m.trim())
              .where((m) => m.isNotEmpty)
              .toSet();
          if (mods.isEmpty) return null;
          ref.read(deviceEnabledModulesProvider.notifier).setModules(mods);
          return mods;
        },
    onInvalidDocument: (collection, docId, reason) {
      unawaited(
        telemetry.recordError(
          FormatException('Invalid pulled doc $collection/$docId: $reason'),
          StackTrace.current,
          reason: 'sync_pull_invalid_doc',
        ),
      );
    },
  );
});

/// Injectable [SyncPushTransport] (defaults to `syncPush` in `europe-west1`).
final syncPushTransportProvider = Provider<SyncPushTransport>(
  (ref) => FirebaseSyncPushTransport(),
);

/// Injectable exponential backoff + reconnect jitter policy for [PushWorker].
final pushBackoffPolicyProvider = Provider<PushBackoffPolicy>(
  (ref) => const PushBackoffPolicy(),
);

/// Canonical device [PushWorker] bound to the active company database.
///
/// Refreshes the secondary unsynced-outbox backup SQLite file fail-open after
/// ACKs (`sync-strategy §8.6`) so synced rows are pruned from the backup.
final pushWorkerProvider = Provider<PushWorker>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final transport = ref.watch(syncPushTransportProvider);
  final backoff = ref.watch(pushBackoffPolicyProvider);
  final now = ref.watch(clockProvider);
  final backupService = ref.watch(outboxBackupServiceProvider);
  final resolveBackupPath = ref.watch(outboxBackupPathProvider);
  final telemetry = ref.watch(telemetryServiceProvider);

  return PushWorker(
    db,
    transport: transport,
    now: now,
    backoffPolicy: backoff,
    onAfterAck: () async {
      try {
        final backupPath = await resolveBackupPath();
        if (backupPath == null || backupPath.isEmpty) return;
        await backupService.backupUnsynced(
          sourceDb: db,
          backupPath: backupPath,
        );
      } on Object catch (error, stackTrace) {
        await telemetry.recordError(
          error,
          stackTrace,
          reason: 'outbox_backup_after_ack',
        );
      }
    },
  );
});

/// Coordinates post-commit, connectivity-recovery, and periodic pushes
/// (`TAS2-32`).
final pushSyncSchedulerProvider = Provider<PushSyncScheduler>((ref) {
  final worker = ref.watch(pushWorkerProvider);
  final outboxWriter = ref.watch(outboxWriterProvider);
  final backoff = ref.watch(pushBackoffPolicyProvider);
  final telemetry = ref.watch(telemetryServiceProvider);

  final scheduler = PushSyncScheduler(
    worker: worker,
    countPending: outboxWriter.countPending,
    canPush: () {
      final identity = ref.read(deviceActivationProvider).identity;
      return identity != null && !identity.isRevoked;
    },
    backoffPolicy: backoff,
    onError: (error, stackTrace) {
      unawaited(
        telemetry.recordError(error, stackTrace, reason: 'push_sync_scheduler'),
      );
    },
  );
  ref.onDispose(scheduler.dispose);
  return scheduler;
});

/// Coordinates activation-gated background push & pull triggers
/// (`TAS2-32`, `TAS2-78`):
/// - Starts [PushSyncScheduler] periodic timer once the device is activated.
/// - Subscribes to [ConnectivityMonitor.onOnlineChanged] to drain the outbox
///   with reconnect jitter (`0..10s`, `sync-strategy §11.5`) and pull updates
///   when network returns.
/// - Triggers push + pull on startup, app resume, and periodic intervals.
/// - Tears down timers/subscriptions cleanly on deactivation, revocation, or
///   rebuild without permanently disposing shared providers.
class SyncLifecycleController {
  new({required this.isActive, this.scheduler, this.onTriggerPull});

  final bool isActive;
  final PushSyncScheduler? scheduler;
  final Future<PullRunSummary?> Function()? onTriggerPull;

  bool get isSchedulerRunning => scheduler?.isRunning ?? false;

  /// Invoked by `TashilApp` on `AppLifecycleState.resumed`.
  Future<PushRunSummary?> onAppResumed() {
    if (!isActive || scheduler == null) {
      return Future<PushRunSummary?>.value();
    }
    if (onTriggerPull != null) {
      unawaited(onTriggerPull!());
    }
    return scheduler!.triggerIfPending();
  }

  /// Triggers a reference & projection pull cycle when active.
  Future<PullRunSummary?> triggerPull() {
    if (!isActive || onTriggerPull == null) {
      return Future<PullRunSummary?>.value();
    }
    return onTriggerPull!();
  }

  /// Stops the periodic timer without permanently disposing the shared
  /// [PushSyncScheduler] owned by [pushSyncSchedulerProvider].
  void stop() {
    scheduler?.stop();
  }
}

/// Periodic interval for background foreground pull refreshes (`5 min`).
final pullPeriodicIntervalProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 5),
);

/// App-level provider watched by `TashilApp` to start/stop periodic and
/// connectivity-driven pushes & pulls based on `deviceActivationProvider`
/// (`TAS2-32`, `TAS2-78`).
final syncLifecycleProvider = Provider<SyncLifecycleController>((ref) {
  final identity = ref.watch(
    deviceActivationProvider.select((s) => s.identity),
  );
  final isActive = identity != null && !identity.isRevoked;
  if (!isActive) {
    return SyncLifecycleController(isActive: false);
  }

  final scheduler = ref.watch(pushSyncSchedulerProvider);
  final pullWorker = ref.watch(pullWorkerProvider);
  final connectivity = ref.watch(connectivityMonitorProvider);
  final pullInterval = ref.watch(pullPeriodicIntervalProvider);

  Future<PullRunSummary?> runPull() {
    return pullWorker.pullAll(
      companyId: identity.companyId,
      branchId: identity.branchId,
      deviceId: identity.deviceId,
      enabledModules: ref.read(enabledModulesProvider),
    );
  }

  scheduler.start();
  unawaited(scheduler.triggerIfPending());
  unawaited(runPull());

  final pullTimer = Timer.periodic(pullInterval, (_) {
    unawaited(runPull());
  });

  final sub = connectivity.onOnlineChanged.listen((online) {
    if (online) {
      unawaited(scheduler.notifyOnline());
      unawaited(runPull());
    }
  });

  final controller = SyncLifecycleController(
    isActive: true,
    scheduler: scheduler,
    onTriggerPull: runPull,
  );
  ref.onDispose(() {
    pullTimer.cancel();
    unawaited(sub.cancel());
    controller.stop();
  });
  return controller;
});

/// Streams the most recent successful sync timestamp (`last_push_at` /
/// `last_pull_at` epoch ms UTC) from `sync_state`, or `null` before first sync.
final lastSyncAtProvider = StreamProvider<int?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.select(db.syncState)
    ..where(
      (t) => t.key.isIn(const <String>[
        SyncStateKeys.lastPushAt,
        SyncStateKeys.lastPullAt,
      ]),
    );
  return query.watch().map((rows) {
    int? latest;
    for (final row in rows) {
      final parsed = int.tryParse(row.value);
      if (parsed == null || parsed <= 0) continue;
      if (latest == null || parsed > latest) {
        latest = parsed;
      }
    }
    return latest;
  });
});

/// Streams a combined [SyncStatusSnapshot] (pending/poison/failed counts,
/// last sync timestamp, and server clock-skew flag) for status displays.
final syncStatusSnapshotProvider = StreamProvider<SyncStatusSnapshot>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.customSelect(
    '''
    SELECT
      COALESCE(SUM(CASE WHEN status IN ('pending', 'in_flight') THEN 1 ELSE 0 END), 0) AS pending_count,
      COALESCE(SUM(CASE WHEN status = 'poison' THEN 1 ELSE 0 END), 0) AS poison_count,
      COALESCE(SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END), 0) AS failed_count,
      (SELECT value FROM sync_state WHERE key = '${SyncStateKeys.lastPushAt}') AS last_push_at,
      (SELECT value FROM sync_state WHERE key = '${SyncStateKeys.lastPullAt}') AS last_pull_at,
      (SELECT value FROM sync_state WHERE key = '${SyncStateKeys.clockSkew}') AS clock_skew
    FROM sync_outbox
    ''',
    readsFrom: {db.syncOutbox, db.syncState},
  );

  return query.watchSingle().map((row) {
    final lastPushRaw = row.readNullable<String>('last_push_at');
    final lastPullRaw = row.readNullable<String>('last_pull_at');
    final clockSkewRaw = row.readNullable<String>('clock_skew');
    final lastPushMs = lastPushRaw == null ? null : int.tryParse(lastPushRaw);
    final lastPullMs = lastPullRaw == null ? null : int.tryParse(lastPullRaw);
    var latestSyncMs = lastPushMs;
    if (lastPullMs != null &&
        (latestSyncMs == null || lastPullMs > latestSyncMs)) {
      latestSyncMs = lastPullMs;
    }
    return SyncStatusSnapshot(
      pendingCount: row.read<int>('pending_count'),
      poisonCount: row.read<int>('poison_count'),
      failedCount: row.read<int>('failed_count'),
      lastSyncAtMs: latestSyncMs,
      clockSkew: clockSkewRaw == '1',
    );
  });
});
