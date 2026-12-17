import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';

/// Callback that mirrors an outbox outcome into a local Drift document table's
/// `sync_status` / `synced_at` columns inside the same transaction
/// (`core-schema §1.6(b)`, `docs/plan/steps/05-sync-engine.md` PR A).
typedef DocumentStatusMirrorCallback = Future<void> Function(
  AppDatabase db, {
  required String docId,
  required String syncStatus,
  int? syncedAtMs,
});

/// Default local document-table mirrors registered on `AppDatabase`.
///
/// Future steps (POS `sales`, `saleReturns`, `shifts`, `stockTransfers`, etc.)
/// register their tables alongside `auditLogs` without modifying [PushWorker].
Map<String, DocumentStatusMirrorCallback> defaultDocumentStatusMirrors() {
  return <String, DocumentStatusMirrorCallback>{
    'auditLogs': (db, {required docId, required syncStatus, syncedAtMs}) async {
      await (db.update(
        db.sensitiveAuditLogs,
      )..where((t) => t.id.equals(docId))).write(
        SensitiveAuditLogsCompanion(
          syncStatus: Value(syncStatus),
          syncedAt: syncedAtMs != null
              ? Value(syncedAtMs)
              : const Value.absent(),
        ),
      );
    },
    'products': (db, {required docId, required syncStatus, syncedAtMs}) async {
      if (syncStatus != 'synced') return;
      // Clear pending flag (`revision == 0 -> 1`) on the confirmed product and
      // its pending barcodes without downgrading any higher pulled revision
      // (`TAS2-116`, Decision #23).
      await (db.update(
        db.products,
      )..where((t) => t.id.equals(docId) & t.revision.equals(0))).write(
        ProductsCompanion(
          revision: const Value(1),
          updatedAt: syncedAtMs != null
              ? Value(syncedAtMs)
              : const Value.absent(),
        ),
      );
      await (db.update(
        db.productBarcodes,
      )..where((t) => t.productId.equals(docId) & t.revision.equals(0))).write(
        ProductBarcodesCompanion(
          revision: const Value(1),
          updatedAt: syncedAtMs != null
              ? Value(syncedAtMs)
              : const Value.absent(),
        ),
      );
    },
    'purchases': (db, {required docId, required syncStatus, syncedAtMs}) async {
      await (db.update(db.purchases)..where((t) => t.id.equals(docId))).write(
        PurchasesCompanion(
          syncStatus: Value(syncStatus),
          syncedAt: syncedAtMs != null
              ? Value(syncedAtMs)
              : const Value.absent(),
        ),
      );
    },
    'purchaseVoids':
        (db, {required docId, required syncStatus, syncedAtMs}) async {
          await (db.update(
            db.purchaseVoids,
          )..where((t) => t.id.equals(docId))).write(
            PurchaseVoidsCompanion(
              syncStatus: Value(syncStatus),
              syncedAt: syncedAtMs != null
                  ? Value(syncedAtMs)
                  : const Value.absent(),
            ),
          );
        },
    'purchaseReturns':
        (db, {required docId, required syncStatus, syncedAtMs}) async {
          await (db.update(
            db.purchaseReturns,
          )..where((t) => t.id.equals(docId))).write(
            PurchaseReturnsCompanion(
              syncStatus: Value(syncStatus),
              syncedAt: syncedAtMs != null
                  ? Value(syncedAtMs)
                  : const Value.absent(),
            ),
          );
        },
    'sales': (db, {required docId, required syncStatus, syncedAtMs}) async {
      await (db.update(db.sales)..where((t) => t.id.equals(docId))).write(
        SalesCompanion(
          syncStatus: Value(syncStatus),
          syncedAt: syncedAtMs != null
              ? Value(syncedAtMs)
              : const Value.absent(),
        ),
      );
    },
    'saleReturns':
        (db, {required docId, required syncStatus, syncedAtMs}) async {
          await (db.update(
            db.saleReturns,
          )..where((t) => t.id.equals(docId))).write(
            SaleReturnsCompanion(
              syncStatus: Value(syncStatus),
              syncedAt: syncedAtMs != null
                  ? Value(syncedAtMs)
                  : const Value.absent(),
            ),
          );
        },
    'shifts': (db, {required docId, required syncStatus, syncedAtMs}) async {
      await (db.update(db.shifts)..where((t) => t.id.equals(docId))).write(
        ShiftsCompanion(
          syncStatus: Value(syncStatus),
          syncedAt: syncedAtMs != null
              ? Value(syncedAtMs)
              : const Value.absent(),
        ),
      );
    },
    'shiftCloses':
        (db, {required docId, required syncStatus, syncedAtMs}) async {
          await (db.update(
            db.shiftCloses,
          )..where((t) => t.id.equals(docId))).write(
            ShiftClosesCompanion(
              syncStatus: Value(syncStatus),
              syncedAt: syncedAtMs != null
                  ? Value(syncedAtMs)
                  : const Value.absent(),
            ),
          );
        },
    'cashMovements':
        (db, {required docId, required syncStatus, syncedAtMs}) async {
          await (db.update(
            db.cashMovements,
          )..where((t) => t.id.equals(docId))).write(
            CashMovementsCompanion(
              syncStatus: Value(syncStatus),
              syncedAt: syncedAtMs != null
                  ? Value(syncedAtMs)
                  : const Value.absent(),
            ),
          );
        },
    'stockTransfers':
        (db, {required docId, required syncStatus, syncedAtMs}) async {
          await (db.update(
            db.stockTransfers,
          )..where((t) => t.id.equals(docId))).write(
            StockTransfersCompanion(
              syncStatus: Value(syncStatus),
              syncedAt: syncedAtMs != null
                  ? Value(syncedAtMs)
                  : const Value.absent(),
            ),
          );
        },
    'transferReceipts':
        (db, {required docId, required syncStatus, syncedAtMs}) async {
          await (db.update(
            db.transferReceipts,
          )..where((t) => t.id.equals(docId))).write(
            TransferReceiptsCompanion(
              syncStatus: Value(syncStatus),
              syncedAt: syncedAtMs != null
                  ? Value(syncedAtMs)
                  : const Value.absent(),
            ),
          );
        },
  };
}

