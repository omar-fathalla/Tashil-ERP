import 'package:drift/drift.dart' show Value;
import 'package:tashil_erp/core/auth/role.dart' show cairoBusinessDay;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';

/// Local stock delta written atomically alongside an immutable document commit
/// (`core-schema §5.4`).
class LocalMovementInput {
  const new({
    required this.productId,
    required this.quantityMilli,
    required this.sourceType,
    required this.lineNo,
  });

  final String productId;

  /// Signed thousandths of the base unit (`+` in, `-` out).
  final int quantityMilli;

  /// `OPENING | PURCHASE | PURCHASE_RETURN | SALE | SALE_RETURN | TRANSFER_OUT
  /// | TRANSFER_IN | COUNT | WASTE`.
  final String sourceType;
  final int lineNo;
}

/// Pre-hash envelope passed to the caller's payload builder inside
/// [DocumentCommitter.commit].
class DocumentEnvelope {
  const new({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.deviceTimeUtc,
    required this.businessDay,
    required this.createdBy,
  });

  final String id;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final DateTime deviceTimeUtc;
  final String businessDay;
  final String createdBy;
}

/// Metadata produced by [DocumentCommitter.commit] after allocating the ULID,
/// sequence number, canonical JSON payload, hash chain link, and local stock
/// movements — passed into the caller's `writeDocument` callback inside the
/// same Drift transaction.
class DocumentCommitMeta {
  const new({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.deviceTimeUtc,
    required this.businessDay,
    required this.createdBy,
    required this.payloadJson,
    required this.payloadHash,
    required this.prevHash,
  });

  final String id;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final DateTime deviceTimeUtc;
  final String businessDay;
  final String createdBy;
  final String payloadJson;
  final String payloadHash;
  final String prevHash;
}

/// Result returned by [DocumentCommitter.commit] combining the committed
/// metadata with the caller's document return value.
class DocumentCommitResult<T> {
  const new({required this.meta, required this.value});

  final DocumentCommitMeta meta;
  final T value;
}

/// Atomic commit coordinator for immutable device documents
/// (`core-schema §1.6`, `§5.4`, `§6.2`, `§6.3`, Step 04).
///
/// Inside **one Drift SQLite transaction**, [commit]:
/// 1. Mints a monotonic ULID persisted via `sync_state.ulid_last_ms` (never
///    reverses even if the device wall clock jumps backwards).
/// 2. Captures `deviceTime` (epoch ms UTC) and `businessDay` (`yyyyMMdd` in
///    `Africa/Cairo`).
/// 3. Enqueues one row in `sync_outbox` via [OutboxWriter] (allocating
///    `device_seq`, canonical JSON, SHA-256 `payload_hash`, `prev_hash` chain).
/// 4. Inserts every [LocalMovementInput] into `local_stock_movements` linked
///    to `sourceId = docId` and `deviceSeq = seq`.
/// 5. Invokes the caller's `writeDocument(meta)` callback to persist the
///    document table row(s).
///
/// Any thrown exception rolls back all of the above atomically.
class DocumentCommitter {
  new(
    this._db, {
    OutboxWriter? outboxWriter,
    UlidFactory? ulidFactory,
    DateTime Function()? now,
    this.onAfterCommit,
  }) : _now = now ?? DateTime.now,
       _outbox = outboxWriter ?? OutboxWriter(_db, now: now),
       _ulidFactory = ulidFactory ?? UlidFactory();

  final AppDatabase _db;
  final DateTime Function() _now;
  final OutboxWriter _outbox;
  final UlidFactory _ulidFactory;
  final Future<void> Function()? onAfterCommit;

