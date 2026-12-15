import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/features/sync/domain/sync_inspector_models.dart';

/// Read-only source for the company's server `syncDeadLetters` count
/// (`firestore.rules` permits owner / `admin.settings` / all-branch manager;
/// returns `null` when offline or unpermitted).
abstract interface class DeadLetterCountSource {
  Future<int?> fetchDeadLetterCount({required String companyId});
}

/// Production [DeadLetterCountSource] backed by Firestore aggregation count.
class FirestoreDeadLetterCountSource implements DeadLetterCountSource {
  new({this.firestore, this.fetchCount});

  final FirebaseFirestore? firestore;

  /// Optional test hook overriding the Firestore count query.
  final Future<int?> Function(String companyId)? fetchCount;

  @override
  Future<int?> fetchDeadLetterCount({required String companyId}) async {
    if (companyId.trim().isEmpty) return null;
    try {
      if (fetchCount != null) {
        return await fetchCount!(companyId);
      }
      final db = firestore ?? FirebaseFirestore.instance;
      final aggregate = await db
          .collection('companies/$companyId/syncDeadLetters')
          .count()
          .get();
      return aggregate.count;
    } on Object {
      // Offline, unauthenticated, or device-only token lacking staff read
      // rules: fall back gracefully to local poison/failed counts.
      return null;
    }
  }
}

/// Repository powering the dev-only Sync Inspector screen (`TAS2-110`).
class SyncInspectorRepository {
  new(this._db, {required this._deadLetterSource});

  final AppDatabase _db;
  final DeadLetterCountSource _deadLetterSource;

  /// Streams live outbox counts, recent outbox rows, pull cursors, and
  /// `sync_state` timestamps whenever any sync table changes.
  Stream<SyncInspectorSnapshot> watchSnapshot({int outboxLimit = 50}) {
    final trigger = _db.customSelect(
      'SELECT 1',
      readsFrom: {_db.syncOutbox, _db.syncCursors, _db.syncState},
    );
    return trigger.watch().asyncMap((_) => readSnapshot(limit: outboxLimit));
  }

  /// Reads a point-in-time [SyncInspectorSnapshot] from Drift.
  Future<SyncInspectorSnapshot> readSnapshot({int limit = 50}) async {
    final countsRow = await _db.customSelect('''
      SELECT
        COALESCE(SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END), 0) AS pending_count,
        COALESCE(SUM(CASE WHEN status = 'in_flight' THEN 1 ELSE 0 END), 0) AS in_flight_count,
        COALESCE(SUM(CASE WHEN status = 'synced' THEN 1 ELSE 0 END), 0) AS synced_count,
        COALESCE(SUM(CASE WHEN status = 'poison' THEN 1 ELSE 0 END), 0) AS poison_count,
        COALESCE(SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END), 0) AS failed_count
      FROM sync_outbox
      ''').getSingle();

    final counts = SyncOutboxStatusCounts(
      pending: countsRow.read<int>('pending_count'),
      inFlight: countsRow.read<int>('in_flight_count'),
      synced: countsRow.read<int>('synced_count'),
      poison: countsRow.read<int>('poison_count'),
      failed: countsRow.read<int>('failed_count'),
    );

    final outboxRows =
        await (_db.select(_db.syncOutbox)
              ..orderBy([(t) => OrderingTerm.desc(t.seq)])
              ..limit(limit))
            .get();

    final cursorRows = await (_db.select(
      _db.syncCursors,
    )..orderBy([(t) => OrderingTerm.asc(t.collection)])).get();

    final stateRows = await _db.select(_db.syncState).get();
    final stateMap = <String, String>{
      for (final row in stateRows) row.key: row.value,
    };

    final cursors = <SyncInspectorCursorItem>[
      for (final row in cursorRows)
        SyncInspectorCursorItem(
          collection: row.collection,
          updatedAtMs: row.updatedAt,
          docId: row.docId,
          lastFullSnapshotAtMs: _parsePositiveInt(
            stateMap[SyncStateKeys.lastFullSnapshotAtFor(row.collection)],
          ),
        ),
    ];

    final outboxItems = <SyncInspectorOutboxItem>[
      for (final row in outboxRows)
        SyncInspectorOutboxItem(
          seq: row.seq,
          docType: row.docType,
          collection: row.collection,
          docId: row.docId,
          status: row.status,
          attempts: row.attempts,
          createdAtMs: row.createdAt,
          nextAttemptAtMs: row.nextAttemptAt,
          lastError: row.lastError,
          ackedAtMs: row.ackedAt,
        ),
    ];

    return SyncInspectorSnapshot(
      outboxCounts: counts,
      outboxRows: List<SyncInspectorOutboxItem>.unmodifiable(outboxItems),
      cursors: List<SyncInspectorCursorItem>.unmodifiable(cursors),
      lastPushAtMs: _parsePositiveInt(stateMap[SyncStateKeys.lastPushAt]),
      lastPullAtMs: _parsePositiveInt(stateMap[SyncStateKeys.lastPullAt]),
      clockSkew: stateMap[SyncStateKeys.clockSkew] == '1',
      nextSeq: _parsePositiveInt(stateMap[SyncStateKeys.nextSeq]),
      ulidLastMs: _parsePositiveInt(stateMap[SyncStateKeys.ulidLastMs]),
    );
  }

  /// Clears backoff (`next_attempt_at = null`) on all `pending` outbox rows so
  /// a manual retry from the Sync Inspector sends immediately without waiting
  /// for exponential backoff.
  Future<int> clearBackoffForPending() {
    return (_db.update(_db.syncOutbox)
          ..where((t) => t.status.equals('pending')))
        .write(const SyncOutboxCompanion(nextAttemptAt: Value(null)));
  }

  /// Fetches the server-side `syncDeadLetters` count when available, or `null`
  /// if offline / unpermitted.
  Future<int?> fetchServerDeadLetterCount({required String companyId}) {
    return _deadLetterSource.fetchDeadLetterCount(companyId: companyId);
  }

  static int? _parsePositiveInt(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }
}
