import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/sync/branch_directory_client.dart';
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/inventory/data/stock_transfer_service.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_balance_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_screen.dart';
import 'package:tashil_erp/features/reports/data/daily_sales_report_service.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_screen.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_screen.dart';
import 'package:tashil_erp/features/reports/presentation/widgets/report_branch_filter_bar.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchA = '01J0000000BRANCHA000000001';
const String _branchB = '01J0000000BRANCHB000000002';
const String _deviceA1 = '01J0000000DEV1CEA000000001';
const String _deviceA2 = '01J0000000DEV1CEA000000002';
const String _deviceB1 = '01J0000000DEV1CEB000000003';
const String _memberId = '01J0000000MEMBER0000000001';
const String _unitId = '01J0000000VN1T000000000001';
const String _prodMilk = '01J0000000PR0DM1LK00000001';
const String _prodRice = '01J0000000PR0DR1CE00000002';
const int _baseTimeMs = 1765800000000;

/// Minimal in-memory cloud simulating `syncPush` + Projector (`stockLevels`
/// with per-device `lastSeqByDevice`) + `PullWorker` multi-branch queries so
/// multi-device same-branch sharing and cross-branch transfers can be tested
/// deterministically end-to-end (`TAS2-41`).
class _InMemoryMultiBranchCloud implements SyncPushTransport, SyncPullSource {
  final Map<String, Map<String, PullDocument>> _collections =
      <String, Map<String, PullDocument>>{};
  final Map<String, int> _stockQtyByLevelId = <String, int>{};
  final Map<String, Map<String, int>> _lastSeqByLevelId =
      <String, Map<String, int>>{};
  int _rev = 1;
  int _clockMs = _baseTimeMs;

  void seed(String collection, PullDocument doc) {
    _collections.putIfAbsent(
      collection,
      () => <String, PullDocument>{},
    )[doc.id] = doc;
  }

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    final results = <SyncPushItemResult>[];
    var lastAcked = 0;
    for (final env in request.items) {
      _clockMs += 1000;
      final payload = env.payload;
      final col = _collections.putIfAbsent(
        env.collection,
        () => <String, PullDocument>{},
      );
      if (col.containsKey(env.docId)) {
        results.add(
          SyncPushItemResult(
            seq: env.seq,
            status: SyncPushItemStatus.duplicate,
          ),
        );
        lastAcked = env.seq;
        continue;
      }

      col[env.docId] = PullDocument(
        id: env.docId,
        revision: 1,
        createdAtMs: _clockMs,
        updatedAtMs: _clockMs,
        data: <String, Object?>{
          ...payload,
          'payloadHash': env.hash,
          'deviceSeq': env.seq,
          'deviceTimeMs': env.deviceTime,
        },
      );

      // Project stock movements into server `stockLevels` matching
      // `registry.ts`.
      final lines = payload['lines'] as List<Object?>? ?? const <Object?>[];
      final deviceId = payload['deviceId'] as String? ?? '';
      if (env.collection == 'openingBalances') {
        final bid = payload['branchId']! as String;
        for (final raw in lines) {
          final m = raw! as Map<String, Object?>;
          _applyStockDelta(
            branchId: bid,
            productId: m['productId']! as String,
            deltaMilli: (m['quantityMilli']! as num).toInt(),
            deviceId: deviceId,
            deviceSeq: env.seq,
          );
        }
      } else if (env.collection == 'stockTransfers') {
        final fromBid = payload['fromBranchId']! as String;
        for (final raw in lines) {
          final m = raw! as Map<String, Object?>;
          _applyStockDelta(
            branchId: fromBid,
            productId: m['productId']! as String,
            deltaMilli: -(m['quantityMilli']! as num).toInt(),
            deviceId: deviceId,
            deviceSeq: env.seq,
          );
        }
      } else if (env.collection == 'transferReceipts') {
        final toBid = payload['toBranchId']! as String;
        for (final raw in lines) {
          final m = raw! as Map<String, Object?>;
          final qty = (m['quantityMilli']! as num).toInt();
          if (qty > 0) {
            _applyStockDelta(
              branchId: toBid,
              productId: m['productId']! as String,
              deltaMilli: qty,
              deviceId: deviceId,
              deviceSeq: env.seq,
            );
          }
        }
      }

      results.add(
        SyncPushItemResult(seq: env.seq, status: SyncPushItemStatus.created),
      );
      lastAcked = env.seq;
    }
    return SyncPushResponse(
      serverTimeMs: _clockMs,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: lastAcked,
      results: results,
    );
  }

  void _applyStockDelta({
    required String branchId,
    required String productId,
    required int deltaMilli,
    required String deviceId,
    required int deviceSeq,
  }) {
    final levelId = '${branchId}_$productId';
    final nextQty = (_stockQtyByLevelId[levelId] ?? 0) + deltaMilli;
    _stockQtyByLevelId[levelId] = nextQty;
    final seqMap = _lastSeqByLevelId.putIfAbsent(
      levelId,
      () => <String, int>{},
    );
    seqMap[deviceId] = deviceSeq;
    _rev++;
    _clockMs += 100;

    seed(
      'stockLevels',
      PullDocument(
        id: levelId,
        revision: _rev,
        createdAtMs: _baseTimeMs,
        updatedAtMs: _clockMs,
        data: <String, Object?>{
          'branchId': branchId,
          'productId': productId,
          'quantityMilli': nextQty,
          'lastSeqByDevice': Map<String, Object?>.from(seqMap),
        },
      ),
    );
  }

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      _collections['company']?[companyId];

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => _collections['branches']?[branchId];

  List<PullDocument> allBranchDocs() =>
      _collections['branches']?.values.toList(growable: false) ??
      const <PullDocument>[];

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    final all =
        _collections[spec.collection]?.values.toList() ?? <PullDocument>[];
    final filtered = all.where((doc) {
      if (doc.updatedAtMs < windowStartUpdatedAtMs) return false;
      if (spec.queryMode == PullQueryMode.branchScopedCollection) {
        return doc.data['branchId'] == branchId;
      }
      if (spec.queryMode == PullQueryMode.transferDualQuery) {
        return doc.data['fromBranchId'] == branchId ||
            doc.data['toBranchId'] == branchId;
      }
      return true;
    }).toList()..sort((a, b) => a.cursor.compareTo(b.cursor));

    final after = pageAfterCursor == null || pageAfterCursor.isInitial
        ? filtered
        : filtered
              .where((d) => d.cursor.compareTo(pageAfterCursor) > 0)
              .toList();
    final hasMore = after.length > pageSize;
    final pageDocs = hasMore ? after.sublist(0, pageSize) : after;
    return PullPage(
      documents: pageDocs,
      hasMore: hasMore,
      lastCursor: pageDocs.isEmpty ? pageAfterCursor : pageDocs.last.cursor,
    );
  }

  /// Formats the cloud's non-deleted branches in the exact payload shape
  /// returned by the `listCompanyBranches` Cloud Function callable.
  Map<String, Object?> listCompanyBranchesPayload() {
    final branches = allBranchDocs()
        .map(
          (doc) => <String, Object?>{
            'id': doc.id,
            'name': doc.data['name'],
            'code': doc.data['code'],
            'kind': doc.data['kind'],
            'isActive': doc.data['isActive'] ?? true,
            'revision': doc.revision,
            'createdAtMs': doc.createdAtMs,
            'updatedAtMs': doc.updatedAtMs,
          },
        )
        .toList(growable: false);
    return <String, Object?>{'branches': branches};
  }
}

