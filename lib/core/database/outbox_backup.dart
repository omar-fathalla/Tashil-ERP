import 'package:drift/drift.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';

/// Filename of the secondary unsynced-outbox backup SQLite database for
/// [companyId] (`sync-strategy §8.6`, `core-schema §6.3`).
String outboxBackupFileNameForCompany(String? companyId) =>
    '${databaseNameForCompany(companyId)}_outbox_backup.sqlite';

/// Summary returned by [OutboxBackupService.backupUnsynced].
class OutboxBackupStats {
  const new({
    required this.unsyncedBackedUpCount,
    required this.prunedSyncedCount,
  });

  final int unsyncedBackedUpCount;
  final int prunedSyncedCount;
}

/// Summary returned by [OutboxBackupService.restoreUnsynced].
class OutboxRestoreResult {
  const new({
    required this.restoredCount,
    required this.skippedExistingCount,
    required this.corruptedSkippedCount,
    required this.highestRestoredSeq,
  });

  final int restoredCount;
  final int skippedExistingCount;
  final int corruptedSkippedCount;
  final int highestRestoredSeq;
}

/// Maintains a secondary SQLite backup file holding all unsynced `sync_outbox`
/// rows (`status != 'synced'`) and monotonic `sync_state` metadata
/// (`next_seq`, `last_hash`, `ulid_last_ms`) per `sync-strategy §8.6` and
/// `core-schema §6.3`.
///
/// If the primary company SQLite database is damaged, [restoreUnsynced]
/// recovers every verified unsynced outbox row and restores monotonic sequence
/// state into a fresh database without reusing sequence numbers.
class OutboxBackupService {
  const new();

  static const Set<String> _backedUpStateKeys = <String>{
    SyncStateKeys.nextSeq,
    SyncStateKeys.lastHash,
    SyncStateKeys.ulidLastMs,
  };

