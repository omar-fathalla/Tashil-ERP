import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/features/receiving/data/purchase_service.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_provider.dart';

const _nowMs = 1765792800000;
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _memberId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _supplierId = '01J0000000SVPP11ER00000001';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';
const _prodService = '01J0000000PR0DVCT000000002';
const _cartonUnitId = '01J0000000PR0DVN1T00000001';

Future<void> _seedCatalog(AppDatabase db) async {
  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitPiece,
          name: 'قطعة',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.suppliers)
      .insert(
        SuppliersCompanion.insert(
          id: _supplierId,
          name: 'شركة الألبان المتحدة',
          phone: '01001234567',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodMilk,
          name: 'لبن جهينة 1 لتر',
          baseUnitId: _unitPiece,
          sellingPrice: 4500,
          costPrice: const Value(1000),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.productUnits)
      .insert(
        ProductUnitsCompanion.insert(
          id: _cartonUnitId,
          productId: _prodMilk,
          name: 'كرتونة 12',
          factorMilli: 12000,
          isDefaultPurchase: const Value(true),
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodService,
          name: 'خدمة توصيل',
          baseUnitId: _unitPiece,
          sellingPrice: 2000,
          trackStock: const Value(false),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
}

class _FakePushTransport implements SyncPushTransport {
  new(this._handler);

  final SyncPushResponse Function(SyncPushRequest req) _handler;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    return _handler(request);
  }
}

class _SessionNotifier extends MemberSessionNotifier {
  new(this._member);

  final Member _member;

  @override
  MemberSessionState build() => MemberSessionState(activeMember: _member);
}

void main() {
  group('Purchase math & weighted average cost vectors (TAS2-18)', () {
    test(
      'carton conversion & weighted average cost match hand calculations',
      () {
        // Carton of 12 (`factorMilli = 12000`):
        expect(
          computeBaseQuantityMilli(quantityMilli: 1000, unitFactorMilli: 12000),
          12000,
        );
        expect(
          computeBaseQuantityMilli(quantityMilli: 2500, unitFactorMilli: 12000),
          30000,
        );
        // 120.00 EGP/carton -> 10.00 EGP/piece
        expect(
          computeBaseUnitCost(purchaseUnitCost: 12000, unitFactorMilli: 12000),
          1000,
        );
        // 100.02 EGP/carton -> 833.5 -> 834 piastres (half away from zero)
        expect(
          computeBaseUnitCost(purchaseUnitCost: 10002, unitFactorMilli: 12000),
          834,
        );

        // Weighted average cost (`core-schema §5.3`):
        // oldQty == 0 -> inCost
        expect(
          computeWeightedAverageCost(
            oldQtyMilli: 0,
            oldCostPiastres: 1000,
            inQtyMilli: 12000,
            inCostPiastres: 1500,
          ),
          1500,
        );
        // oldQty < 0 (negative/oversold) -> inCost
        expect(
          computeWeightedAverageCost(
            oldQtyMilli: -4000,
            oldCostPiastres: 900,
            inQtyMilli: 12000,
            inCostPiastres: 1500,
          ),
          1500,
        );
        // 10 @ 10.00 + 20 @ 13.00 = 12.00
        expect(
          computeWeightedAverageCost(
            oldQtyMilli: 10000,
            oldCostPiastres: 1000,
            inQtyMilli: 20000,
            inCostPiastres: 1300,
          ),
          1200,
        );
        // Half away from zero tie: 1 @ 100 + 1 @ 101 -> 101
        expect(
          computeWeightedAverageCost(
            oldQtyMilli: 1000,
            oldCostPiastres: 100,
            inQtyMilli: 1000,
            inCostPiastres: 101,
          ),
          101,
        );
        // Bonus/0-cost purchase lowers average: 10 @ 1000 + 10 @ 0 -> 500
        expect(
          computeWeightedAverageCost(
            oldQtyMilli: 10000,
            oldCostPiastres: 1000,
            inQtyMilli: 10000,
            inCostPiastres: 0,
          ),
          500,
        );
      },
    );
  });

  group('PurchaseService atomic commit, carton 12x & drafts (TAS2-18)', () {
    test(
      'commits carton purchase atomically (+12x base units), writes outbox, '
      'previews weighted average cost, and mirrors sync_status on ACK',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedCatalog(db);

        final service = PurchaseService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final stockReader = StockReader(db);

        // Existing branch snapshot: 12 base units @ 1000 piastres.
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: _prodMilk,
                quantityMilli: const Value(12000),
                appliedSeq: const Value(0),
                revision: const Value(1),
                updatedAt: _nowMs,
              ),
            );

        // Preview weighted average cost for buying 1 carton (12 units) @ 192.00
        // EGP/carton (1600/unit): (12*1000 + 12*1600) / 24 = 1300!
        final previewCost = await service.previewWeightedAverageCost(
          branchId: _branchId,
          productId: _prodMilk,
          inQuantityMilli: 1000,
          purchaseUnitCost: 19200,
          unitFactorMilli: 12000,
        );
        expect(previewCost, 1300);

        // Commit purchase: 2 cartons of milk (24 base units!) + 1 non-tracked
        // service line (must NOT produce stock movement).
        final committed = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierId: _supplierId,
          supplierInvoiceNo: 'SUP-2026-88',
          paymentMethod: PurchasePaymentMethod.credit,
          invoicePrefix: 'PUR-D1',
          notes: 'تسليم الصباح',
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: _prodMilk,
              productUnitId: _cartonUnitId,
              quantityMilli: 2000,
              purchaseUnitCost: 19200,
            ),
            PurchaseLineInput(
              productId: _prodService,
              quantityMilli: 1000,
              purchaseUnitCost: 2000,
            ),
          ],
        );

        expect(committed.purchaseNo, 'PUR-D1-00001');
        expect(committed.supplierId, _supplierId);
        expect(committed.supplierName, 'شركة الألبان المتحدة');
        expect(committed.paymentMethod, PurchasePaymentMethod.credit);
        expect(committed.subTotal, 40400);
        expect(committed.total, 40400);
        expect(committed.lines, hasLength(2));
        expect(committed.lines[0].unitFactorMilli, 12000);
        expect(committed.lines[0].quantityMilli, 2000);
        expect(committed.lines[0].baseQuantityMilli, 24000);
        expect(committed.lines[0].purchaseUnitCost, 19200);
        expect(committed.lines[0].unitCost, 1600);

        // StockReader reflects snapshot (12) + 2 cartons (24) = 36 base units!
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: _prodMilk,
          ),
          36000,
        );

        // Non-tracked service produced ZERO local_stock_movements!
        final movements = await db.select(db.localStockMovements).get();
        expect(movements, hasLength(1));
        expect(movements.single.productId, _prodMilk);
        expect(movements.single.quantityMilli, 24000);
        expect(movements.single.sourceType, 'PURCHASE');
        expect(movements.single.sourceId, committed.id);
        expect(movements.single.createdBy, _memberId);

        // Single outbox row with valid hash chain!
        final chain = await OutboxWriter(db).verifyHashChain();
        expect(chain.isValid, isTrue, reason: chain.failureReason);
        final outbox = await db.select(db.syncOutbox).getSingle();
        expect(outbox.collection, 'purchases');
        expect(outbox.docType, 'purchase');
        expect(outbox.docId, committed.id);

        // PushWorker ACK mirrors `sync_status = 'synced'` onto `purchases`!
        final worker = PushWorker(
          db,
          transport: _FakePushTransport(
            (req) => SyncPushResponse(
              serverTimeMs: _nowMs + 5000,
              clockOffsetMs: 0,
              clockSkew: false,
              deviceStatus: 'active',
              lastAckedSeq: req.items.last.seq,
              results: [
                SyncPushItemResult(
                  seq: req.items.single.seq,
                  status: SyncPushItemStatus.created,
                ),
              ],
            ),
          ),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 5000),
        );
        final pushRes = await worker.pushOnce();
        expect(pushRes.syncedCount, 1);

        final loaded = await service.getPurchaseById(committed.id);
        expect(loaded, isNotNull);
        expect(loaded!.syncStatus, 'synced');
      },
    );

    test(
      'drafts stay local (never touch outbox or stock) and are deleted on post',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedCatalog(db);

        final service = PurchaseService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );

        final draft = await service.saveDraft(
          branchId: _branchId,
          createdBy: _memberId,
          supplierName: 'مورد محلي حر',
          lines: const <PurchaseDraftLine>[
            PurchaseDraftLine(
              productId: _prodMilk,
              productName: 'لبن جهينة 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 5000,
              purchaseUnitCost: 1100,
            ),
          ],
        );

        expect(await db.select(db.syncOutbox).get(), isEmpty);
        expect(await db.select(db.localStockMovements).get(), isEmpty);
        expect(await service.listDrafts(branchId: _branchId), hasLength(1));

        final loaded = await service.loadDraft(draft.id);
        expect(loaded?.supplierName, 'مورد محلي حر');

        // Post draft -> creates purchase + deletes draft atomically!
        final posted = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierName: draft.supplierName,
          draftIdToDelete: draft.id,
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: _prodMilk,
              quantityMilli: 5000,
              purchaseUnitCost: 1100,
            ),
          ],
        );
        expect(posted.purchaseNo, 'PUR-00001');
        expect(posted.total, 5500);
        expect(await service.loadDraft(draft.id), isNull);

        // Standalone deleteDraft works too.
        final draft2 = await service.saveDraft(
          branchId: _branchId,
          createdBy: _memberId,
          supplierName: 'مسودة مؤقتة',
          lines: const <PurchaseDraftLine>[],
        );
        await service.deleteDraft(draft2.id);
        expect(await service.loadDraft(draft2.id), isNull);
      },
    );

    test(
      'enforces validation errors & VAT/discount rounding per core-schema §1.4',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedCatalog(db);

        final service = PurchaseService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );

        // Empty lines rejected
        await expectLater(
          service.commitPurchase(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            supplierName: 'مورد',
            lines: const <PurchaseLineInput>[],
          ),
          throwsA(isA<PurchaseException>()),
        );

        // Missing supplier name rejected
        await expectLater(
          service.commitPurchase(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            lines: const <PurchaseLineInput>[
              PurchaseLineInput(
                productId: _prodMilk,
                quantityMilli: 1000,
                purchaseUnitCost: 1000,
              ),
            ],
          ),
          throwsA(isA<PurchaseException>()),
        );

        // Exclusive 14% VAT + invoice discount allocates cleanly, total ==
        // sum(lines), and net base unitCost reflects the discount (967, not
        // gross 1000) while leaving out recoverable exclusive VAT.
        final previewDiscounted = await service.previewWeightedAverageCost(
          branchId: _branchId,
          productId: _prodMilk,
          inQuantityMilli: 3000,
          purchaseUnitCost: 1000,
          allocatedInvoiceDiscount: 100,
        );
        expect(previewDiscounted, 967);

        final taxed = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierName: 'مورد ضريبي',
          pricesIncludeVat: false,
          defaultVatRateBp: 1400,
          invoiceDiscount: 100,
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: _prodMilk,
              quantityMilli: 3000,
              purchaseUnitCost: 1000,
            ),
          ],
        );
        // Gross = 3000, discount = 100, net = 2900 -> unitCost = 967,
        // tax = round(2900 * 1400 / 10000) = 406, total = 3306.
        expect(taxed.purchaseNo, 'PUR-00001');
        expect(taxed.subTotal, 3000);
        expect(taxed.discount, 100);
        expect(taxed.tax, 406);
        expect(taxed.total, 3306);
        expect(taxed.lines.single.lineGross, 3000);
        expect(taxed.lines.single.lineDiscount, 100);
        expect(taxed.lines.single.lineNet, 2900);
        expect(taxed.lines.single.lineTax, 406);
        expect(taxed.lines.single.lineTotal, 3306);
        expect(taxed.lines.single.unitCost, 967);

        // Carton + line discount: 2 cartons (24 base units) @ 192.00 EGP -
        // 24.00 EGP discount = 360.00 EGP net -> 15.00 EGP/base unit (1500).
        final discountedCarton = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierName: 'مورد كرتونة بخصم',
          pricesIncludeVat: false,
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: _prodMilk,
              productUnitId: _cartonUnitId,
              quantityMilli: 2000,
              purchaseUnitCost: 19200,
              lineDiscount: 2400,
            ),
          ],
        );
        expect(discountedCarton.lines.single.lineNet, 36000);
        expect(discountedCarton.lines.single.baseQuantityMilli, 24000);
        expect(discountedCarton.lines.single.unitCost, 1500);
      },
    );

    test('resolves VAT rate fallback: line override -> product override -> '
        'company default -> 0', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedCatalog(db);

      // Seed company default VAT = 14% (1400 bp), exclusive prices.
      await db
          .into(db.company)
          .insert(
            CompanyCompanion.insert(
              id: '01J0000000C0MPANY000000001',
              code: 'COMP1',
              legalName: 'شركة تسهيل للتجارة',
              tradeName: 'تسهيل',
              pricesIncludeVat: const Value(false),
              defaultVatRateBp: const Value(1400),
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );

      // Seed a product with its own 5% VAT override (500 bp).
      const prodScheduleVat = '01J0000000PR0DVCT000000003';
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: prodScheduleVat,
              name: 'زيت طعام جدول 5%',
              baseUnitId: _unitPiece,
              sellingPrice: 5000,
              vatRateBp: const Value(500),
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );

      final service = PurchaseService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );

      final purchase = await service.commitPurchase(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        supplierName: 'مورد الضرائب',
        lines: const <PurchaseLineInput>[
          // 1) Product has null vatRateBp -> uses company default 1400 bp.
          PurchaseLineInput(
            productId: _prodMilk,
            quantityMilli: 1000,
            purchaseUnitCost: 1000,
          ),
          // 2) Product has 500 bp override -> beats company default 1400 bp.
          PurchaseLineInput(
            productId: prodScheduleVat,
            quantityMilli: 1000,
            purchaseUnitCost: 1000,
          ),
          // 3) Explicit line vatRateBp (0 bp) -> beats product & company.
          PurchaseLineInput(
            productId: prodScheduleVat,
            quantityMilli: 1000,
            purchaseUnitCost: 1000,
            vatRateBp: 0,
          ),
        ],
      );

      expect(purchase.lines[0].vatRateBp, 1400);
      expect(purchase.lines[0].lineTax, 140);
      expect(purchase.lines[1].vatRateBp, 500);
      expect(purchase.lines[1].lineTax, 50);
      expect(purchase.lines[2].vatRateBp, 0);
      expect(purchase.lines[2].lineTax, 0);
      expect(purchase.subTotal, 3000);
      expect(purchase.tax, 190);
      expect(purchase.total, 3190);
    });

    test(
      'receiving permission providers allow storekeeper and block cashier',
      () async {
        final roleRepo = InMemoryRoleRepository(<Role>[
          const Role(
            id: SystemRoleId.cashier,
            name: 'كاشير',
            permissions: <String>[AppPermission.posSell],
            maxDiscountBp: 500,
            isSystem: true,
            createdAtMs: _nowMs,
            updatedAtMs: _nowMs,
          ),
          const Role(
            id: SystemRoleId.storekeeper,
            name: 'أمين مخزن',
            permissions: <String>[
              AppPermission.receivingView,
              AppPermission.receivingCreate,
            ],
            maxDiscountBp: 0,
            isSystem: true,
            createdAtMs: _nowMs,
            updatedAtMs: _nowMs,
          ),
        ]);
        const cashier = Member(
          id: _cashierId,
          displayName: 'كاشير',
          roleId: SystemRoleId.cashier,
          branchIds: <String>[_branchId],
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        const storekeeper = Member(
          id: _memberId,
          displayName: 'أمين مخزن',
          roleId: SystemRoleId.storekeeper,
          branchIds: <String>[_branchId],
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        final memberRepo = InMemoryMemberRepository(<Member>[
          cashier,
          storekeeper,
        ]);

        final cCashier = ProviderContainer(
          overrides: [
            roleRepositoryProvider.overrideWithValue(roleRepo),
            memberRepositoryProvider.overrideWithValue(memberRepo),
            memberSessionProvider.overrideWith(() => _SessionNotifier(cashier)),
          ],
        );
        addTearDown(cCashier.dispose);
        await cCashier.read(activeMemberRoleProvider.future);
        expect(cCashier.read(canCreateReceivingProvider), isFalse);
        expect(cCashier.read(canViewReceivingProvider), isFalse);

        final cStorekeeper = ProviderContainer(
          overrides: [
            roleRepositoryProvider.overrideWithValue(roleRepo),
            memberRepositoryProvider.overrideWithValue(memberRepo),
            memberSessionProvider.overrideWith(
              () => _SessionNotifier(storekeeper),
            ),
          ],
        );
        addTearDown(cStorekeeper.dispose);
        await cStorekeeper.read(activeMemberRoleProvider.future);
        expect(cStorekeeper.read(canCreateReceivingProvider), isTrue);
        expect(cStorekeeper.read(canViewReceivingProvider), isTrue);
        expect(cStorekeeper.read(canVoidReceivingProvider), isFalse);
      },
    );

    test(
      'voids purchase via immutable purchaseVoids doc, reverses stock in one '
      'transaction, mirrors ACK, rejects second void, and enforces '
      'allowNegativeStock when partially sold (TAS2-20)',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedCatalog(db);

        // Seed a product with allowNegativeStock == false.
        const prodStrict = '01J0000000PR0DVCT000000004';
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: prodStrict,
                name: 'صنف بدون رصيد سالب',
                baseUnitId: _unitPiece,
                sellingPrice: 2000,
                costPrice: const Value(1000),
                allowNegativeStock: const Value(false),
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );

        final service = PurchaseService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final stockReader = StockReader(db);

        // 1) Commit carton purchase (1 carton = +12 base units of milk).
        final purchase = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierId: _supplierId,
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: _prodMilk,
              productUnitId: _cartonUnitId,
              quantityMilli: 1000,
              purchaseUnitCost: 14400,
            ),
          ],
        );
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: _prodMilk,
          ),
          12000,
        );

        // 2) Void the purchase -> creates immutable purchase_voids doc,
        //    reverses stock 12000 -> 0 via PURCHASE_RETURN, enqueues outbox,
        //    leaves original purchases row untouched, and marks isVoided=true.
        final voidDoc = await service.voidPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: purchase.id,
          reason: 'إلغاء فاتورة مكررة',
        );
        expect(voidDoc.purchaseId, purchase.id);
        expect(voidDoc.total, 14400);
        expect(voidDoc.negativeStockProductIds, isEmpty);
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: _prodMilk,
          ),
          0,
        );

        // Original purchase still exists in Drift and now reports isVoided.
        final reloaded = await service.getPurchaseById(purchase.id);
        expect(reloaded, isNotNull);
        expect(reloaded!.isVoided, isTrue);
        expect(reloaded.voidId, voidDoc.id);
        expect(reloaded.voidReason, 'إلغاء فاتورة مكررة');

        // Outbox has 2 valid hash-chained rows (purchases + purchaseVoids).
        final chain = await OutboxWriter(db).verifyHashChain();
        expect(chain.isValid, isTrue, reason: chain.failureReason);
        final outboxRows = await db.select(db.syncOutbox).get();
        expect(outboxRows, hasLength(2));
        expect(outboxRows[1].collection, 'purchaseVoids');
        expect(outboxRows[1].docType, 'purchase_void');

        // PushWorker ACK mirrors sync_status = 'synced' on purchase_voids.
        final worker = PushWorker(
          db,
          transport: _FakePushTransport(
            (req) => SyncPushResponse(
              serverTimeMs: _nowMs + 5000,
              clockOffsetMs: 0,
              clockSkew: false,
              deviceStatus: 'active',
              lastAckedSeq: req.items.last.seq,
              results: [
                for (final item in req.items)
                  SyncPushItemResult(
                    seq: item.seq,
                    status: SyncPushItemStatus.created,
                  ),
              ],
            ),
          ),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 5000),
        );
        await worker.pushOnce();
        expect(
          (await service.getPurchaseVoidById(voidDoc.id))?.syncStatus,
          'synced',
        );

        // 3) Second void of the SAME purchase is rejected!
        await expectLater(
          service.voidPurchase(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            purchaseId: purchase.id,
            reason: 'محاولة إلغاء ثانية',
          ),
          throwsA(isA<PurchaseException>()),
        );

        // 4) Partially sold stock with allowNegativeStock == false -> REJECTED!
        final strictPurchase = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierName: 'مورد',
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: prodStrict,
              quantityMilli: 5000,
              purchaseUnitCost: 1000,
            ),
          ],
        );
        // Simulate 2 units already sold (snapshot -2000 -> available 3000).
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: prodStrict,
                quantityMilli: const Value(-2000),
                appliedSeq: const Value(0),
                revision: const Value(1),
                updatedAt: _nowMs,
              ),
            );
        final strictPrecheck = await service.precheckVoidPurchase(
          branchId: _branchId,
          purchaseId: strictPurchase.id,
        );
        expect(strictPrecheck.canProceed, isFalse);
        expect(
          strictPrecheck.blockedProductNames,
          contains('صنف بدون رصيد سالب'),
        );
        await expectLater(
          service.voidPurchase(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            purchaseId: strictPurchase.id,
            reason: 'محاولة إلغاء بعد البيع',
          ),
          throwsA(isA<PurchaseException>()),
        );
        expect(await service.getVoidForPurchase(strictPurchase.id), isNull);

        // 5) Partially sold stock with allowNegativeStock == true -> ALLOWED
        //    and moves stock negative cleanly!
        final negPurchase = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierName: 'مورد',
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: _prodMilk,
              quantityMilli: 5000,
              purchaseUnitCost: 1000,
            ),
          ],
        );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: _prodMilk,
                quantityMilli: const Value(-2000),
                appliedSeq: const Value(0),
                revision: const Value(1),
                updatedAt: _nowMs,
              ),
            );
        final negPrecheck = await service.precheckVoidPurchase(
          branchId: _branchId,
          purchaseId: negPurchase.id,
        );
        expect(negPrecheck.canProceed, isTrue);
        expect(
          negPrecheck.negativeStockProductNames,
          contains('لبن جهينة 1 لتر'),
        );

        final negVoid = await service.voidPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: negPurchase.id,
          reason: 'إلغاء مع السماح بالسالب',
        );
        expect(negVoid.negativeStockProductIds, contains(_prodMilk));
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: _prodMilk,
          ),
          -2000,
        );
        // Moving weighted average cost on products stays unchanged on void by
        // design (`core-schema §5.3`).
        final prodAfterVoid = await (db.select(
          db.products,
        )..where((t) => t.id.equals(_prodMilk))).getSingle();
        expect(prodAfterVoid.costPrice, 1000);

        // 6) Missing/deleted product row is treated as NOT allowing negative
        //    stock (rejected atomically inside the same transaction with zero
        //    voids/outbox/movement side effects).
        const prodToRemove = '01J0000000PR0DVCT000000005';
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: prodToRemove,
                name: 'صنف سيُحذف محلياً',
                baseUnitId: _unitPiece,
                sellingPrice: 1500,
                costPrice: const Value(800),
                allowNegativeStock: const Value(true),
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        final orphanPurchase = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierName: 'مورد',
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: prodToRemove,
              quantityMilli: 4000,
              purchaseUnitCost: 800,
            ),
          ],
        );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: prodToRemove,
                quantityMilli: const Value(-1000),
                appliedSeq: const Value(0),
                revision: const Value(1),
                updatedAt: _nowMs,
              ),
            );
        await (db.delete(
          db.products,
        )..where((t) => t.id.equals(prodToRemove))).go();

        final outboxBefore = (await db.select(db.syncOutbox).get()).length;
        final movesBefore =
            (await db.select(db.localStockMovements).get()).length;
        final missingPrecheck = await service.precheckVoidPurchase(
          branchId: _branchId,
          purchaseId: orphanPurchase.id,
        );
        expect(missingPrecheck.canProceed, isFalse);
        expect(
          missingPrecheck.blockedProductNames,
          contains('صنف سيُحذف محلياً'),
        );

        await expectLater(
          service.voidPurchase(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            purchaseId: orphanPurchase.id,
            reason: 'محاولة إلغاء لصنف غير موجود',
          ),
          throwsA(isA<PurchaseException>()),
        );
        expect(await service.getVoidForPurchase(orphanPurchase.id), isNull);
        expect((await db.select(db.syncOutbox).get()).length, outboxBefore);
        expect(
          (await db.select(db.localStockMovements).get()).length,
          movesBefore,
        );
      },
    );

    test('commits partial supplier returns at original cost, enforces '
        'cumulative limits & stock rules, blocks void after return, and '
        'mirrors ACK (TAS2-43)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedCatalog(db);

      final service = PurchaseService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final stockReader = StockReader(db);

      // 1) Credit purchase: 2 cartons (24 base units) @ 120.00/carton
      //    (unitCost = 1000, exclusive 14% VAT -> net 24000, tax 3360,
      //    total 27360).
      final purchase = await service.commitPurchase(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        supplierId: _supplierId,
        supplierName: 'شركة الألبان',
        paymentMethod: PurchasePaymentMethod.credit,
        pricesIncludeVat: false,
        lines: const <PurchaseLineInput>[
          PurchaseLineInput(
            productId: _prodMilk,
            productUnitId: _cartonUnitId,
            quantityMilli: 2000,
            purchaseUnitCost: 12000,
            vatRateBp: 1400,
          ),
        ],
      );
      expect(purchase.total, 27360);
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodMilk),
        24000,
      );

      // 2) Partial return #1: 1 carton (12 base units) -> net 12000, tax 1680,
      //    total 13680, preserving original unitCost == 1000.
      final ret1 = await service.commitPurchaseReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        purchaseId: purchase.id,
        reason: 'عبوات تالفة',
        lines: const <PurchaseReturnLineInput>[
          PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
        ],
      );
      expect(ret1.returnNo, 'PRN-00002');
      expect(ret1.paymentMethod, PurchasePaymentMethod.credit);
      expect(ret1.supplierId, _supplierId);
      expect(ret1.subTotal, 12000);
      expect(ret1.tax, 1680);
      expect(ret1.total, 13680);
      expect(ret1.lines, hasLength(1));
      expect(ret1.lines.single.baseQuantityMilli, 12000);
      expect(ret1.lines.single.unitCost, 1000);

      // Stock moved 24000 -> 12000 via PURCHASE_RETURN in local movements.
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodMilk),
        12000,
      );
      expect(await service.getReturnedBaseQtyByLine(purchase.id), {1: 12000});

      // Outbox hash chain stays valid and contains `purchaseReturns`.
      final chain = await OutboxWriter(db).verifyHashChain();
      expect(chain.isValid, isTrue, reason: chain.failureReason);
      final outboxRows = await db.select(db.syncOutbox).get();
      expect(outboxRows.last.collection, 'purchaseReturns');
      expect(outboxRows.last.docType, 'purchase_return');

      // PushWorker ACK mirrors sync_status = 'synced' on purchase_returns.
      final worker = PushWorker(
        db,
        transport: _FakePushTransport(
          (req) => SyncPushResponse(
            serverTimeMs: _nowMs + 8000,
            clockOffsetMs: 0,
            clockSkew: false,
            deviceStatus: 'active',
            lastAckedSeq: req.items.last.seq,
            results: [
              for (final item in req.items)
                SyncPushItemResult(
                  seq: item.seq,
                  status: SyncPushItemStatus.created,
                ),
            ],
          ),
        ),
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 8000),
      );
      await worker.pushOnce();
      expect(
        (await service.getPurchaseReturnById(ret1.id))?.syncStatus,
        'synced',
      );

      // 3) Over-return (requesting 1.5 cartons when only 1 carton remains)
      //    is rejected atomically with zero side effects.
      final outboxCountBefore = (await db.select(db.syncOutbox).get()).length;
      await expectLater(
        service.commitPurchaseReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: purchase.id,
          reason: 'كمية زائدة',
          lines: const <PurchaseReturnLineInput>[
            PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1500),
          ],
        ),
        throwsA(isA<PurchaseException>()),
      );
      expect((await db.select(db.syncOutbox).get()).length, outboxCountBefore);

      // 4) Voiding a purchase that already has supplier returns is blocked!
      final voidPrecheck = await service.precheckVoidPurchase(
        branchId: _branchId,
        purchaseId: purchase.id,
      );
      expect(voidPrecheck.hasReturns, isTrue);
      expect(voidPrecheck.canProceed, isFalse);
      await expectLater(
        service.voidPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: purchase.id,
          reason: 'محاولة إلغاء بعد مرتجع',
        ),
        throwsA(isA<PurchaseException>()),
      );

      // 5) Returning from a voided purchase is also blocked!
      final voidedPurchase = await service.commitPurchase(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        supplierName: 'مورد',
        lines: const <PurchaseLineInput>[
          PurchaseLineInput(
            productId: _prodMilk,
            quantityMilli: 2000,
            purchaseUnitCost: 1000,
          ),
        ],
      );
      await service.voidPurchase(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        purchaseId: voidedPurchase.id,
        reason: 'إلغاء قبل المرتجع',
      );
      final retPrecheckOnVoid = await service.precheckPurchaseReturn(
        branchId: _branchId,
        purchaseId: voidedPurchase.id,
        lines: const <PurchaseReturnLineInput>[
          PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
        ],
      );
      expect(retPrecheckOnVoid.purchaseVoided, isTrue);
      expect(retPrecheckOnVoid.canProceed, isFalse);
      await expectLater(
        service.commitPurchaseReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: voidedPurchase.id,
          reason: 'مرتجع على ملغاة',
          lines: const <PurchaseReturnLineInput>[
            PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
          ],
        ),
        throwsA(isA<PurchaseException>()),
      );

      // 6) Missing product treated as NOT allowing negative stock on return.
      const prodStrict = '01J0000000PR0DVCT000000006';
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: prodStrict,
              name: 'صنف مرتجع صارم',
              baseUnitId: _unitPiece,
              sellingPrice: 2000,
              costPrice: const Value(1000),
              allowNegativeStock: const Value(false),
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );
      final strictPurchase = await service.commitPurchase(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        supplierName: 'مورد',
        lines: const <PurchaseLineInput>[
          PurchaseLineInput(
            productId: prodStrict,
            quantityMilli: 4000,
            purchaseUnitCost: 1000,
          ),
        ],
      );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: _branchId,
              productId: prodStrict,
              quantityMilli: const Value(-3000),
              appliedSeq: const Value(0),
              revision: const Value(1),
              updatedAt: _nowMs,
            ),
          );
      final strictRetPrecheck = await service.precheckPurchaseReturn(
        branchId: _branchId,
        purchaseId: strictPurchase.id,
        lines: const <PurchaseReturnLineInput>[
          PurchaseReturnLineInput(lineNo: 1, quantityMilli: 2000),
        ],
      );
      expect(strictRetPrecheck.canProceed, isFalse);
      expect(strictRetPrecheck.blockedProductNames, contains('صنف مرتجع صارم'));
      await expectLater(
        service.commitPurchaseReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: strictPurchase.id,
          reason: 'مرتجع بدون رصيد',
          lines: const <PurchaseReturnLineInput>[
            PurchaseReturnLineInput(lineNo: 1, quantityMilli: 2000),
          ],
        ),
        throwsA(isA<PurchaseException>()),
      );

      // 7) Cumulative 1+1+1 pro-rata rounding stays exact on final return
      //    (lineNet 200 for 3 units, exclusive 14% VAT -> tax 28, total 228:
      //    67 + 67 + 66 = 200, 9 + 9 + 10 = 28, 76 + 76 + 76 = 228;
      //    never over-credits to 201!).
      final divPurchase = await service.commitPurchase(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        supplierId: _supplierId,
        supplierName: 'مورد التقريب',
        paymentMethod: PurchasePaymentMethod.credit,
        pricesIncludeVat: false,
        lines: const <PurchaseLineInput>[
          PurchaseLineInput(
            productId: _prodMilk,
            quantityMilli: 3000,
            purchaseUnitCost: 67,
            lineDiscount: 1,
            vatRateBp: 1400,
          ),
        ],
      );
      expect(divPurchase.lines.single.lineNet, 200);
      expect(divPurchase.lines.single.lineTax, 28);
      expect(divPurchase.total, 228);

      final r1 = await service.commitPurchaseReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        purchaseId: divPurchase.id,
        reason: 'مرتجع 1 من 3',
        lines: const <PurchaseReturnLineInput>[
          PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
        ],
      );
      final r2 = await service.commitPurchaseReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        purchaseId: divPurchase.id,
        reason: 'مرتجع 2 من 3',
        lines: const <PurchaseReturnLineInput>[
          PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
        ],
      );
      final r3 = await service.commitPurchaseReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        purchaseId: divPurchase.id,
        reason: 'مرتجع 3 من 3',
        lines: const <PurchaseReturnLineInput>[
          PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
        ],
      );
      expect([r1.subTotal, r2.subTotal, r3.subTotal], [67, 67, 66]);
      expect([r1.tax, r2.tax, r3.tax], [9, 9, 10]);
      expect(r1.subTotal + r2.subTotal + r3.subTotal, 200);
      expect(r1.tax + r2.tax + r3.tax, 28);
      expect(r1.total + r2.total + r3.total, 228);
    });

    test('maps server purchase-return stale-sync rejections to fixed Arabic '
        'message and surfaces syncErrorReason from outbox (TAS2-43)', () async {
      for (final code in const <String>[
        'purchase_return_line_net_mismatch',
        'purchase_return_line_tax_mismatch',
        'purchase_return_qty_exceeded',
      ]) {
        final msg = formatPurchaseReturnSyncErrorAr(code);
        expect(msg, kPurchaseReturnStaleSyncMessageAr);
        expect(msg, isNot(contains(code)));
        expect(msg, contains('المزامنة'));
      }
      final voidMsg = formatPurchaseReturnSyncErrorAr(
        'purchase_already_voided',
      );
      expect(voidMsg, isNot(contains('purchase_already_voided')));
      expect(voidMsg, contains('المزامنة'));
      final rawMsg = formatPurchaseReturnSyncErrorAr(
        'Exception: internal stack trace',
      );
      expect(rawMsg, isNot(contains('Exception')));
      expect(rawMsg, isNot(contains('stack trace')));

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedCatalog(db);

      final service = PurchaseService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final purchase = await service.commitPurchase(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        supplierId: _supplierId,
        supplierName: 'شركة الألبان',
        lines: const <PurchaseLineInput>[
          PurchaseLineInput(
            productId: _prodMilk,
            quantityMilli: 3000,
            purchaseUnitCost: 1000,
          ),
        ],
      );
      final ret = await service.commitPurchaseReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        purchaseId: purchase.id,
        reason: 'تالف',
        lines: const <PurchaseReturnLineInput>[
          PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
        ],
      );

      // Simulate server accepting purchase (seq 1) and rejecting the return
      // (seq 2) because another device's return hasn't synced yet.
      final worker = PushWorker(
        db,
        transport: _FakePushTransport(
          (req) => SyncPushResponse(
            serverTimeMs: _nowMs + 9000,
            clockOffsetMs: 0,
            clockSkew: false,
            deviceStatus: 'active',
            lastAckedSeq: 1,
            results: [
              for (final item in req.items)
                if (item.collection == 'purchaseReturns')
                  SyncPushItemResult(
                    seq: item.seq,
                    status: SyncPushItemStatus.failed,
                    reason: 'purchase_return_line_net_mismatch',
                  )
                else
                  SyncPushItemResult(
                    seq: item.seq,
                    status: SyncPushItemStatus.created,
                  ),
            ],
          ),
        ),
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 9000),
      );
      await worker.pushOnce();

      final loaded = await service.getPurchaseReturnById(ret.id);
      expect(loaded, isNotNull);
      expect(loaded!.syncStatus, 'failed');
      expect(loaded.hasSyncError, isTrue);
      expect(loaded.syncErrorReason, 'purchase_return_line_net_mismatch');

      final list = await service.getReturnsForPurchase(purchase.id);
      expect(list.single.hasSyncError, isTrue);
      expect(list.single.syncErrorReason, 'purchase_return_line_net_mismatch');
    });

    test(
      'excludes server-rejected returns from returned progress, local '
      'available stock, and void blocking so retries compute exact pro-rata '
      'amounts without double-subtracting stock (TAS2-43 follow-up)',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedCatalog(db);

        // Strict product with allowNegativeStock == false so any double
        // subtraction of stock on retry would immediately fail!
        const prodStrictRetry = '01J0000000PR0DVCT000000007';
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: prodStrictRetry,
                name: 'صنف إعادة محاولة صارم',
                baseUnitId: _unitPiece,
                sellingPrice: 1000,
                costPrice: const Value(67),
                allowNegativeStock: const Value(false),
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );

        final service = PurchaseService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final stockReader = StockReader(db);

        // Purchase 3 units: lineNet = 200, exclusive 14% VAT -> lineTax = 28,
        // total = 228. First unit pro-rata = 67 net / 9 tax / 76 total.
        final purchase = await service.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          supplierId: _supplierId,
          supplierName: 'شركة الألبان',
          paymentMethod: PurchasePaymentMethod.credit,
          pricesIncludeVat: false,
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: prodStrictRetry,
              quantityMilli: 3000,
              purchaseUnitCost: 67,
              lineDiscount: 1,
              vatRateBp: 1400,
            ),
          ],
        );
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: prodStrictRetry,
          ),
          3000,
        );

        // First return attempt (1 unit) succeeds locally -> stock 2000.
        final rejectedRet = await service.commitPurchaseReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: purchase.id,
          reason: 'محاولة أولى مرفوضة',
          lines: const <PurchaseReturnLineInput>[
            PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
          ],
        );
        expect(rejectedRet.subTotal, 67);
        expect(rejectedRet.tax, 9);
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: prodStrictRetry,
          ),
          2000,
        );

        // Server accepts purchase (seq 1) and rejects return (seq 2).
        final worker = PushWorker(
          db,
          transport: _FakePushTransport(
            (req) => SyncPushResponse(
              serverTimeMs: _nowMs + 10000,
              clockOffsetMs: 0,
              clockSkew: false,
              deviceStatus: 'active',
              lastAckedSeq: 1,
              results: [
                for (final item in req.items)
                  if (item.collection == 'purchaseReturns')
                    SyncPushItemResult(
                      seq: item.seq,
                      status: SyncPushItemStatus.failed,
                      reason: 'purchase_return_line_net_mismatch',
                    )
                  else
                    SyncPushItemResult(
                      seq: item.seq,
                      status: SyncPushItemStatus.created,
                    ),
              ],
            ),
          ),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 10000),
        );
        await worker.pushOnce();

        // Rejected return is excluded from returned progress, local stock, and
        // void precheck!
        expect(await service.getReturnedProgressByLine(purchase.id), isEmpty);
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: prodStrictRetry,
          ),
          3000,
        );
        final voidPrecheck = await service.precheckVoidPurchase(
          branchId: _branchId,
          purchaseId: purchase.id,
        );
        expect(voidPrecheck.hasReturns, isFalse);
        expect(voidPrecheck.canProceed, isTrue);

        // Retrying the same 1-unit return produces exact first-time pro-rata
        // amounts (67 net / 9 tax) and reduces stock 3000 -> 2000 (NO double
        // subtraction!).
        final retry1 = await service.commitPurchaseReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: purchase.id,
          reason: 'إعادة المحاولة 1',
          lines: const <PurchaseReturnLineInput>[
            PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
          ],
        );
        expect(retry1.subTotal, 67);
        expect(retry1.tax, 9);
        expect(retry1.total, 76);
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: prodStrictRetry,
          ),
          2000,
        );

        // Returning the remaining 2 units (1 + 1) succeeds even with
        // allowNegativeStock == false and sums to exact 200 net / 28 tax / 228.
        final retry2 = await service.commitPurchaseReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: purchase.id,
          reason: 'إعادة المحاولة 2',
          lines: const <PurchaseReturnLineInput>[
            PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
          ],
        );
        final retry3 = await service.commitPurchaseReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          purchaseId: purchase.id,
          reason: 'إعادة المحاولة 3',
          lines: const <PurchaseReturnLineInput>[
            PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
          ],
        );
        expect(
          [retry1.subTotal, retry2.subTotal, retry3.subTotal],
          [67, 67, 66],
        );
        expect([retry1.tax, retry2.tax, retry3.tax], [9, 9, 10]);
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: prodStrictRetry,
          ),
          0,
        );
      },
    );
  });
}