void _seedCloudMasterData(_InMemoryMultiBranchCloud cloud) {
  cloud
    ..seed(
      'branches',
      const PullDocument(
        id: _branchA,
        revision: 1,
        createdAtMs: _baseTimeMs,
        updatedAtMs: _baseTimeMs,
        data: <String, Object?>{
          'name': 'الفرع الرئيسي',
          'code': 'MAIN',
          'kind': 'store',
          'isActive': true,
        },
      ),
    )
    ..seed(
      'branches',
      const PullDocument(
        id: _branchB,
        revision: 1,
        createdAtMs: _baseTimeMs,
        updatedAtMs: _baseTimeMs,
        data: <String, Object?>{
          'name': 'مخزن المعادي',
          'code': 'WH-01',
          'kind': 'warehouse',
          'isActive': true,
        },
      ),
    )
    ..seed(
      'units',
      const PullDocument(
        id: _unitId,
        revision: 1,
        createdAtMs: _baseTimeMs,
        updatedAtMs: _baseTimeMs,
        data: <String, Object?>{'name': 'قطعة', 'decimals': 0},
      ),
    )
    ..seed(
      'products',
      const PullDocument(
        id: _prodMilk,
        revision: 1,
        createdAtMs: _baseTimeMs,
        updatedAtMs: _baseTimeMs,
        data: <String, Object?>{
          'name': 'لبن جهينة 1 لتر',
          'baseUnitId': _unitId,
          'sellingPrice': 4500,
          'costPrice': 3800,
          'trackStock': true,
          'isActive': true,
        },
      ),
    )
    ..seed(
      'products',
      const PullDocument(
        id: _prodRice,
        revision: 1,
        createdAtMs: _baseTimeMs,
        updatedAtMs: _baseTimeMs,
        data: <String, Object?>{
          'name': 'أرز الضحى 1 كجم',
          'baseUnitId': _unitId,
          'sellingPrice': 3500,
          'costPrice': 2900,
          'trackStock': true,
          'isActive': true,
        },
      ),
    );
}

Future<void> _pullDevice(
  AppDatabase db,
  _InMemoryMultiBranchCloud cloud, {
  required String branchId,
  required String deviceId,
}) async {
  final worker = PullWorker(
    db,
    source: cloud,
    branchDirectoryClient: FirebaseCompanyBranchDirectoryClient(
      invokeCallable: (_) async => cloud.listCompanyBranchesPayload(),
    ),
  );
  final summary = await worker.pullAll(
    companyId: _companyId,
    branchId: branchId,
    deviceId: deviceId,
    enabledModules: const <String>{
      AppModule.core,
      AppModule.products,
      AppModule.inventory,
    },
    forceFullSnapshot: true,
  );
  expect(summary.hasErrors, isFalse);
}

class _StubServerSummaryFetcher implements ServerDailySummaryFetcher {
  const new();

