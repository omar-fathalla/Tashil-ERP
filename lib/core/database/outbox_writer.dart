import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';

/// Result returned when an immutable document is appended to `sync_outbox`
/// (`core-schema §6.3`).
class OutboxWriteResult {
  const new({
    required this.seq,
    required this.docType,
    required this.collection,
    required this.docId,
    required this.payloadJson,
    required this.payloadHash,
    required this.prevHash,
    required this.createdAtMs,
  });

  final int seq;
  final String docType;
  final String collection;
  final String docId;
  final String payloadJson;
  final String payloadHash;
  final String prevHash;
  final int createdAtMs;
}

/// Verification report produced by [OutboxWriter.verifyHashChain].
class HashChainVerificationResult {
  const new({
    required this.isValid,
    required this.rowCount,
    this.lastSeq = 0,
    this.lastHash = '',
    this.failureSeq,
    this.failureReason,
  });

  final bool isValid;
  final int rowCount;
  final int lastSeq;
  final String lastHash;
  final int? failureSeq;
  final String? failureReason;
}

/// Appends immutable documents to `sync_outbox` (`core-schema §6.3`,
/// `sync-strategy §2.3 & §10.6`).
///
/// Guarantees:
/// - Allocates strictly increasing `seq` from `sync_state.next_seq` (guarded by
///   `MAX(sync_outbox.seq) + 1`), never reused across restarts or clock shifts.
/// - Serializes payload as canonical JSON (`hash_v1`) and computes SHA-256.
/// - Chains `prev_hash` to `sync_state.last_hash` (`''` for the first row).
/// - Designed to run **inside the caller's Drift transaction** so document
///   rows, local stock movements, outbox rows, and `sync_state` commit or roll
///   back atomically.
class OutboxWriter {
  new(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  /// Enqueues one immutable document row inside the caller's active Drift
  /// transaction.
  ///
  /// Callers MUST invoke this inside `db.transaction(() async { ... })` along
  /// with their document and local-movement writes.
  Future<OutboxWriteResult> writeInTransaction({
    required String docType,
    required String collection,
    required String docId,
    required Map<String, Object?> Function(int seq) buildPayload,
    int? createdAtMs,
  }) async {
    if (!_db.isInTransaction) {
      throw StateError(
        'OutboxWriter.writeInTransaction must be called inside '
        'AppDatabase.transaction()',
      );
    }
    if (docType.trim().isEmpty) {
      throw ArgumentError.value(docType, 'docType', 'Must not be empty');
    }
    if (collection.trim().isEmpty) {
      throw ArgumentError.value(collection, 'collection', 'Must not be empty');
    }
    if (docId.trim().isEmpty) {
      throw ArgumentError.value(docId, 'docId', 'Must not be empty');
    }

    final timestampMs = createdAtMs ?? _now().toUtc().millisecondsSinceEpoch;
    final seq = await _allocateNextSeq();
    final prevHash = await _readLastHash();

    final payload = buildPayload(seq);
    final payloadJson = canonicalJson(payload);
    final payloadHash = sha256Hex(payloadJson);

    await _db
        .into(_db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            seq: Value(seq),
            docType: docType,
            collection: collection,
            docId: docId,
            payloadJson: payloadJson,
            payloadHash: payloadHash,
            prevHash: prevHash,
            createdAt: timestampMs,
          ),
        );

    await _upsertSyncState(
      key: SyncStateKeys.nextSeq,
      value: '${seq + 1}',
      updatedAtMs: timestampMs,
    );
    await _upsertSyncState(
      key: SyncStateKeys.lastHash,
      value: payloadHash,
      updatedAtMs: timestampMs,
    );

    return OutboxWriteResult(
      seq: seq,
      docType: docType,
      collection: collection,
      docId: docId,
      payloadJson: payloadJson,
      payloadHash: payloadHash,
      prevHash: prevHash,
      createdAtMs: timestampMs,
    );
  }

  /// Counts `sync_outbox` rows still awaiting upload (`status != 'synced'`).
  Future<int> countUnsynced() {
    final countExp = _db.syncOutbox.seq.count();
    final query = _db.selectOnly(_db.syncOutbox)
      ..addColumns([countExp])
      ..where(_db.syncOutbox.status.isNotValue('synced'));
    return query.getSingle().then((row) => row.read(countExp) ?? 0);
  }

  /// Counts `sync_outbox` rows currently in `pending` status.
  Future<int> countPending() {
    final countExp = _db.syncOutbox.seq.count();
    final query = _db.selectOnly(_db.syncOutbox)
      ..addColumns([countExp])
      ..where(_db.syncOutbox.status.equals('pending'));
    return query.getSingle().then((row) => row.read(countExp) ?? 0);
  }