/// Device-side outbox push worker (`sync-strategy §3`, `§11.3`,
/// `docs/plan/steps/05-sync-engine.md` PR A, `TAS2-32`).
///
/// Guarantees:
/// - Single-flight execution: concurrent triggers never double-send the same
///   batch simultaneously.
/// - Crash recovery: rows left in `in_flight` when no flight is active are
///   reset to `pending` so retries safely reuse the same `seq` & ULID.
/// - Strict `seq ASC` batching up to `batchSize` (default `20`, max `20`).
/// - Per-row state transitions inside ONE Drift transaction:
///   - `created` / `duplicate` → `synced` + `acked_at` + mirror `sync_status`
///   - `conflict` → `poison` + mirror `sync_status = 'poison'` (never blocks)
///   - `failed` → `failed` + mirror `sync_status = 'failed'` (never blocks)
/// - Transient transport errors reset the batch `in_flight` → `pending` with
///   exponential backoff + jitter (`PushBackoffPolicy`) without allocating new
///   `seq` or ULIDs.
/// - Auth/lockout errors reset the batch to `pending` (zero data loss) and
///   report `authBlocked = true`.
class PushWorker {
  new(
    this._db, {
    required this.transport,
    DateTime Function()? now,
    this.backoffPolicy = const PushBackoffPolicy(),
    this.batchSize = kMaxSyncPushBatchSize,
    this.inFlightTimeoutMs = 60 * 1000,
    Map<String, DocumentStatusMirrorCallback>? documentMirrors,
    this.onAfterAck,
  }) : assert(
         batchSize >= 1 && batchSize <= kMaxSyncPushBatchSize,
         'batchSize must be between 1 and $kMaxSyncPushBatchSize',
       ),
       assert(inFlightTimeoutMs > 0, 'inFlightTimeoutMs must be positive'),
       _now = now ?? DateTime.now,
       _documentMirrors = <String, DocumentStatusMirrorCallback>{
         ...defaultDocumentStatusMirrors(),
         ...?documentMirrors,
       };