  @override
  Future<ServerDailySummarySnapshot> fetchRange({
    required String companyId,
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) async => const ServerDailySummarySnapshot.unavailable();
}

void main() {
  group('Multi-branch stock isolation, multi-device sharing & transfers '
      '(TAS2-41)', () {
    test(
      'AC #1 & #2: Branch A & B have independent stock; Device A1 & A2 in '
      'Branch A share products & stock via sync without leaking into Branch B',
      () async {
        final dbA1 = AppDatabase(NativeDatabase.memory());
        final dbA2 = AppDatabase(NativeDatabase.memory());
        final dbB1 = AppDatabase(NativeDatabase.memory());
        addTearDown(dbA1.close);
        addTearDown(dbA2.close);
        addTearDown(dbB1.close);

        final cloud = _InMemoryMultiBranchCloud();
        _seedCloudMasterData(cloud);

        // Initial pull on all 3 devices.
        await _pullDevice(dbA1, cloud, branchId: _branchA, deviceId: _deviceA1);
        await _pullDevice(dbA2, cloud, branchId: _branchA, deviceId: _deviceA2);
        await _pullDevice(dbB1, cloud, branchId: _branchB, deviceId: _deviceB1);

        // Device A1 & A2 share the exact same product catalog.
        final prodsA1 = await dbA1.select(dbA1.products).get();
        final prodsA2 = await dbA2.select(dbA2.products).get();
        expect(
          prodsA1.map((p) => p.id).toSet(),
          equals({_prodMilk, _prodRice}),
        );
        expect(
          prodsA2.map((p) => p.id).toSet(),
          equals({_prodMilk, _prodRice}),
        );

        // Device A1 posts opening balance +50 milk on Branch A & syncs.
        await InventoryService(dbA1).commitOpeningBalance(
          branchId: _branchA,
          deviceId: _deviceA1,
          createdBy: _memberId,
          lines: const <OpeningBalanceLineInput>[
            OpeningBalanceLineInput(productId: _prodMilk, quantityMilli: 50000),
          ],
        );
        expect(
          await StockReader(dbA1)
              .available(branchId: _branchA, productId: _prodMilk),
          50000,
        );

        final pushA1 = await PushWorker(dbA1, transport: cloud).drain();
        expect(pushA1.syncedCount, 1);

        // Device A2 pulls -> sees the exact same 50,000 stock on Branch A!
        await _pullDevice(dbA2, cloud, branchId: _branchA, deviceId: _deviceA2);
        expect(
          await StockReader(dbA2)
              .available(branchId: _branchA, productId: _prodMilk),
          50000,
        );

        // Device A2 also adds +10 locally (unsynced) while Device A1 pulls
        // rebased snapshot -> A1 stays 50,000 without double counting; A2 is
        // 60,000 locally and after push+pull BOTH A1 and A2 show 60,000!
        await InventoryService(dbA2).commitOpeningBalance(
          branchId: _branchA,
          deviceId: _deviceA2,
          createdBy: _memberId,
          lines: const <OpeningBalanceLineInput>[
            OpeningBalanceLineInput(productId: _prodMilk, quantityMilli: 10000),
          ],
        );
        expect(
          await StockReader(dbA2)
              .available(branchId: _branchA, productId: _prodMilk),
          60000,
        );
        await PushWorker(dbA2, transport: cloud).drain();
        await _pullDevice(dbA1, cloud, branchId: _branchA, deviceId: _deviceA1);
        await _pullDevice(dbA2, cloud, branchId: _branchA, deviceId: _deviceA2);

        expect(
          await StockReader(dbA1)
              .available(branchId: _branchA, productId: _prodMilk),
          60000,
        );
        expect(
          await StockReader(dbA2)
              .available(branchId: _branchA, productId: _prodMilk),
          60000,
        );

        // Branch B remains completely isolated (0 stock).
        await _pullDevice(dbB1, cloud, branchId: _branchB, deviceId: _deviceB1);
        expect(
          await StockReader(dbB1)
              .available(branchId: _branchB, productId: _prodMilk),
          0,
        );
      },
    );

    test(
      'AC #3: Inter-branch transfer emits TRANSFER_OUT on source branch and '
      'TRANSFER_IN on destination branch after receipt (full & short receipt)',
      () async {
        final dbA1 = AppDatabase(NativeDatabase.memory());
        final dbB1 = AppDatabase(NativeDatabase.memory());
        addTearDown(dbA1.close);
        addTearDown(dbB1.close);

        final cloud = _InMemoryMultiBranchCloud();
        _seedCloudMasterData(cloud);
        await _pullDevice(dbA1, cloud, branchId: _branchA, deviceId: _deviceA1);
        await _pullDevice(dbB1, cloud, branchId: _branchB, deviceId: _deviceB1);

        // Seed opening stock on Branch A: 40 milk, 15 rice.
        await InventoryService(dbA1).commitOpeningBalance(
          branchId: _branchA,
          deviceId: _deviceA1,
          createdBy: _memberId,
          lines: const <OpeningBalanceLineInput>[
            OpeningBalanceLineInput(productId: _prodMilk, quantityMilli: 40000),
            OpeningBalanceLineInput(productId: _prodRice, quantityMilli: 15000),
          ],
        );
        await PushWorker(dbA1, transport: cloud).drain();

        // 1. Send transfer from Branch A -> Branch B (20 milk, 5 rice).
        final transferSvcA = StockTransferService(dbA1);
        final sent = await transferSvcA.sendTransfer(
          fromBranchId: _branchA,
          toBranchId: _branchB,
          deviceId: _deviceA1,
          createdBy: _memberId,
          invoicePrefix: 'D1',
          notes: 'تحويل لمخزن المعادي',
          lines: const <StockTransferLineInput>[
            StockTransferLineInput(productId: _prodMilk, quantityMilli: 20000),
            StockTransferLineInput(productId: _prodRice, quantityMilli: 5000),
          ],
        );
        expect(sent.totalSentMilli, 25000);
        expect(sent.totalCostPiastres, 20 * 3800 + 5 * 2900);

        // Source branch stock decremented immediately via TRANSFER_OUT; outbox
        // hash chain valid.
        expect(
          await StockReader(dbA1)
              .available(branchId: _branchA, productId: _prodMilk),
          20000,
        );
        expect(
          await StockReader(dbA1)
              .available(branchId: _branchA, productId: _prodRice),
          10000,
        );
        expect((await OutboxWriter(dbA1).verifyHashChain()).isValid, isTrue);

        // Push transfer to cloud; while in transit Branch B still has 0 stock!
        await PushWorker(dbA1, transport: cloud).drain();
        await _pullDevice(dbB1, cloud, branchId: _branchB, deviceId: _deviceB1);
        expect(
          await StockReader(dbB1)
              .available(branchId: _branchB, productId: _prodMilk),
          0,
        );

        final transferSvcB = StockTransferService(dbB1);
        final incomingBefore = await transferSvcB.listTransfersForBranch(
          _branchB,
        );
        expect(incomingBefore, hasLength(1));
        expect(incomingBefore.single.id, sent.transferId);
        expect(incomingBefore.single.status, StockTransferStatus.inTransit);
        expect(incomingBefore.single.fromBranchName, 'الفرع الرئيسي');
        expect(incomingBefore.single.toBranchName, 'مخزن المعادي');

        // Reject over-receipt (> sent) and wrong branch receipt.
        await expectLater(
          transferSvcB.receiveTransfer(
            transferId: sent.transferId,
            receivingBranchId: _branchB,
            deviceId: _deviceB1,
            createdBy: _memberId,
            receivedByProductId: const <String, int>{_prodMilk: 25000},
          ),
          throwsA(isA<StockTransferException>()),
        );
        await expectLater(
          transferSvcA.receiveTransfer(
            transferId: sent.transferId,
            receivingBranchId: _branchA,
            deviceId: _deviceA1,
            createdBy: _memberId,
          ),
          throwsA(isA<StockTransferException>()),
        );

        // 2. Confirm short receipt at Branch B: 18 milk received (2 short),
        //    0 rice received (5 short, zero movement emitted for rice!).
        final receipt = await transferSvcB.receiveTransfer(
          transferId: sent.transferId,
          receivingBranchId: _branchB,
          deviceId: _deviceB1,
          createdBy: _memberId,
          receivedByProductId: const <String, int>{
            _prodMilk: 18000,
            _prodRice: 0,
          },
          notes: 'كرتونتان تالفتان أثناء النقل',
        );
        expect(receipt.hasShortage, isTrue);
        expect(receipt.totalSentMilli, 25000);
        expect(receipt.totalReceivedMilli, 18000);
        expect(receipt.totalDiscrepancyMilli, 7000);

        // Destination branch stock incremented ONLY by received qty
        // (18 milk, 0 rice).
        expect(
          await StockReader(dbB1)
              .available(branchId: _branchB, productId: _prodMilk),
          18000,
        );
        expect(
          await StockReader(dbB1)
              .available(branchId: _branchB, productId: _prodRice),
          0,
        );

        // Duplicate receipt on destination is blocked.
        await expectLater(
          transferSvcB.receiveTransfer(
            transferId: sent.transferId,
            receivingBranchId: _branchB,
            deviceId: _deviceB1,
            createdBy: _memberId,
          ),
          throwsA(isA<StockTransferException>()),
        );

        // Sync receipt back -> Branch A now sees `receivedWithShortage` status!
        await PushWorker(dbB1, transport: cloud).drain();
        await _pullDevice(dbA1, cloud, branchId: _branchA, deviceId: _deviceA1);
        final outgoingAfter = await transferSvcA.listTransfersForBranch(
          _branchA,
        );
        expect(
          outgoingAfter.single.status,
          StockTransferStatus.receivedWithShortage,
        );
        expect(outgoingAfter.single.totalReceivedMilli, 18000);
        expect(outgoingAfter.single.totalDiscrepancyMilli, 7000);
      },
    );

    testWidgets(
      'StockTransfersScreen & ReportBranchFilterBar (SUNMI V3 360dp RTL): '
      'receive incoming transfer and filter stock & daily sales reports '
      'by branch',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase(NativeDatabase.memory());

        final cloud = _InMemoryMultiBranchCloud();
        _seedCloudMasterData(cloud);
        await _pullDevice(db, cloud, branchId: _branchB, deviceId: _deviceB1);

        // Seed distinct stock levels on Branch A vs Branch B + an incoming
        // transfer addressed to Branch B + distinct sales on Branch A vs B.
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchA,
                productId: _prodMilk,
                quantityMilli: const Value(10000),
                updatedAt: _baseTimeMs,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchB,
                productId: _prodMilk,
                quantityMilli: const Value(3000),
                updatedAt: _baseTimeMs,
              ),
            );

        // Seed one incoming transfer from Branch A -> Branch B.
        const transferId = '01J0000000TRNSFR0000000001';
        await db
            .into(db.stockTransfers)
            .insert(
              StockTransfersCompanion.insert(
                id: transferId,
                branchId: _branchA,
                deviceId: _deviceA1,
                deviceSeq: 1,
                deviceTime: _baseTimeMs,
                businessDay: '20261215',
                createdBy: _memberId,
                payloadHash: 'a' * 64,
                syncStatus: const Value('synced'),
                transferNo: 'TR-D1-000001',
                fromBranchId: _branchA,
                toBranchId: _branchB,
                linesJson: jsonEncode(<Map<String, Object?>>[
                  <String, Object?>{
                    'lineNo': 1,
                    'productId': _prodMilk,
                    'productName': 'لبن جهينة 1 لتر',
                    'quantityMilli': 6000,
                    'unitCost': 3800,
                  },
                ]),
                lineCount: 1,
                totalSentMilli: 6000,
                totalCostPiastres: const Value(22800),
              ),
            );

        // Seed distinct sales on Branch A (100 EGP) and Branch B (250 EGP).
        await db
            .into(db.sales)
            .insert(
              SalesCompanion.insert(
                id: '01J0000000SALEA00000000001',
                branchId: _branchA,
                deviceId: _deviceA1,
                deviceSeq: 1,
                deviceTime: _baseTimeMs,
                businessDay: '20261215',
                createdBy: _memberId,
                payloadHash: 'b' * 64,
                invoiceNo: 'D1-000001',
                customerName: 'عميل نقدي',
                subTotal: 10000,
                total: 10000,
                paidTotal: 10000,
                lineCount: 1,
                itemsJson: '[]',
                paymentsJson: jsonEncode(<Map<String, Object?>>[
                  <String, Object?>{'method': 'cash', 'amount': 10000},
                ]),
              ),
            );
        await db
            .into(db.sales)
            .insert(
              SalesCompanion.insert(
                id: '01J0000000SALEB00000000001',
                branchId: _branchB,
                deviceId: _deviceB1,
                deviceSeq: 1,
                deviceTime: _baseTimeMs,
                businessDay: '20261215',
                createdBy: _memberId,
                payloadHash: 'c' * 64,
                invoiceNo: 'D3-000001',
                customerName: 'عميل نقدي',
                subTotal: 25000,
                total: 25000,
                paidTotal: 25000,
                lineCount: 1,
                itemsJson: '[]',
                paymentsJson: jsonEncode(<Map<String, Object?>>[
                  <String, Object?>{'method': 'cash', 'amount': 25000},
                ]),
              ),
            );

        final identityB = DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceB1,
          branchId: _branchB,
          invoicePrefix: 'D3',
          label: 'مخزن المعادي 1',
          activatedAtMs: _baseTimeMs,
        );

        final overrides = [
          appDatabaseProvider.overrideWithValue(db),
          isOnlineProvider.overrideWithValue(false),
          initialDeviceIdentityProvider.overrideWithValue(identityB),
          activeMemberIdProvider.overrideWithValue(_memberId),
          canViewInventoryProvider.overrideWithValue(true),
          canManageTransfersProvider.overrideWithValue(true),
          canViewStockReportProvider.overrideWithValue(true),
          canViewStockCostProvider.overrideWithValue(true),
          canViewSalesReportsProvider.overrideWithValue(true),
          canViewProfitReportsProvider.overrideWithValue(true),
          serverDailySummaryFetcherProvider.overrideWithValue(
            const _StubServerSummaryFetcher(),
          ),
          activeInventoryBranchIdProvider.overrideWithValue(_branchB),
          activeStockReportBranchIdProvider.overrideWithValue(_branchB),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 15, 10)),
        ];

        // 1. Open StockBalanceScreen -> tap transfers -> confirm receipt.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('transfers_scope'),
            overrides: overrides,
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockBalanceScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('stock_balance_transfers_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(StockTransfersScreen), findsOneWidget);
        expect(find.textContaining('TR-D1-000001'), findsOneWidget);
        expect(find.text('في الطريق'), findsOneWidget);

        // Tap "استلام" -> confirm full receipt of 6 units.
        await tester.tap(
          find.byKey(const Key('transfer_receive_btn_$transferId')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('transfer_receive_confirm_btn')));
        await tester.pumpAndSettle();

        expect(find.text('تم الاستلام'), findsOneWidget);
        expect(
          await StockReader(db)
              .available(branchId: _branchB, productId: _prodMilk),
          9000, // 3000 initial + 6000 TRANSFER_IN!
        );

        // 2. AC #4: StockReportScreen shows ReportBranchFilterBar and switches
        //    from Branch B (9 units) to Branch A (10 units).
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('stock_report_scope'),
            overrides: overrides,
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockReportScreen(asOfMsOverride: _baseTimeMs),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const Key('report_branch_filter_bar')),
          findsOneWidget,
        );
        // Branch B holds 9 units × 38.00 EGP cost = 342.00 EGP.
        expect(find.textContaining('342.00'), findsWidgets);

        await tester.tap(find.byKey(const Key('report_branch_chip_$_branchA')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        // Branch A holds 10 units × 38.00 EGP cost = 380.00 EGP.
        expect(find.textContaining('380.00'), findsWidgets);

        // 3. AC #4: DailySalesReportScreen shows ReportBranchFilterBar and
        //    switches sales totals from Branch B (250.00) to Branch A (100.00).
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('daily_sales_report_scope'),
            overrides: overrides,
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: DailySalesReportScreen(
                branchIdOverride: _branchB,
                now: () => DateTime.utc(2026, 12, 15, 10),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const Key('report_branch_filter_bar')),
          findsOneWidget,
        );
        expect(find.textContaining('250.00'), findsWidgets);

        await tester.tap(find.byKey(const Key('report_branch_chip_$_branchA')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.textContaining('100.00'), findsWidgets);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        await db.close();
      },
    );

    test('Finding 1: PullWorker wires listCompanyBranches with throttling & '
        'offline fail-soft', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final cloud = _InMemoryMultiBranchCloud();
      _seedCloudMasterData(cloud);

      var currentNow = DateTime.utc(2026, 12, 15, 10);
      var callableCalls = 0;
      var shouldFailOffline = false;

      final directoryClient = FirebaseCompanyBranchDirectoryClient(
        invokeCallable: (_) async {
          callableCalls++;
          if (shouldFailOffline) {
            throw Exception('unavailable: offline');
          }
          return cloud.listCompanyBranchesPayload();
        },
      );

      final worker = PullWorker(
        db,
        source: cloud,
        branchDirectoryClient: directoryClient,
        now: () => currentNow,
      );

      // First pull fetches own branch via Firestore + sibling directory via
      // `listCompanyBranches` callable (no direct helper call).
      final first = await worker.pullAll(
        companyId: _companyId,
        branchId: _branchA,
        deviceId: _deviceA1,
        enabledModules: const <String>{
          AppModule.core,
          AppModule.products,
          AppModule.inventory,
        },
      );
      expect(first.hasErrors, isFalse);
      expect(callableCalls, 1);

      final destinations = await StockTransferService(db)
          .listTransferDestinations(_branchA);
      expect(destinations.map((b) => b.id), equals(<String>[_branchB]));

      // Second incremental pull 5 minutes later is throttled (no callable).
      currentNow = currentNow.add(const Duration(minutes: 5));
      await worker.pullAll(
        companyId: _companyId,
        branchId: _branchA,
        deviceId: _deviceA1,
        enabledModules: const <String>{
          AppModule.core,
          AppModule.products,
          AppModule.inventory,
        },
      );
      expect(callableCalls, 1);

      // After 20 minutes while offline, callable fails softly without breaking
      // the pull cycle.
      currentNow = currentNow.add(const Duration(minutes: 20));
      shouldFailOffline = true;
      final offlinePull = await worker.pullAll(
        companyId: _companyId,
        branchId: _branchA,
        deviceId: _deviceA1,
        enabledModules: const <String>{
          AppModule.core,
          AppModule.products,
          AppModule.inventory,
        },
      );
      expect(offlinePull.hasErrors, isFalse);
      expect(callableCalls, 2);
    });

    testWidgets(
      'Finding 1 & 3 UI: StockTransfersScreen fetches sibling branches via '
      'callable on open & refresh, and surfaces duplicate-receipt rejections',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase(NativeDatabase.memory());
        final cloud = _InMemoryMultiBranchCloud();
        _seedCloudMasterData(cloud);

        // Device starts with ONLY its own branch (simulating real Firestore
        // singleBranchDoc pull before `listCompanyBranches` runs).
        await db
            .into(db.branches)
            .insert(
              BranchesCompanion.insert(
                id: _branchA,
                name: 'الفرع الرئيسي',
                code: 'MAIN',
                kind: const Value('store'),
                isActive: const Value(true),
                revision: 1,
                createdAt: _baseTimeMs,
                updatedAt: _baseTimeMs,
              ),
            );

        // Seed a server-rejected duplicate receipt outbox entry to verify the
        // banner surfaces `transfer_already_received` to the operator.
        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                seq: const Value(99),
                docType: 'transfer_receipt',
                collection: 'transferReceipts',
                docId: '01J0000000RCVDUPL000000001',
                payloadJson: '{}',
                payloadHash: 'd' * 64,
                prevHash: '0' * 64,
                status: const Value('poison'),
                lastError: const Value('transfer_already_received'),
                createdAt: _baseTimeMs,
              ),
            );

        var callableCalls = 0;
        final fakeDirectoryClient = FirebaseCompanyBranchDirectoryClient(
          invokeCallable: (_) async {
            callableCalls++;
            return cloud.listCompanyBranchesPayload();
          },
        );

        final identityA = DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceA1,
          branchId: _branchA,
          invoicePrefix: 'D1',
          label: 'جهاز الفرع 1',
          activatedAtMs: _baseTimeMs,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              syncPullSourceProvider.overrideWithValue(cloud),
              companyBranchDirectoryClientProvider.overrideWithValue(
                fakeDirectoryClient,
              ),
              initialDeviceIdentityProvider.overrideWithValue(identityA),
              activeMemberIdProvider.overrideWithValue(_memberId),
              canManageTransfersProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(_branchA),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockTransfersScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Opening the screen invoked `listCompanyBranches` and loaded Branch B,
        // so the "no destinations" notice is gone!
        expect(callableCalls, 1);
        expect(
          find.byKey(const Key('stock_transfers_no_destinations')),
          findsNothing,
        );

        // Duplicate-receipt server rejection banner is visible.
        expect(
          find.byKey(const Key('stock_transfers_sync_error_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('جهاز آخر'), findsOneWidget);

        // Tapping the refresh button forces another directory refresh.
        await tester.tap(find.byKey(const Key('stock_transfers_refresh_btn')));
        await tester.pumpAndSettle();
        expect(callableCalls, 2);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        await db.close();
      },
    );

    testWidgets(
      'Finding 2: ReportBranchFilterBar hides unsynced sibling branches and '
      'shows an explicit notice if an unsynced branch is selected',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final cloud = _InMemoryMultiBranchCloud();
        _seedCloudMasterData(cloud);
        await _pullDevice(db, cloud, branchId: _branchA, deviceId: _deviceA1);

        // Only Branch A has local stock data; Branch B is in `branches` from
        // `listCompanyBranches` but has zero local report data.
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchA,
                productId: _prodMilk,
                quantityMilli: const Value(5000),
                updatedAt: _baseTimeMs,
              ),
            );

        final identityA = DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceA1,
          branchId: _branchA,
          invoicePrefix: 'D1',
          label: 'جهاز الفرع 1',
          activatedAtMs: _baseTimeMs,
        );

        // When viewing Branch A (only 1 synced branch), bar hides completely so
        // unsynced Branch B is never offered with misleading 0.00 totals.
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              initialDeviceIdentityProvider.overrideWithValue(identityA),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: Scaffold(
                body: ReportBranchFilterBar(
                  selectedBranchId: _branchA,
                  onBranchSelected: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('report_branch_filter_bar')), findsNothing);
        expect(
          find.byKey(const Key('report_branch_chip_$_branchB')),
          findsNothing,
        );

        // If unsynced Branch B is selected explicitly, show the clear notice.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('unsynced_selected_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              initialDeviceIdentityProvider.overrideWithValue(identityA),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: Scaffold(
                body: ReportBranchFilterBar(
                  selectedBranchId: _branchB,
                  onBranchSelected: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('report_branch_unavailable_notice')),
          findsOneWidget,
        );
        expect(
          find.textContaining('بيانات هذا الفرع غير متاحة على هذا الجهاز'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        await db.close();
      },
    );

    test(
      'Findings 3, 5 & 6: prevents duplicate local receipts atomically (with '
      'UNIQUE index & peer reconciliation), rejects trackStock=false, and '
      'avoids TR-TR- prefix duplication',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final cloud = _InMemoryMultiBranchCloud();
        _seedCloudMasterData(cloud);
        const nonTrackedProdId = '01J0000000SERV1CE000000003';
        cloud.seed(
          'products',
          const PullDocument(
            id: nonTrackedProdId,
            revision: 1,
            createdAtMs: _baseTimeMs,
            updatedAtMs: _baseTimeMs,
            data: <String, Object?>{
              'name': 'خدمة توصيل',
              'baseUnitId': _unitId,
              'sellingPrice': 2000,
              'costPrice': 0,
              'trackStock': false,
              'isActive': true,
            },
          ),
        );
        await _pullDevice(db, cloud, branchId: _branchA, deviceId: _deviceA1);

        final service = StockTransferService(
          db,
          now: () => DateTime.utc(2026, 12, 15, 11),
        );

        // Finding 5: non-stock-tracked product throws StockTransferException
        // instead of being silently dropped.
        await expectLater(
          () => service.sendTransfer(
            fromBranchId: _branchA,
            toBranchId: _branchB,
            deviceId: _deviceA1,
            createdBy: _memberId,
            lines: const <StockTransferLineInput>[
              StockTransferLineInput(
                productId: nonTrackedProdId,
                quantityMilli: 1000,
              ),
            ],
          ),
          throwsA(
            isA<StockTransferException>().having(
              (e) => e.messageAr,
              'messageAr',
              contains('خدمة توصيل'),
            ),
          ),
        );

        // Finding 6: default prefix 'TR' produces 'TR-000001' (never 'TR-TR-'),
        // while custom prefix 'A1' produces 'TR-A1-000002'.
        final trDefault = await service.sendTransfer(
          fromBranchId: _branchA,
          toBranchId: _branchB,
          deviceId: _deviceA1,
          createdBy: _memberId,
          lines: const <StockTransferLineInput>[
            StockTransferLineInput(productId: _prodMilk, quantityMilli: 2000),
          ],
        );
        expect(trDefault.transferNo, 'TR-000001');

        final trCustom = await service.sendTransfer(
          fromBranchId: _branchA,
          toBranchId: _branchB,
          deviceId: _deviceA1,
          createdBy: _memberId,
          invoicePrefix: 'A1',
          lines: const <StockTransferLineInput>[
            StockTransferLineInput(productId: _prodMilk, quantityMilli: 3000),
          ],
        );
        expect(trCustom.transferNo, 'TR-A1-000002');

        // Finding 3a: Concurrent double-receive on the same transfer succeeds
        // once and rejects the second atomically without inflating stock.
        final results = await Future.wait<Object>(<Future<Object>>[
          service
              .receiveTransfer(
                transferId: trDefault.transferId,
                receivingBranchId: _branchB,
                deviceId: _deviceB1,
                createdBy: _memberId,
              )
              .then<Object>((v) => v)
              .catchError((Object e) => e),
          service
              .receiveTransfer(
                transferId: trDefault.transferId,
                receivingBranchId: _branchB,
                deviceId: _deviceB1,
                createdBy: _memberId,
              )
              .then<Object>((v) => v)
              .catchError((Object e) => e),
        ]);
        expect(results.whereType<CommittedTransferReceipt>().length, 1);
        expect(results.whereType<StockTransferException>().length, 1);

        final receiptRows = await (db.select(
          db.transferReceipts,
        )..where((r) => r.transferId.equals(trDefault.transferId))).get();
        expect(receiptRows.length, 1);
        expect(
          await StockReader(db)
              .available(branchId: _branchB, productId: _prodMilk),
          2000, // strictly once, not 4000!
        );

        // Finding 3b: Raw duplicate insert hits SQLite UNIQUE index directly.
        await expectLater(
          () => db
              .into(db.transferReceipts)
              .insert(
                TransferReceiptsCompanion.insert(
                  id: '01J0000000RAWDUPL000000001',
                  branchId: _branchB,
                  deviceId: _deviceB1,
                  deviceSeq: 999,
                  deviceTime: _baseTimeMs,
                  businessDay: '20261215',
                  createdBy: _memberId,
                  payloadHash: 'e' * 64,
                  transferId: trDefault.transferId,
                  fromBranchId: _branchA,
                  toBranchId: _branchB,
                  linesJson: '[]',
                  lineCount: 1,
                  totalSentMilli: 2000,
                  totalReceivedMilli: 2000,
                ),
              ),
          throwsA(anything),
        );

        // Finding 3c: PushWorker mirrors `poison` onto `transfer_receipts`
        // when the server rejects a duplicate receipt, and PullWorker cleanly
        // replaces the local poison receipt + its unprojected movements when
        // the peer's winning receipt is pulled.
        final winningReceipt = results
            .whereType<CommittedTransferReceipt>()
            .first;
        final poisonWorker = PushWorker(
          db,
          transport: _ConflictReceiptTransport(
            conflictSeq: winningReceipt.deviceSeq,
          ),
        );
        final pushRes = await poisonWorker.drain();
        expect(pushRes.poisonCount, 1);

        final mirrored = await (db.select(
          db.transferReceipts,
        )..where((r) => r.id.equals(winningReceipt.receiptId))).getSingle();
        expect(mirrored.syncStatus, 'poison');

        final failures = await service.listTransferSyncFailures();
        expect(failures.any((f) => f.isDuplicateReceipt), isTrue);

        // Peer's winning receipt arrives on pull -> reconciles cleanly without
        // UNIQUE crash and strips our rejected receipt's local movements.
        const peerReceiptId = '01J0000000PEERRCV000000001';
        cloud.seed(
          'transferReceipts',
          PullDocument(
            id: peerReceiptId,
            revision: 1,
            createdAtMs: _baseTimeMs + 5000,
            updatedAtMs: _baseTimeMs + 5000,
            data: <String, Object?>{
              'id': peerReceiptId,
              'transferId': trDefault.transferId,
              'branchId': _branchB,
              'fromBranchId': _branchA,
              'toBranchId': _branchB,
              'deviceId': '01J0000000DEV1CEB000000004',
              'deviceSeq': 1,
              'deviceTime': _baseTimeMs + 5000,
              'businessDay': '20261215',
              'createdBy': _memberId,
              'payloadHash': 'f' * 64,
              'lines': <Map<String, Object?>>[
                <String, Object?>{
                  'lineNo': 1,
                  'productId': _prodMilk,
                  'productName': 'لبن جهينة 1 لتر',
                  'sentQuantityMilli': 2000,
                  'quantityMilli': 2000,
                  'discrepancyMilli': 0,
                  'unitCost': 3800,
                },
              ],
              'lineCount': 1,
              'totalSentMilli': 2000,
              'totalReceivedMilli': 2000,
              'totalDiscrepancyMilli': 0,
            },
          ),
        );
        await _pullDevice(db, cloud, branchId: _branchB, deviceId: _deviceB1);

        final reconciled = await (db.select(
          db.transferReceipts,
        )..where((r) => r.transferId.equals(trDefault.transferId))).get();
        expect(reconciled.length, 1);
        expect(reconciled.single.id, peerReceiptId);
        expect(reconciled.single.syncStatus, 'synced');

        final orphanMovements = await (db.select(
          db.localStockMovements,
        )..where((m) => m.sourceId.equals(winningReceipt.receiptId))).get();
        expect(orphanMovements, isEmpty);
      },
    );
  });
}

class _ConflictReceiptTransport implements SyncPushTransport {
  const new({required this.conflictSeq});

  final int conflictSeq;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    return SyncPushResponse(
      serverTimeMs: _baseTimeMs + 1000,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: request.items.isEmpty ? 0 : request.items.last.seq,
      results: request.items
          .map(
            (item) => item.seq == conflictSeq
                ? SyncPushItemResult(
                    seq: item.seq,
                    status: SyncPushItemStatus.conflict,
                    reason: 'transfer_already_received',
                  )
                : SyncPushItemResult(
                    seq: item.seq,
                    status: SyncPushItemStatus.created,
                  ),
          )
          .toList(growable: false),
    );
  }
}