  /// Verifies the tamper-evident hash chain across every row in `sync_outbox`:
  /// - `seq` strictly increases with no gaps (`1..N` when uncompacted, or
  ///   contiguous from the earliest retained row).
  /// - Each row's `payload_json` is canonical JSON and matches `payload_hash`.
  /// - Each row's `prev_hash` equals the preceding row's `payload_hash` (`''`
  ///   for `seq == 1`).
  /// - `sync_state.last_hash` matches the final row's `payload_hash` and
  ///   `sync_state.next_seq` is strictly greater than the final `seq`.
  Future<HashChainVerificationResult> verifyHashChain() async {
    final rows = await (_db.select(
      _db.syncOutbox,
    )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();

    if (rows.isEmpty) {
      return const HashChainVerificationResult(isValid: true, rowCount: 0);
    }

    var expectedPrevHash = rows.first.seq == 1 ? '' : rows.first.prevHash;
    int? previousSeq;

    for (final row in rows) {
      if (previousSeq != null && row.seq != previousSeq + 1) {
        return HashChainVerificationResult(
          isValid: false,
          rowCount: rows.length,
          lastSeq: previousSeq,
          lastHash: expectedPrevHash,
          failureSeq: row.seq,
          failureReason:
              'Sequence gap detected: expected ${previousSeq + 1}, '
              'got ${row.seq}',
        );
      }

      if (row.prevHash != expectedPrevHash) {
        return HashChainVerificationResult(
          isValid: false,
          rowCount: rows.length,
          lastSeq: previousSeq ?? 0,
          lastHash: expectedPrevHash,
          failureSeq: row.seq,
          failureReason:
              'Broken prev_hash at seq ${row.seq}: '
              'expected "$expectedPrevHash", got "${row.prevHash}"',
        );
      }

      // Verify payload_json is valid JSON matching canonical serialization.
      try {
        final decoded = jsonDecode(row.payloadJson);
        final recanonical = canonicalJson(decoded);
        if (recanonical != row.payloadJson) {
          return HashChainVerificationResult(
            isValid: false,
            rowCount: rows.length,
            lastSeq: previousSeq ?? 0,
            lastHash: expectedPrevHash,
            failureSeq: row.seq,
            failureReason: 'Non-canonical payload_json at seq ${row.seq}',
          );
        }
      } on Object catch (error) {
        return HashChainVerificationResult(
          isValid: false,
          rowCount: rows.length,
          lastSeq: previousSeq ?? 0,
          lastHash: expectedPrevHash,
          failureSeq: row.seq,
          failureReason: 'Invalid JSON payload at seq ${row.seq}: $error',
        );
      }

      final recomputed = sha256Hex(row.payloadJson);
      if (recomputed != row.payloadHash) {
        return HashChainVerificationResult(
          isValid: false,
          rowCount: rows.length,
          lastSeq: previousSeq ?? 0,
          lastHash: expectedPrevHash,
          failureSeq: row.seq,
          failureReason:
              'Hash mismatch at seq ${row.seq}: '
              'expected "$recomputed", got "${row.payloadHash}"',
        );
      }

      expectedPrevHash = row.payloadHash;
      previousSeq = row.seq;
    }

    final storedLastHash = await _readLastHash();
    if (storedLastHash != expectedPrevHash) {
      return HashChainVerificationResult(
        isValid: false,
        rowCount: rows.length,
        lastSeq: previousSeq!,
        lastHash: expectedPrevHash,
        failureSeq: previousSeq,
        failureReason:
            'sync_state.last_hash ("$storedLastHash") does not match tail '
            'outbox hash ("$expectedPrevHash")',
      );
    }

    final storedNextSeq = await _readStoredNextSeq();
    if (storedNextSeq <= previousSeq!) {
      return HashChainVerificationResult(
        isValid: false,
        rowCount: rows.length,
        lastSeq: previousSeq,
        lastHash: expectedPrevHash,
        failureSeq: previousSeq,
        failureReason:
            'sync_state.next_seq ($storedNextSeq) must exceed tail seq '
            '($previousSeq)',
      );
    }

    return HashChainVerificationResult(
      isValid: true,
      rowCount: rows.length,
      lastSeq: previousSeq,
      lastHash: expectedPrevHash,
    );
  }

  /// Re-points all **unsent** (`status == 'pending'`) outbox rows that
  /// reference [pendingProductId] (or any pending packaging unit in
  /// [unitIdMap]) to [existingProductId] inside the caller's active Drift
  /// transaction, then recomputes `payload_hash` and re-links `prev_hash`
  /// across any subsequent unsent rows so [verifyHashChain] remains valid
  /// (`TAS2-116`).
  ///
  /// Already-sent rows (`status != 'pending'`) are NEVER modified.
  /// Returns the list of `(collection, docId)` pairs whose payloads were
  /// rewritten.
  Future<List<({String collection, String docId})>>
  repointPendingProductInTransaction({
    required String pendingProductId,
    required String existingProductId,
    Map<String, String?> unitIdMap = const <String, String?>{},
  }) async {
    if (!_db.isInTransaction) {
      throw StateError(
        'OutboxWriter.repointPendingProductInTransaction must be called '
        'inside AppDatabase.transaction()',
      );
    }
    if (pendingProductId == existingProductId) {
      return const <({String collection, String docId})>[];
    }

    final rows = await (_db.select(
      _db.syncOutbox,
    )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
    if (rows.isEmpty) {
      return const <({String collection, String docId})>[];
    }

    final rewrittenDocs = <({String collection, String docId})>[];
    var expectedPrevHash = rows.first.seq == 1 ? '' : rows.first.prevHash;
    var tailHashChanged = false;

    for (final row in rows) {
      var currentPayloadJson = row.payloadJson;
      var currentHash = row.payloadHash;
      var currentPrevHash = row.prevHash;

      final isUnsentCandidate =
          row.status == 'pending' &&
          !(row.collection == 'products' && row.docId == pendingProductId);

      var rowChanged = false;
      if (isUnsentCandidate) {
        final mayContainPending =
            currentPayloadJson.contains(pendingProductId) ||
            unitIdMap.keys.any(currentPayloadJson.contains);
        if (mayContainPending) {
          final decoded = jsonDecode(currentPayloadJson);
          final replaced = _replaceProductReferences(
            decoded,
            pendingProductId: pendingProductId,
            existingProductId: existingProductId,
            unitIdMap: unitIdMap,
          );
          if (replaced.changed) {
            currentPayloadJson = canonicalJson(replaced.value);
            currentHash = sha256Hex(currentPayloadJson);
            rowChanged = true;
            rewrittenDocs.add((collection: row.collection, docId: row.docId));
          }
        }
        if (currentPrevHash != expectedPrevHash) {
          currentPrevHash = expectedPrevHash;
          rowChanged = true;
        }
      }

      if (rowChanged) {
        await (_db.update(
          _db.syncOutbox,
        )..where((t) => t.seq.equals(row.seq))).write(
          SyncOutboxCompanion(
            payloadJson: Value(currentPayloadJson),
            payloadHash: Value(currentHash),
            prevHash: Value(currentPrevHash),
          ),
        );
        tailHashChanged = true;
      }

      expectedPrevHash = currentHash;
    }

    if (tailHashChanged) {
      await _upsertSyncState(
        key: SyncStateKeys.lastHash,
        value: expectedPrevHash,
        updatedAtMs: _now().toUtc().millisecondsSinceEpoch,
      );
    }

    return List<({String collection, String docId})>.unmodifiable(
      rewrittenDocs,
    );
  }

  static ({Object? value, bool changed}) _replaceProductReferences(
    Object? node, {
    required String pendingProductId,
    required String existingProductId,
    required Map<String, String?> unitIdMap,
  }) {
    if (node is List<Object?>) {
      var changed = false;
      final out = <Object?>[];
      for (final item in node) {
        final next = _replaceProductReferences(
          item,
          pendingProductId: pendingProductId,
          existingProductId: existingProductId,
          unitIdMap: unitIdMap,
        );
        if (next.changed) changed = true;
        out.add(next.value);
      }
      return (value: out, changed: changed);
    }
    if (node is Map<Object?, Object?>) {
      var changed = false;
      final out = <String, Object?>{};
      for (final entry in node.entries) {
        final key = entry.key.toString();
        final rawVal = entry.value;
        if (key == 'productId' && rawVal == pendingProductId) {
          out[key] = existingProductId;
          changed = true;
        } else if (key == 'productUnitId' &&
            rawVal is String &&
            unitIdMap.containsKey(rawVal)) {
          out[key] = unitIdMap[rawVal];
          changed = true;
        } else {
          final next = _replaceProductReferences(
            rawVal,
            pendingProductId: pendingProductId,
            existingProductId: existingProductId,
            unitIdMap: unitIdMap,
          );
          if (next.changed) changed = true;
          out[key] = next.value;
        }
      }
      return (value: out, changed: changed);
    }
    return (value: node, changed: false);
  }

  Future<int> _allocateNextSeq() async {
    final storedNext = await _readStoredNextSeq();
    final maxExp = _db.syncOutbox.seq.max();
    final maxRow = await (_db.selectOnly(
      _db.syncOutbox,
    )..addColumns([maxExp])).getSingle();
    final maxExisting = maxRow.read(maxExp) ?? 0;

    final candidate = storedNext > maxExisting + 1
        ? storedNext
        : maxExisting + 1;
    return candidate < 1 ? 1 : candidate;
  }

  Future<int> _readStoredNextSeq() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((t) => t.key.equals(SyncStateKeys.nextSeq))).getSingleOrNull();
    if (row == null) return 1;
    return int.tryParse(row.value) ?? 1;
  }

  Future<String> _readLastHash() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((t) => t.key.equals(SyncStateKeys.lastHash))).getSingleOrNull();
    return row?.value ?? '';
  }

  Future<void> _upsertSyncState({
    required String key,
    required String value,
    required int updatedAtMs,
  }) async {
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: key,
            value: value,
            updatedAt: updatedAtMs,
          ),
        );
  }
}
