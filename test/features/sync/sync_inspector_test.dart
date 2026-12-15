import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart'
    show isDevFlavorProvider;
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/sync/data/sync_inspector_repository.dart';
import 'package:tashil_erp/features/sync/domain/sync_inspector_models.dart';
import 'package:tashil_erp/features/sync/presentation/sync_inspector_provider.dart';
import 'package:tashil_erp/features/sync/presentation/sync_inspector_screen.dart';

class _FakeDeadLetterSource implements DeadLetterCountSource {
  int? nextCount = 3;
  int calls = 0;

  @override
  Future<int?> fetchDeadLetterCount({required String companyId}) async {
    calls++;
    return nextCount;
  }
}

void main() {
  const companyId = '01J0000000C0MPANYA00000001';
  const deviceId = '01J0000000DEV1CE0000000001';
  const branchId = '01J0000000BRANCH0000000001';

  group('SyncInspector models, repository & DeadLetterCountSource', () {
    test('value equality, status labels, and timestamp formatting', () {
      const counts = SyncOutboxStatusCounts(
        pending: 2,
        inFlight: 1,
        synced: 5,
        poison: 1,
        failed: 2,
      );
      expect(counts.total, 11);
      expect(counts.attentionCount, 3);
      expect(
        counts,
        const SyncOutboxStatusCounts(
          pending: 2,
          inFlight: 1,
          synced: 5,
          poison: 1,
          failed: 2,
        ),
      );
      expect(counts.hashCode, isNonZero);

      final seqValue = DateTime.utc(2026).year - 2025;
      final itemA = SyncInspectorOutboxItem(
        seq: seqValue,
        docType: 'audit_log',
        collection: 'auditLogs',
        docId: '01J0000000000000000000AD01',
        status: 'pending',
        attempts: 1,
        createdAtMs: 1760000000000,
      );
      final itemB = SyncInspectorOutboxItem(
        seq: seqValue,
        docType: 'audit_log',
        collection: 'auditLogs',
        docId: '01J0000000000000000000AD01',
        status: 'pending',
        attempts: 1,
        createdAtMs: 1760000000000,
      );
      expect(itemA, itemB);
      expect(itemA.hashCode, itemB.hashCode);

      final updatedAtMs = 1760000000000 + seqValue;
      final cursorA = SyncInspectorCursorItem(
        collection: 'categories',
        updatedAtMs: updatedAtMs,
        docId: '01J0000000000000000000CAT1',
      );
      final cursorB = SyncInspectorCursorItem(
        collection: 'categories',
        updatedAtMs: updatedAtMs,
        docId: '01J0000000000000000000CAT1',
      );
      expect(cursorA, cursorB);
      expect(cursorA.hashCode, cursorB.hashCode);

      expect(formatSyncEpochMs(null), 'لم يتم بعد');
      expect(formatSyncEpochMs(0), 'لم يتم بعد');
      expect(formatSyncEpochMs(1760000000000), contains('2025-'));

      expect(statusLabelAr('pending'), 'معلق');
      expect(statusLabelAr('in_flight'), 'قيد الإرسال');
      expect(statusLabelAr('synced'), 'تمت المزامنة');
      expect(statusLabelAr('poison'), 'متوقف (تعارض)');
      expect(statusLabelAr('failed'), 'فشل دائم');
      expect(statusLabelAr('custom'), 'custom');
    });

    test(
      'FirestoreDeadLetterCountSource handles empty id, hook, and errors',
      () async {
        final emptySource = FirestoreDeadLetterCountSource(
          fetchCount: (_) async => 7,
        );
        expect(await emptySource.fetchDeadLetterCount(companyId: '  '), isNull);
        expect(await emptySource.fetchDeadLetterCount(companyId: companyId), 7);

        final errorSource = FirestoreDeadLetterCountSource(
          fetchCount: (_) async => throw StateError('permission-denied'),
        );
        expect(
          await errorSource.fetchDeadLetterCount(companyId: companyId),
          isNull,
        );
      },
    );

    test(
      'SyncInspectorRepository reads counts, rows, cursors and clears backoff',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final dlSource = _FakeDeadLetterSource()..nextCount = 2;
        final repo = SyncInspectorRepository(db, deadLetterSource: dlSource);

        // Seed outbox rows across all 5 statuses.
        for (final (seq, status, nextAttempt, err)
            in <(int, String, int?, String?)>[
              (1, 'synced', null, null),
              (2, 'pending', 1760000999000, 'unavailable'),
              (3, 'in_flight', null, null),
              (4, 'poison', null, 'hash_mismatch'),
              (5, 'failed', null, 'invalid_collection'),
            ]) {
          await db
              .into(db.syncOutbox)
              .insert(
                SyncOutboxCompanion.insert(
                  seq: Value(seq),
                  docType: 'audit_log',
                  collection: 'auditLogs',
                  docId: '01J0000000000000000000AD0$seq',
                  payloadJson: '{}',
                  payloadHash: 'hash$seq',
                  prevHash: seq == 1 ? '' : 'hash${seq - 1}',
                  status: Value(status),
                  attempts: Value(seq),
                  nextAttemptAt: Value(nextAttempt),
                  lastError: Value(err),
                  createdAt: 1760000000000 + seq,
                ),
              );
        }

        await db
            .into(db.syncCursors)
            .insert(
              SyncCursorsCompanion.insert(
                collection: 'categories',
                updatedAt: const Value(1760000050000),
                docId: const Value('01J0000000000000000000CAT1'),
              ),
            );
        for (final (key, value) in const <(String, String)>[
          (SyncStateKeys.lastPushAt, '1760000060000'),
          (SyncStateKeys.lastPullAt, '1760000070000'),
          (SyncStateKeys.clockSkew, '1'),
          (SyncStateKeys.nextSeq, '6'),
          (SyncStateKeys.ulidLastMs, '1760000070000'),
          ('last_full_snapshot_at:categories', '1760000040000'),
        ]) {
          await db
              .into(db.syncState)
              .insert(
                SyncStateCompanion.insert(
                  key: key,
                  value: value,
                  updatedAt: 1760000070000,
                ),
              );
        }

        final snapshot = await repo.watchSnapshot().first;
        expect(snapshot.outboxCounts.pending, 1);
        expect(snapshot.outboxCounts.inFlight, 1);
        expect(snapshot.outboxCounts.synced, 1);
        expect(snapshot.outboxCounts.poison, 1);
        expect(snapshot.outboxCounts.failed, 1);
        expect(snapshot.outboxRows.length, 5);
        expect(snapshot.outboxRows.first.seq, 5); // newest seq DESC
        expect(snapshot.cursors.single.collection, 'categories');
        expect(snapshot.cursors.single.lastFullSnapshotAtMs, 1760000040000);
        expect(snapshot.lastPushAtMs, 1760000060000);
        expect(snapshot.lastPullAtMs, 1760000070000);
        expect(snapshot.clockSkew, isTrue);
        expect(snapshot.nextSeq, 6);
        expect(await repo.fetchServerDeadLetterCount(companyId: companyId), 2);

        // Clearing backoff resets nextAttemptAt on pending rows only.
        final cleared = await repo.clearBackoffForPending();
        expect(cleared, 1);
        final updated = await repo.readSnapshot();
        final pendingRow = updated.outboxRows.firstWhere((r) => r.seq == 2);
        expect(pendingRow.nextAttemptAtMs, isNull);
      },
    );
  });

  group('SyncInspectorScreen widget tests (SUNMI V3 360dp RTL)', () {
    late AppDatabase db;
    late _FakeDeadLetterSource dlSource;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      dlSource = _FakeDeadLetterSource();
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('blocks access in prod flavor and hides HomeScreen dev icon', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isDevFlavorProvider.overrideWithValue(false),
            appDatabaseProvider.overrideWithValue(db),
            deadLetterCountSourceProvider.overrideWithValue(dlSource),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const SyncInspectorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('sync_inspector_prod_blocked')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('sync_inspector_retry_button')),
        findsNothing,
      );

      // HomeScreen hides dev Sync Inspector icon when isDevFlavor is false.
      await tester.pumpWidget(
        ProviderScope(
          key: const Key('home_prod_scope'),
          overrides: [
            isDevFlavorProvider.overrideWithValue(false),
            initialDeviceIdentityProvider.overrideWithValue(null),
            memberRepositoryProvider.overrideWithValue(
              InMemoryMemberRepository(),
            ),
            pinLockoutStoreProvider.overrideWithValue(
              InMemoryPinLockoutStore(),
            ),
            roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository()),
            sensitiveAuditRepositoryProvider.overrideWithValue(
              InMemorySensitiveAuditRepository(),
            ),
            lowStockProvider.overrideWith(
              (_) => Stream.value(const <LowStockItem>[]),
            ),
            pendingSyncCountProvider.overrideWith((_) => Stream.value(0)),
            syncStatusSnapshotProvider.overrideWith(
              (_) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
            ),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home_sync_inspector_button')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets(
      'renders counts, cursors, clock skew, dead-letter count, filter, and retry/pull actions',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                seq: const Value(1),
                docType: 'audit_log',
                collection: 'auditLogs',
                docId: '01J0000000000000000000AD01',
                payloadJson: '{}',
                payloadHash: 'h1',
                prevHash: '',
                status: const Value('pending'),
                attempts: const Value(2),
                lastError: const Value('unavailable'),
                createdAt: 1760000000000,
              ),
            );
        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                seq: const Value(2),
                docType: 'audit_log',
                collection: 'auditLogs',
                docId: '01J0000000000000000000AD02',
                payloadJson: '{}',
                payloadHash: 'h2',
                prevHash: 'h1',
                status: const Value('poison'),
                attempts: const Value(1),
                lastError: const Value('hash_mismatch'),
                createdAt: 1760000001000,
              ),
            );
        await db
            .into(db.syncCursors)
            .insert(
              SyncCursorsCompanion.insert(
                collection: 'categories',
                updatedAt: const Value(1760000050000),
                docId: const Value('01J0000000000000000000CAT1'),
              ),
            );
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: SyncStateKeys.clockSkew,
                value: '1',
                updatedAt: 1760000050000,
              ),
            );

        var retryCalls = 0;
        var pullCalls = 0;
        final identity = DeviceIdentity(
          companyId: companyId,
          deviceId: deviceId,
          branchId: branchId,
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: 1760000000000,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              isDevFlavorProvider.overrideWithValue(true),
              initialDeviceIdentityProvider.overrideWithValue(identity),
              appDatabaseProvider.overrideWithValue(db),
              deadLetterCountSourceProvider.overrideWithValue(dlSource),
              syncInspectorControllerProvider.overrideWithValue(
                SyncInspectorController(
                  retryPush: () async {
                    retryCalls++;
                    return const PushRunSummary(
                      batchesSent: 1,
                      processedCount: 1,
                      syncedCount: 1,
                    );
                  },
                  pullNow: () async {
                    pullCalls++;
                    return const PullRunSummary(
                      collections: <PullCollectionSummary>[
                        PullCollectionSummary(
                          collection: 'categories',
                          appliedCount: 2,
                          tombstoneCount: 1,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const SyncInspectorScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sync_inspector_summary_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('sync_inspector_clock_skew_banner')),
          findsOneWidget,
        );
        expect(find.text('1 / 0'), findsOneWidget); // poison / failed
        expect(find.text('3'), findsOneWidget); // server dead-letter count

        // Tap Retry Push button.
        await tester.tap(find.byKey(const Key('sync_inspector_retry_button')));
        await tester.pumpAndSettle();
        expect(retryCalls, 1);
        expect(find.textContaining('تم تأكيد 1'), findsOneWidget);

        // Tap Pull Now button.
        await tester.tap(find.byKey(const Key('sync_inspector_pull_button')));
        await tester.pumpAndSettle();
        expect(pullCalls, 1);
        expect(find.textContaining('تم تطبيق 2 سجل'), findsOneWidget);

        final listScrollable = find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first;
        // Filter outbox rows to dead-letter ("موقوف") -> shows only seq #2.
        await tester.scrollUntilVisible(
          find.byKey(const Key('sync_inspector_outbox_filter')),
          120,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('موقوف (1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('موقوف (1)'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sync_outbox_row_2')), findsOneWidget);
        expect(find.byKey(const Key('sync_outbox_row_1')), findsNothing);

        // Scroll to cursors section -> verifies categories cursor row.
        await tester.scrollUntilVisible(
          find.byKey(const Key('sync_cursor_row_categories')),
          120,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('sync_cursor_row_categories')),
          findsOneWidget,
        );

        // Also test default SyncInspectorController provider wiring.
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            deadLetterCountSourceProvider.overrideWithValue(dlSource),
            initialDeviceIdentityProvider.overrideWithValue(null),
          ],
        );
        addTearDown(container.dispose);
        final controller = container.read(syncInspectorControllerProvider);
        expect(await controller.pullNow(), isNull);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
