import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/providers.dart'
    show
        outboxBackupPathProvider,
        outboxBackupServiceProvider,
        outboxWriterProvider,
        telemetryServiceProvider;
import 'package:tashil_erp/core/sync/firebase_sync_push_transport.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';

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
/// last push timestamp, and server clock-skew flag) for status displays.
final syncStatusSnapshotProvider = StreamProvider<SyncStatusSnapshot>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.customSelect(
    '''
    SELECT
      COALESCE(SUM(CASE WHEN status IN ('pending', 'in_flight') THEN 1 ELSE 0 END), 0) AS pending_count,
      COALESCE(SUM(CASE WHEN status = 'poison' THEN 1 ELSE 0 END), 0) AS poison_count,
      COALESCE(SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END), 0) AS failed_count,
      (SELECT value FROM sync_state WHERE key = '${SyncStateKeys.lastPushAt}') AS last_push_at,
      (SELECT value FROM sync_state WHERE key = '${SyncStateKeys.clockSkew}') AS clock_skew
    FROM sync_outbox
    ''',
    readsFrom: {db.syncOutbox, db.syncState},
  );

  return query.watchSingle().map((row) {
    final lastPushRaw = row.readNullable<String>('last_push_at');
    final clockSkewRaw = row.readNullable<String>('clock_skew');
    return SyncStatusSnapshot(
      pendingCount: row.read<int>('pending_count'),
      poisonCount: row.read<int>('poison_count'),
      failedCount: row.read<int>('failed_count'),
      lastPushAtMs: lastPushRaw == null ? null : int.tryParse(lastPushRaw),
      clockSkew: clockSkewRaw == '1',
    );
  });
});