  /// Copies every `sync_outbox` row with `status != 'synced'` and monotonic
  /// `sync_state` keys from [sourceDb] into the standalone SQLite file at
  /// [backupPath], pruning rows that have since become `synced`.
  ///
  /// Invoked automatically after every document commit via
  /// `documentCommitterProvider`. The Step 05 sync engine (`TAS2-60` /
  /// `TAS2-32`) must also call this method after server ACKs to prune
  /// newly-synced rows from the backup file.
  Future<OutboxBackupStats> backupUnsynced({
    required AppDatabase sourceDb,
    required String backupPath,
  }) async {
    final (unsyncedRows, stateRows) = await sourceDb.transaction(() async {
      final rows =
          await (sourceDb.select(sourceDb.syncOutbox)
                ..where((t) => t.status.isNotValue('synced'))
                ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
              .get();
      final states = await (sourceDb.select(
        sourceDb.syncState,
      )..where((t) => t.key.isIn(_backedUpStateKeys.toList()))).get();
      return (rows, states);
    });

    final backupDb = sqlite.sqlite3.open(backupPath);
    try {
      _ensureBackupSchema(backupDb);
      final existingSeqs = <int>{
        for (final row in backupDb.select('SELECT seq FROM outbox_backup'))
          row['seq'] as int,
      };
      final currentUnsyncedSeqs = <int>{for (final r in unsyncedRows) r.seq};
      final prunedCount = existingSeqs.difference(currentUnsyncedSeqs).length;

      backupDb.execute('BEGIN IMMEDIATE');
      try {
        backupDb.execute('DELETE FROM outbox_backup');
        final insertOutbox = backupDb.prepare('''
          INSERT INTO outbox_backup (
            seq, doc_type, collection, doc_id, payload_json, payload_hash,
            prev_hash, status, attempts, next_attempt_at, last_error,
            created_at, acked_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''');
        try {
          for (final row in unsyncedRows) {
            insertOutbox.execute([
              row.seq,
              row.docType,
              row.collection,
              row.docId,
              row.payloadJson,
              row.payloadHash,
              row.prevHash,
              row.status,
              row.attempts,
              row.nextAttemptAt,
              row.lastError,
              row.createdAt,
              row.ackedAt,
            ]);
          }
        } finally {
          insertOutbox.close();
        }

        final upsertMeta = backupDb.prepare('''
          INSERT INTO backup_state (key, value, updated_at)
          VALUES (?, ?, ?)
          ON CONFLICT(key) DO UPDATE SET
            value = excluded.value,
            updated_at = excluded.updated_at
        ''');
        try {
          for (final s in stateRows) {
            upsertMeta.execute([s.key, s.value, s.updatedAt]);
          }
        } finally {
          upsertMeta.close();
        }

        backupDb.execute('COMMIT');
      } on Object {
        backupDb.execute('ROLLBACK');
        rethrow;
      }

      return OutboxBackupStats(
        unsyncedBackedUpCount: unsyncedRows.length,
        prunedSyncedCount: prunedCount,
      );
    } finally {
      backupDb.close();
    }
  }

  /// Restores verified unsynced rows and monotonic `sync_state` counters from
  /// [backupPath] into [targetDb] inside a single Drift transaction.
  ///
  /// - Rows whose `sha256Hex(payload_json)` does not match `payload_hash` are
  ///   skipped and counted in [OutboxRestoreResult.corruptedSkippedCount].
  /// - Rows already present in `targetDb.syncOutbox` (matching `seq` or
  ///   `(collection, doc_id)`) are skipped idempotently.
  /// - `sync_state.next_seq` and `sync_state.ulid_last_ms` are only moved
  ///   forward, never backwards.
  Future<OutboxRestoreResult> restoreUnsynced({
    required AppDatabase targetDb,
    required String backupPath,
  }) async {
    final backupDb = sqlite.sqlite3.open(
      backupPath,
      mode: sqlite.OpenMode.readOnly,
    );

    final List<Map<String, Object?>> backedUpRows;
    final Map<String, (String value, int updatedAt)> backedUpState;
    try {
      final hasTable = backupDb.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name = 'outbox_backup'",
      );
      if (hasTable.isEmpty) {
        return const OutboxRestoreResult(
          restoredCount: 0,
          skippedExistingCount: 0,
          corruptedSkippedCount: 0,
          highestRestoredSeq: 0,
        );
      }

      backedUpRows = <Map<String, Object?>>[
        for (final r in backupDb.select(
          'SELECT * FROM outbox_backup ORDER BY seq ASC',
        ))
          Map<String, Object?>.of(r),
      ];
      backedUpState = <String, (String, int)>{
        for (final r in backupDb.select(
          'SELECT key, value, updated_at FROM backup_state',
        ))
          r['key']! as String: (r['value']! as String, r['updated_at']! as int),
      };
    } finally {
      backupDb.close();
    }

    var restored = 0;
    var skippedExisting = 0;
    var corrupted = 0;
    var highestSeq = 0;
    String? highestHash;
    var latestTimestampMs = 0;

    await targetDb.transaction(() async {
      final existingRows = await targetDb.select(targetDb.syncOutbox).get();
      final existingSeqs = <int>{for (final r in existingRows) r.seq};
      final existingDocKeys = <(String, String)>{
        for (final r in existingRows) (r.collection, r.docId),
      };

      for (final row in backedUpRows) {
        final seq = row['seq']! as int;
        final docType = row['doc_type']! as String;
        final collection = row['collection']! as String;
        final docId = row['doc_id']! as String;
        final payloadJson = row['payload_json']! as String;
        final payloadHash = row['payload_hash']! as String;
        final prevHash = row['prev_hash']! as String;
        final status = row['status']! as String;
        final attempts = row['attempts']! as int;
        final nextAttemptAt = row['next_attempt_at'] as int?;
        final lastError = row['last_error'] as String?;
        final createdAt = row['created_at']! as int;
        final ackedAt = row['acked_at'] as int?;

        if (sha256Hex(payloadJson) != payloadHash) {
          corrupted++;
          continue;
        }

        if (existingSeqs.contains(seq) ||
            existingDocKeys.contains((collection, docId))) {
          skippedExisting++;
          continue;
        }

        await targetDb
            .into(targetDb.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                seq: Value(seq),
                docType: docType,
                collection: collection,
                docId: docId,
                payloadJson: payloadJson,
                payloadHash: payloadHash,
                prevHash: prevHash,
                status: Value(status),
                attempts: Value(attempts),
                nextAttemptAt: Value(nextAttemptAt),
                lastError: Value(lastError),
                createdAt: createdAt,
                ackedAt: Value(ackedAt),
              ),
            );
        existingSeqs.add(seq);
        existingDocKeys.add((collection, docId));
        restored++;
        if (seq > highestSeq) {
          highestSeq = seq;
          highestHash = payloadHash;
        }
        if (createdAt > latestTimestampMs) {
          latestTimestampMs = createdAt;
        }
      }

      // Advance sync_state monotonically without moving counters backwards.
      final targetStateRows = await targetDb.select(targetDb.syncState).get();
      final targetState = <String, String>{
        for (final r in targetStateRows) r.key: r.value,
      };

      final currentNextSeq =
          int.tryParse(targetState[SyncStateKeys.nextSeq] ?? '') ?? 1;
      final backupNextSeq =
          int.tryParse(backedUpState[SyncStateKeys.nextSeq]?.$1 ?? '') ?? 1;
      final desiredNextSeq = [
        currentNextSeq,
        backupNextSeq,
        highestSeq + 1,
      ].reduce((a, b) => a > b ? a : b);

      if (desiredNextSeq > currentNextSeq ||
          !targetState.containsKey(SyncStateKeys.nextSeq)) {
        final updatedAt =
            backedUpState[SyncStateKeys.nextSeq]?.$2 ?? latestTimestampMs;
        await targetDb
            .into(targetDb.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: SyncStateKeys.nextSeq,
                value: '$desiredNextSeq',
                updatedAt: updatedAt,
              ),
            );
      }

      final backupLastHash = backedUpState[SyncStateKeys.lastHash];
      final targetTailHash = backupLastHash?.$1 ?? highestHash;
      if (targetTailHash != null &&
          targetTailHash.isNotEmpty &&
          (desiredNextSeq > currentNextSeq ||
              !targetState.containsKey(SyncStateKeys.lastHash))) {
        await targetDb
            .into(targetDb.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: SyncStateKeys.lastHash,
                value: targetTailHash,
                updatedAt: backupLastHash?.$2 ?? latestTimestampMs,
              ),
            );
      }