  /// Commits one immutable document, its optional [movements], and one
  /// `sync_outbox` row inside a single Drift transaction.
  Future<DocumentCommitResult<T>> commit<T>({
    required String docType,
    required String collection,
    required String branchId,
    required String deviceId,
    required String createdBy,
    required Map<String, Object?> Function(DocumentEnvelope env) buildPayload,
    required Future<T> Function(DocumentCommitMeta meta) writeDocument,
    List<LocalMovementInput> movements = const <LocalMovementInput>[],
    String? explicitDocId,
    DateTime? explicitDeviceTime,
  }) async {
    if (explicitDocId != null && explicitDocId.trim().isEmpty) {
      throw ArgumentError.value(
        explicitDocId,
        'explicitDocId',
        'Must not be empty when supplied',
      );
    }

    final inOuterTransaction = _db.isInTransaction;
    final result = await _db.transaction<DocumentCommitResult<T>>(() async {
      final deviceTimeUtc = (explicitDeviceTime ?? _now()).toUtc();
      final deviceTimeMs = deviceTimeUtc.millisecondsSinceEpoch;
      final businessDay = cairoBusinessDay(deviceTimeUtc);

      final persistedLastMs = await _readUlidLastMs();
      var effectiveUlidMs = deviceTimeMs;
      if (persistedLastMs >= 0 && deviceTimeMs <= persistedLastMs) {
        // After a cold restart with a moved-back or same-ms wall clock, a fresh
        // UlidFactory has no memory of the previous session's random suffix, so
        // advance by +1ms to guarantee strict lexicographical ordering across
        // restarts (`sync-strategy §10.6`). Within the same session,
        // UlidFactory increments its random component monotonically in-place.
        effectiveUlidMs = _ulidFactory.lastTimestampMs >= persistedLastMs
            ? _ulidFactory.lastTimestampMs
            : persistedLastMs + 1;
      } else if (_ulidFactory.lastTimestampMs > effectiveUlidMs) {
        effectiveUlidMs = _ulidFactory.lastTimestampMs;
      }

      var mintedUlid = false;
      String nextMonotonicUlid() {
        mintedUlid = true;
        final ulid = _ulidFactory.next(effectiveUlidMs);
        effectiveUlidMs = _ulidFactory.lastTimestampMs;
        return ulid;
      }

      final docId = explicitDocId ?? nextMonotonicUlid();

      final outboxResult = await _outbox.writeInTransaction(
        docType: docType,
        collection: collection,
        docId: docId,
        createdAtMs: deviceTimeMs,
        buildPayload: (seq) => buildPayload(
          DocumentEnvelope(
            id: docId,
            branchId: branchId,
            deviceId: deviceId,
            deviceSeq: seq,
            deviceTimeMs: deviceTimeMs,
            deviceTimeUtc: deviceTimeUtc,
            businessDay: businessDay,
            createdBy: createdBy,
          ),
        ),
      );

      final trimmedCreatedBy = createdBy.trim();
      for (final movement in movements) {
        await _db
            .into(_db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: nextMonotonicUlid(),
                branchId: branchId,
                productId: movement.productId,
                quantityMilli: movement.quantityMilli,
                sourceType: movement.sourceType,
                sourceId: docId,
                lineNo: movement.lineNo,
                deviceSeq: outboxResult.seq,
                deviceTime: deviceTimeMs,
                createdBy: Value(
                  trimmedCreatedBy.isEmpty ? null : trimmedCreatedBy,
                ),
              ),
            );
      }

      if (mintedUlid && effectiveUlidMs > persistedLastMs) {
        await _writeUlidLastMs(effectiveUlidMs, updatedAtMs: deviceTimeMs);
      }

      final meta = DocumentCommitMeta(
        id: docId,
        branchId: branchId,
        deviceId: deviceId,
        deviceSeq: outboxResult.seq,
        deviceTimeMs: deviceTimeMs,
        deviceTimeUtc: deviceTimeUtc,
        businessDay: businessDay,
        createdBy: createdBy,
        payloadJson: outboxResult.payloadJson,
        payloadHash: outboxResult.payloadHash,
        prevHash: outboxResult.prevHash,
      );

      final value = await writeDocument(meta);
      return DocumentCommitResult<T>(meta: meta, value: value);
    });

    if (!inOuterTransaction && onAfterCommit != null) {
      await onAfterCommit!();
    }
    return result;
  }

  /// Re-points local stock movement references from a discarded pending
  /// offline product (`revision == 0`) to the existing server-registered
  /// product inside an active Drift transaction (`TAS2-116`, Decision #23).
  ///
  /// Does not create, delete, or alter any stock quantity — preserves
  /// `AGENTS.md` Rule #8 while re-associating movements written while offline.
  static Future<void> repointLocalMovementsProductInTransaction(
    AppDatabase db, {
    required String fromProductId,
    required String toProductId,
  }) async {
    if (!db.isInTransaction) {
      throw StateError(
        'repointLocalMovementsProductInTransaction must be called inside '
        'AppDatabase.transaction().',
      );
    }
    if (fromProductId == toProductId) return;
    await (db.update(db.localStockMovements)
          ..where((t) => t.productId.equals(fromProductId)))
        .write(LocalStockMovementsCompanion(productId: Value(toProductId)));
  }

  /// Runs [onAfterCommit] outside of an enclosing Drift transaction after a
  /// nested [commit] call completes.
  Future<void> runAfterCommit() async {
    if (onAfterCommit != null) {
      await onAfterCommit!();
    }
  }

  Future<int> _readUlidLastMs() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((t) => t.key.equals(SyncStateKeys.ulidLastMs))).getSingleOrNull();
    if (row == null) return -1;
    return int.tryParse(row.value) ?? -1;
  }

  Future<void> _writeUlidLastMs(int lastMs, {required int updatedAtMs}) async {
    if (lastMs < 0) return;
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: SyncStateKeys.ulidLastMs,
            value: '$lastMs',
            updatedAt: updatedAtMs,
          ),
        );
  }
}