  final AppDatabase _db;
  final SyncPushTransport transport;
  final DateTime Function() _now;
  final PushBackoffPolicy backoffPolicy;
  final int batchSize;

  /// Lease duration for `in_flight` rows (`60s`, > 30s callable timeout) so a
  /// concurrent isolate never clobbers an active push while crashed/stale
  /// flights are still recovered automatically.
  final int inFlightTimeoutMs;
  final Map<String, DocumentStatusMirrorCallback> _documentMirrors;
  final Future<void> Function()? onAfterAck;

  Future<PushRunSummary>? _activeRun;

  /// Whether a push batch or drain loop is currently in flight.
  bool get isRunning => _activeRun != null;

  /// Pushes at most one ordered batch (up to [batchSize] rows).
  ///
  /// If a push is already running, awaits that flight instead of launching a
  /// duplicate concurrent network request.
  Future<PushRunSummary> pushOnce() {
    final existing = _activeRun;
    if (existing != null) return existing;

    final future = _runSingleBatch();
    _activeRun = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_activeRun, future)) {
          _activeRun = null;
        }
      }),
    );
    return future;
  }

  /// Drains all currently eligible `pending` outbox rows in ordered batches
  /// until the queue is empty, a transient/auth error pauses retries, or
  /// [maxBatches] batches have been sent.
  Future<PushRunSummary> drain({int maxBatches = 50}) {
    final existing = _activeRun;
    if (existing != null) return existing;

    final future = _runDrainLoop(maxBatches: maxBatches);
    _activeRun = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_activeRun, future)) {
          _activeRun = null;
        }
      }),
    );
    return future;
  }

  Future<PushRunSummary> _runDrainLoop({required int maxBatches}) async {
    var aggregate = const PushRunSummary();
    for (var i = 0; i < maxBatches; i++) {
      final batchSummary = await _runSingleBatch();
      aggregate = aggregate.merge(batchSummary);
      if (batchSummary.batchesSent == 0 ||
          batchSummary.retriedCount > 0 ||
          batchSummary.authBlocked) {
        break;
      }
    }
    return aggregate;
  }

  Future<PushRunSummary> _runSingleBatch() async {
    final nowMs = _now().toUtc().millisecondsSinceEpoch;

    // Step 1: Atomically recover stale/expired `in_flight` rows (whose lease
    // expired or is missing), select up to `batchSize` eligible `pending` rows
    // in strict `seq ASC` order, and transition them to `in_flight` with a
    // lease (`next_attempt_at = nowMs + inFlightTimeoutMs`).
    final batchSelection = await _db
        .transaction<({List<OutboxRow> rows, int remainingPending})>(() async {
          await (_db.update(_db.syncOutbox)..where(
                (t) =>
                    t.status.equals('in_flight') &
                    (t.nextAttemptAt.isNull() |
                        t.nextAttemptAt.isSmallerOrEqualValue(nowMs)),
              ))
              .write(
                const SyncOutboxCompanion(
                  status: Value('pending'),
                  nextAttemptAt: Value(null),
                ),
              );

          final eligible =
              await (_db.select(_db.syncOutbox)
                    ..where(
                      (t) =>
                          t.status.equals('pending') &
                          (t.nextAttemptAt.isNull() |
                              t.nextAttemptAt.isSmallerOrEqualValue(nowMs)),
                    )
                    ..orderBy([(t) => OrderingTerm.asc(t.seq)])
                    ..limit(batchSize))
                  .get();

          if (eligible.isEmpty) {
            return (rows: const <OutboxRow>[], remainingPending: 0);
          }

          // Hold back any outbox document referencing a pending/unresolved
          // offline product (`revision == 0` or `products` outbox row still
          // pending/in_flight/poison) until its `product_create` is acked or
          // resolved (`TAS2-116`, Decision #23). Stopping at the first held
          // row preserves the `prev_hash` chain so unsent rows can be cleanly
          // re-pointed and rehashed on duplicate-barcode conflict resolution.
          final pendingProdRows =
              await (_db.selectOnly(_db.products)
                    ..addColumns([_db.products.id])
                    ..where(_db.products.revision.equals(0)))
                  .get();
          final unresolvedProdOutbox =
              await (_db.selectOnly(_db.syncOutbox)
                    ..addColumns([_db.syncOutbox.docId])
                    ..where(
                      _db.syncOutbox.collection.equals('products') &
                          _db.syncOutbox.status.isIn(const <String>[
                            'pending',
                            'in_flight',
                            'poison',
                          ]),
                    ))
                  .get();
          final blockedProductIds = <String>{
            for (final r in pendingProdRows) r.read(_db.products.id)!,
            for (final r in unresolvedProdOutbox) r.read(_db.syncOutbox.docId)!,
          };

          final dispatchable = <OutboxRow>[];
          for (final row in eligible) {
            if (blockedProductIds.isNotEmpty &&
                row.collection != 'products' &&
                blockedProductIds.any(row.payloadJson.contains)) {
              break;
            }
            dispatchable.add(row);
          }

          if (dispatchable.isEmpty) {
            return (rows: const <OutboxRow>[], remainingPending: 0);
          }

          final seqs = dispatchable.map((r) => r.seq).toList(growable: false);
          await (_db.update(
            _db.syncOutbox,
          )..where((t) => t.seq.isIn(seqs))).write(
            SyncOutboxCompanion(
              status: const Value('in_flight'),
              nextAttemptAt: Value(nowMs + inFlightTimeoutMs),
            ),
          );

          final countExp = _db.syncOutbox.seq.count();
          final remainingRow =
              await (_db.selectOnly(_db.syncOutbox)
                    ..addColumns([countExp])
                    ..where(_db.syncOutbox.status.equals('pending')))
                  .getSingle();
          final remainingPending = remainingRow.read(countExp) ?? 0;

          return (rows: dispatchable, remainingPending: remainingPending);
        });

    final batchRows = batchSelection.rows;
    final remainingPendingCount = batchSelection.remainingPending;

    if (batchRows.isEmpty) {
      return const PushRunSummary();
    }

    // Step 2: Decode canonical JSON payloads; any locally corrupted row fails
    // permanently on the device without blocking sibling rows in the batch.
    final sendableItems = <SyncPushItem>[];
    final sendableRowsBySeq = <int, OutboxRow>{};
    final locallyCorruptedRows = <(OutboxRow, String)>[];

    for (final row in batchRows) {
      try {
        final decoded = jsonDecode(row.payloadJson);
        if (decoded is! Map) {
          locallyCorruptedRows.add((row, 'local_payload_not_object'));
          continue;
        }
        final payload = decoded.cast<String, Object?>();
        sendableRowsBySeq[row.seq] = row;
        sendableItems.add(
          SyncPushItem(
            seq: row.seq,
            docType: row.docType,
            collection: row.collection,
            docId: row.docId,
            payload: payload,
            hash: row.payloadHash,
            prevHash: row.prevHash,
            deviceTime: row.createdAt,
          ),
        );
      } on Object catch (error) {
        locallyCorruptedRows.add((row, 'local_json_decode_error: $error'));
      }
    }

    if (locallyCorruptedRows.isNotEmpty) {
      await _db.transaction(() async {
        for (final (row, reason) in locallyCorruptedRows) {
          await _markRowPermanentFailure(row, status: 'failed', reason: reason);
        }
      });
    }

    if (sendableItems.isEmpty) {
      return PushRunSummary(
        processedCount: locallyCorruptedRows.length,
        failedCount: locallyCorruptedRows.length,
      );
    }

    // Step 3: Push ordered batch via transport.
    final request = SyncPushRequest(
      items: List<SyncPushItem>.unmodifiable(sendableItems),
      deviceNowMs: nowMs,
      remainingPendingCount: remainingPendingCount,
    );

    SyncPushResponse response;
    try {
      response = await transport.pushBatch(request);
    } on SyncPushTransportException catch (error) {
      final retryNowMs = _now().toUtc().millisecondsSinceEpoch;
      await _handleTransportFailure(
        sendableRowsBySeq.values.toList(growable: false),
        error: error,
        nowMs: retryNowMs,
      );
      return PushRunSummary(
        batchesSent: 1,
        processedCount: locallyCorruptedRows.length,
        failedCount: locallyCorruptedRows.length,
        retriedCount: error.kind == SyncTransportErrorKind.authBlocked
            ? 0
            : sendableItems.length,
        authBlocked: error.kind == SyncTransportErrorKind.authBlocked,
        lastError: error.message,
      );
    } on Object catch (error) {
      final retryNowMs = _now().toUtc().millisecondsSinceEpoch;
      final wrapped = SyncPushTransportException(
        kind: SyncTransportErrorKind.transient,
        code: 'unexpected-error',
        message: '$error',
      );
      await _handleTransportFailure(
        sendableRowsBySeq.values.toList(growable: false),
        error: wrapped,
        nowMs: retryNowMs,
      );
      return PushRunSummary(
        batchesSent: 1,
        processedCount: locallyCorruptedRows.length,
        failedCount: locallyCorruptedRows.length,
        retriedCount: sendableItems.length,
        lastError: wrapped.message,
      );
    }

    // Step 4: Apply per-row server outcomes atomically in one transaction.
    final ackNowMs = _now().toUtc().millisecondsSinceEpoch;
    var syncedCount = 0;
    var duplicateCount = 0;
    var poisonCount = 0;
    var failedCount = locallyCorruptedRows.length;
    var retriedCount = 0;

    final seenSeqs = <int>{};

    await _db.transaction(() async {
      for (final itemResult in response.results) {
        final row = sendableRowsBySeq[itemResult.seq];
        if (row == null) continue;
        seenSeqs.add(row.seq);

        switch (itemResult.status) {
          case SyncPushItemStatus.created:
            await _markRowSynced(row, ackedAtMs: ackNowMs);
            syncedCount++;
          case SyncPushItemStatus.duplicate:
            await _markRowSynced(row, ackedAtMs: ackNowMs);
            syncedCount++;
            duplicateCount++;
          case SyncPushItemStatus.conflict:
            final conflictReason = itemResult.conflict != null
                ? itemResult.conflict!.encodeOutboxReason()
                : (itemResult.reason ?? 'hash_conflict');
            await _markRowPermanentFailure(
              row,
              status: 'poison',
              reason: conflictReason,
            );
            poisonCount++;
          case SyncPushItemStatus.failed:
            await _markRowPermanentFailure(
              row,
              status: 'failed',
              reason: itemResult.reason ?? 'server_rejected',
            );
            failedCount++;
        }
      }

      // Any row sent in the batch but missing from the server response is
      // safely returned to `pending` with backoff so it will be retried.
      for (final row in sendableRowsBySeq.values) {
        if (seenSeqs.contains(row.seq)) continue;
        final nextAttempts = row.attempts + 1;
        final delayMs = backoffPolicy.delayMsForAttempt(nextAttempts);
        await (_db.update(
          _db.syncOutbox,
        )..where((t) => t.seq.equals(row.seq))).write(
          SyncOutboxCompanion(
            status: const Value('pending'),
            attempts: Value(nextAttempts),
            nextAttemptAt: Value(ackNowMs + delayMs),
            lastError: const Value('missing_server_ack'),
          ),
        );
        retriedCount++;
      }

      // Persist sync_state metadata for the Home indicator & clock-skew check.
      await _upsertSyncState(
        key: SyncStateKeys.lastPushAt,
        value: '$ackNowMs',
        updatedAtMs: ackNowMs,
      );
      await _upsertSyncState(
        key: SyncStateKeys.clockOffsetMs,
        value: '${response.clockOffsetMs}',
        updatedAtMs: ackNowMs,
      );
      await _upsertSyncState(
        key: SyncStateKeys.clockSkew,
        value: response.clockSkew ? '1' : '0',
        updatedAtMs: ackNowMs,
      );
    });

    if (syncedCount > 0 && onAfterAck != null) {
      await onAfterAck!();
    }

    return PushRunSummary(
      batchesSent: 1,
      processedCount: syncedCount + poisonCount + failedCount,
      syncedCount: syncedCount,
      duplicateCount: duplicateCount,
      poisonCount: poisonCount,
      failedCount: failedCount,
      retriedCount: retriedCount,
      clockSkew: response.clockSkew,
      deviceRevoked: response.deviceStatus == 'revoked',
    );
  }

  Future<void> _handleTransportFailure(
    List<OutboxRow> rows, {
    required SyncPushTransportException error,
    required int nowMs,
  }) async {
    await _db.transaction(() async {
      for (final row in rows) {
        if (error.kind == SyncTransportErrorKind.authBlocked) {
          // Keep rows pending with zero data loss; operator re-activates or
          // refreshes auth without losing queued receipts
          // (sync-strategy §11.3).
          await (_db.update(
            _db.syncOutbox,
          )..where((t) => t.seq.equals(row.seq))).write(
            SyncOutboxCompanion(
              status: const Value('pending'),
              nextAttemptAt: const Value(null),
              lastError: Value(error.message),
            ),
          );
          continue;
        }

        final nextAttempts = row.attempts + 1;
        final delayMs = backoffPolicy.delayMsForAttempt(nextAttempts);
        await (_db.update(
          _db.syncOutbox,
        )..where((t) => t.seq.equals(row.seq))).write(
          SyncOutboxCompanion(
            status: const Value('pending'),
            attempts: Value(nextAttempts),
            nextAttemptAt: Value(nowMs + delayMs),
            lastError: Value(error.message),
          ),
        );
      }
    });
  }

  Future<void> _markRowSynced(OutboxRow row, {required int ackedAtMs}) async {
    await (_db.update(
      _db.syncOutbox,
    )..where((t) => t.seq.equals(row.seq))).write(
      SyncOutboxCompanion(
        status: const Value('synced'),
        ackedAt: Value(ackedAtMs),
        nextAttemptAt: const Value(null),
        lastError: const Value(null),
      ),
    );
    await _mirrorDocumentStatus(
      collection: row.collection,
      docId: row.docId,
      syncStatus: 'synced',
      syncedAtMs: ackedAtMs,
    );
  }

  Future<void> _markRowPermanentFailure(
    OutboxRow row, {
    required String status,
    required String reason,
  }) async {
    await (_db.update(
      _db.syncOutbox,
    )..where((t) => t.seq.equals(row.seq))).write(
      SyncOutboxCompanion(
        status: Value(status),
        attempts: Value(row.attempts + 1),
        nextAttemptAt: const Value(null),
        lastError: Value(reason),
      ),
    );
    await _mirrorDocumentStatus(
      collection: row.collection,
      docId: row.docId,
      syncStatus: status,
    );
  }

  Future<void> _mirrorDocumentStatus({
    required String collection,
    required String docId,
    required String syncStatus,
    int? syncedAtMs,
  }) async {
    final mirror = _documentMirrors[collection];
    if (mirror == null) return;
    await mirror(
      _db,
      docId: docId,
      syncStatus: syncStatus,
      syncedAtMs: syncedAtMs,
    );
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

/// Battery-friendly push trigger coordinator (`sync-strategy §3`, `§11.5`,
/// `docs/plan/steps/05-sync-engine.md` PR A, `TAS2-32`).
///
/// Triggers [PushWorker.drain]:
/// 1. Immediately after each local document commit ([notifyCommit]).
/// 2. On connectivity recovery ([notifyOnline]) after a random `0..10s`
///    reconnect jitter (`sync-strategy §11.5`) so terminals in the same branch
///    do not stampede Firestore simultaneously.
/// 3. On a periodic foreground timer (default 60s), skipping network work when
///    the outbox has no `pending` rows to conserve battery/data on Android Go.
class PushSyncScheduler {
  new({
    required this.worker,
    required this.countPending,
    bool Function()? canPush,
    this.backoffPolicy = const PushBackoffPolicy(),
    this.periodicInterval = const Duration(seconds: 60),
    Future<void> Function(Duration delay)? sleep,
    this.onError,
  }) : _canPush = canPush ?? _alwaysTrue,
       _sleep = sleep ?? _defaultSleep;

  static bool _alwaysTrue() => true;
  static Future<void> _defaultSleep(Duration delay) =>
      Future<void>.delayed(delay);

  final PushWorker worker;
  final Future<int> Function() countPending;
  final bool Function() _canPush;
  final PushBackoffPolicy backoffPolicy;
  final Duration periodicInterval;
  final Future<void> Function(Duration delay) _sleep;
  final void Function(Object error, StackTrace stackTrace)? onError;

  Timer? _timer;
  bool _disposed = false;
  bool _pendingReTrigger = false;

  bool get isRunning => _timer != null;

  /// Starts the periodic foreground timer.
  void start() {
    if (_disposed || _timer != null) return;
    _timer = Timer.periodic(periodicInterval, (_) {
      unawaited(triggerIfPending());
    });
  }

  /// Stops the periodic foreground timer without permanently disposing this
  /// scheduler so it can be restarted on lifecycle/identity rebuilds.
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Stops the periodic timer and permanently prevents further scheduled
  /// triggers. Call only when the owning provider/container is disposed.
  void dispose() {
    _disposed = true;
    stop();
  }

  /// Called right after a local document commits (`sync-strategy §3`).
  Future<PushRunSummary?> notifyCommit() {
    if (_disposed || !_canPush()) return Future<PushRunSummary?>.value();
    if (worker.isRunning) {
      _pendingReTrigger = true;
      return Future<PushRunSummary?>.value();
    }
    return _drainSafely();
  }

  /// Called when connectivity returns (`sync-strategy §11.5`), waiting a
  /// random `0..10s` jitter before draining queued documents.
  Future<PushRunSummary?> notifyOnline({int maxJitterMs = 10 * 1000}) async {
    if (_disposed || !_canPush()) return null;
    final pending = await countPending();
    if (pending <= 0) return null;

    final jitterMs = backoffPolicy.reconnectJitterMs(maxJitterMs: maxJitterMs);
    if (jitterMs > 0) {
      await _sleep(Duration(milliseconds: jitterMs));
    }
    if (_disposed || !_canPush()) return null;
    return await _drainSafely();
  }

  /// Drains only when at least one `pending` outbox row exists (Android Go
  /// battery & data safeguard).
  Future<PushRunSummary?> triggerIfPending() async {
    if (_disposed || !_canPush()) return null;
    final pending = await countPending();
    if (pending <= 0) return null;
    return await _drainSafely();
  }

  Future<PushRunSummary?> _drainSafely() async {
    try {
      var summary = await worker.drain();
      while (_pendingReTrigger && !_disposed && _canPush()) {
        _pendingReTrigger = false;
        final followUp = await worker.drain();
        summary = summary.merge(followUp);
        if (followUp.batchesSent == 0 ||
            followUp.retriedCount > 0 ||
            followUp.authBlocked) {
          break;
        }
      }
      return summary;
    } on Object catch (error, stackTrace) {
      onError?.call(error, stackTrace);
      return null;
    }
  }
}