      final backupUlidEntry = backedUpState[SyncStateKeys.ulidLastMs];
      if (backupUlidEntry != null) {
        final currentUlidMs =
            int.tryParse(targetState[SyncStateKeys.ulidLastMs] ?? '') ?? -1;
        final backupUlidMs = int.tryParse(backupUlidEntry.$1) ?? -1;
        if (backupUlidMs > currentUlidMs) {
          await targetDb
              .into(targetDb.syncState)
              .insertOnConflictUpdate(
                SyncStateCompanion.insert(
                  key: SyncStateKeys.ulidLastMs,
                  value: '$backupUlidMs',
                  updatedAt: backupUlidEntry.$2,
                ),
              );
        }
      }
    });

    return OutboxRestoreResult(
      restoredCount: restored,
      skippedExistingCount: skippedExisting,
      corruptedSkippedCount: corrupted,
      highestRestoredSeq: highestSeq,
    );
  }

  void _ensureBackupSchema(sqlite.Database db) {
    db
      ..execute('PRAGMA journal_mode = WAL;')
      ..execute('''
        CREATE TABLE IF NOT EXISTS outbox_backup (
          seq INTEGER NOT NULL PRIMARY KEY,
          doc_type TEXT NOT NULL,
          collection TEXT NOT NULL,
          doc_id TEXT NOT NULL,
          payload_json TEXT NOT NULL,
          payload_hash TEXT NOT NULL,
          prev_hash TEXT NOT NULL,
          status TEXT NOT NULL,
          attempts INTEGER NOT NULL,
          next_attempt_at INTEGER,
          last_error TEXT,
          created_at INTEGER NOT NULL,
          acked_at INTEGER,
          UNIQUE (collection, doc_id)
        );
      ''')
      ..execute('''
        CREATE TABLE IF NOT EXISTS backup_state (
          key TEXT NOT NULL PRIMARY KEY,
          value TEXT NOT NULL,
          updated_at INTEGER NOT NULL
        );
      ''');
  }
}
