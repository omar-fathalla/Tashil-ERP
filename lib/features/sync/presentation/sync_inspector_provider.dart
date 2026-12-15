import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/sync/data/sync_inspector_repository.dart';
import 'package:tashil_erp/features/sync/domain/sync_inspector_models.dart';

/// Injectable [DeadLetterCountSource] for the dev-only Sync Inspector.
final deadLetterCountSourceProvider = Provider<DeadLetterCountSource>(
  (ref) => FirestoreDeadLetterCountSource(),
);

/// Canonical [SyncInspectorRepository] bound to the active company database.
final syncInspectorRepositoryProvider = Provider<SyncInspectorRepository>((
  ref,
) {
  return SyncInspectorRepository(
    ref.watch(appDatabaseProvider),
    deadLetterSource: ref.watch(deadLetterCountSourceProvider),
  );
});

/// Streams live [SyncInspectorSnapshot] updates from Drift.
final syncInspectorSnapshotProvider = StreamProvider<SyncInspectorSnapshot>((
  ref,
) {
  return ref.watch(syncInspectorRepositoryProvider).watchSnapshot();
});

/// Manual retry / pull action callbacks for the Sync Inspector screen,
/// overridable in widget tests without requiring live Firebase services.
class SyncInspectorController {
  const new({required this.retryPush, required this.pullNow});

  final Future<PushRunSummary> Function() retryPush;
  final Future<PullRunSummary?> Function() pullNow;
}

final syncInspectorControllerProvider = Provider<SyncInspectorController>((
  ref,
) {
  return SyncInspectorController(
    retryPush: () async {
      await ref.read(syncInspectorRepositoryProvider).clearBackoffForPending();
      return await ref.read(pushWorkerProvider).drain();
    },
    pullNow: () => ref.read(syncLifecycleProvider).triggerPull(),
  );
});
