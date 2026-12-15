import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/receiving/data/purchase_service.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_return_receipt.dart';
import 'package:tashil_erp/features/receiving/presentation/purchase_return_screen.dart';
import 'package:tashil_erp/features/receiving/presentation/recent_purchases_screen.dart';
import 'package:tashil_erp/features/sync/presentation/sync_inspector_screen.dart';

const _nowMs = 1765792800000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _storekeeperId = '01J0000000MEMBER0000000002';
const _supplierId = '01J0000000SVPP11ER00000001';
const _unitPiece = '01J0000000VN1T000000000001';
const _cartonUnitId = '01J0000000PVN1T00000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';

final _identity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
  branchName: 'الفرع الرئيسي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _nowMs,
);

class _FixedActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _FixedSession extends MemberSessionNotifier {
  new(this._member);
  final Member _member;

  @override
  MemberSessionState build() => MemberSessionState(activeMember: _member);
}

class _StubReceiptRenderer extends ReceiptRenderer {
  const new();

  @override
  Future<ReceiptRasterResult> renderDocument(
    ReceiptDocument document, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: 384,
      heightPx: 420,
      renderDuration: const Duration(milliseconds: 5),
    );
  }
}

class _StubReceiptPrinter implements ReceiptPrinter {
  bool failNextPrint = false;
  int printCount = 0;
  int cutCount = 0;

  @override
  Future<ReceiptPrinterStatus> status() async => ReceiptPrinterStatus.ready;

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {
    if (failNextPrint) {
      failNextPrint = false;
      throw const PrinterException(
        status: ReceiptPrinterStatus.outOfPaper,
        messageAr: 'نفاد الورق — أدخل بكرة ورق جديدة',
      );
    }
    printCount++;
  }

  @override
  Future<void> feed({int lines = 3}) async {}

  @override
  Future<void> cut() async {
    cutCount++;
  }
}

Future<CommittedPurchase> _seedCreditPurchase(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TSH',
          legalName: 'سوبر ماركت تسهيل ش.ذ.م.م',
          tradeName: 'سوبر ماركت تسهيل',
          revision: const Value(1),
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: _branchId,
          code: 'MAIN',
          name: 'الفرع الرئيسي',
          kind: const Value('store'),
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
          phone: '01012345678',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  // Seed cached supplier payable: -24000 (-240 EGP => we owe supplier 240 EGP).
  await db
      .into(db.partyBalances)
      .insert(
        PartyBalancesCompanion.insert(
          id: 'supplier_$_supplierId',
          partyType: 'supplier',
          partyId: _supplierId,
          balance: const Value(-24000),
          revision: const Value(1),
          updatedAt: _nowMs,
        ),
      );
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
        ),
      );

  return await PurchaseService(
    db,
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
  ).commitPurchase(
    branchId: _branchId,
    deviceId: _deviceId,
    createdBy: _ownerId,
    supplierId: _supplierId,
    supplierName: 'شركة الألبان المتحدة',
    paymentMethod: PurchasePaymentMethod.credit,
    invoicePrefix: 'PUR-D1',
    pricesIncludeVat: false,
    lines: const <PurchaseLineInput>[
      PurchaseLineInput(
        productId: _prodMilk,
        productUnitId: _cartonUnitId,
        quantityMilli: 2000,
        purchaseUnitCost: 12000,
      ),
    ],
  );
}

Widget _buildHost({
  required AppDatabase db,
  required Member member,
  required Widget home,
  required _StubReceiptPrinter printer,
}) {
  final roles = <Role>[
    Role(
      id: SystemRoleId.owner,
      name: 'المالك',
      permissions: AppPermission.all.toList(),
      maxDiscountBp: 10000,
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
  ];

  return ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(
        () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      ),
      isOnlineProvider.overrideWithValue(false),
      enabledModulesProvider.overrideWithValue(const <String>{
        AppModule.core,
        AppModule.products,
        AppModule.inventory,
        AppModule.receiving,
        AppModule.parties,
      }),
      deviceActivationProvider.overrideWith(
        () => _FixedActivation(DeviceActivationState.fromIdentity(_identity)),
      ),
      memberSessionProvider.overrideWith(() => _FixedSession(member)),
      roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository(roles)),
      memberRepositoryProvider.overrideWithValue(
        InMemoryMemberRepository(<Member>[member]),
      ),
      receiptRendererProvider.overrideWithValue(const _StubReceiptRenderer()),
      receiptPrinterProvider.overrideWithValue(printer),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: const Size(360, 780)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: home,
    ),
  );
}

const _ownerMember = Member(
  id: _ownerId,
  displayName: 'أحمد المالك',
  roleId: SystemRoleId.owner,
  branchIds: <String>[_branchId],
  status: MemberStatus.active,
  createdAtMs: _nowMs,
  updatedAtMs: _nowMs,
);

const _storekeeperMember = Member(
  id: _storekeeperId,
  displayName: 'أمين المخزن',
  roleId: SystemRoleId.storekeeper,
  branchIds: <String>[_branchId],
  status: MemberStatus.active,
  createdAtMs: _nowMs,
  updatedAtMs: _nowMs,
);

void main() {
  group(
    'PurchaseReturnScreen & thermal slip (SUNMI V3 360dp RTL, TAS2-43)',
    () {
      testWidgets(
        'navigates from RecentPurchasesScreen, shows credit supplier payable, '
        'commits partial return, and prints 58mm slip',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final purchase = await _seedCreditPurchase(db);
          final printer = _StubReceiptPrinter();

          await tester.pumpWidget(
            _buildHost(
              db: db,
              member: _ownerMember,
              home: const RecentPurchasesScreen(),
              printer: printer,
            ),
          );
          await tester.pumpAndSettle();

          // Tap purchase card -> open details sheet -> tap 'مرتجع مورد'
          await tester.tap(
            find.byKey(Key('recent_purchase_card_${purchase.id}')),
          );
          await tester.pumpAndSettle();
          expect(find.text('مرتجع مورد'), findsOneWidget);
          await tester.tap(
            find.byKey(const Key('purchase_details_return_button')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('purchase_return_screen')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('purchase_return_supplier_payable')),
            findsOneWidget,
          );

          // Return 1 carton (out of 2) + reason
          await tester.enterText(
            find.byKey(const Key('purchase_return_qty_field_1')),
            '1',
          );
          await tester.pump();
          await tester.enterText(
            find.byKey(const Key('purchase_return_reason_field')),
            'عبوات تالفة',
          );
          await tester.pump();

          // Scroll to submit button and commit
          await tester.scrollUntilVisible(
            find.byKey(const Key('purchase_return_submit_button')),
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('purchase_return_screen')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('purchase_return_submit_button')),
          );
          await tester.pumpAndSettle();

          // Committed summary shown & 58mm thermal slip printed!
          expect(
            find.byKey(const Key('purchase_return_committed_screen')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('purchase_return_print_ok_banner')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('purchase_return_credit_note')),
            findsOneWidget,
          );
          expect(printer.printCount, 1);
          expect(printer.cutCount, 1);

          // Stock decreased 24000 -> 12000; 1 return persisted in Drift.
          expect(
            await StockReader(db)
                .available(branchId: _branchId, productId: _prodMilk),
            12000,
          );
          final returns = await PurchaseService(db)
              .getReturnsForPurchase(purchase.id);
          expect(returns, hasLength(1));
          expect(returns.single.subTotal, 12000);
          expect(returns.single.tax, 1680);
          expect(returns.single.total, 13680);
          expect(returns.single.lines.single.unitCost, 1000);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
        },
      );

      testWidgets(
        'Commit, then print: printer failure keeps committed return intact and '
        'reprint button retries without duplicating (AGENTS.md Rule #10)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final purchase = await _seedCreditPurchase(db);
          final printer = _StubReceiptPrinter()..failNextPrint = true;

          await tester.pumpWidget(
            _buildHost(
              db: db,
              member: _ownerMember,
              home: PurchaseReturnScreen(purchase: purchase),
              printer: printer,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('purchase_return_fill_all_1')));
          await tester.pump();
          await tester.enterText(
            find.byKey(const Key('purchase_return_reason_field')),
            'رفض شحنة كاملة',
          );
          await tester.pump();

          await tester.scrollUntilVisible(
            find.byKey(const Key('purchase_return_submit_button')),
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('purchase_return_screen')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('purchase_return_submit_button')),
          );
          await tester.pumpAndSettle();

          // Print failed -> error banner shown, return STILL committed once.
          expect(
            find.byKey(const Key('purchase_return_print_error_banner')),
            findsOneWidget,
          );
          expect(printer.printCount, 0);
          expect(
            await PurchaseService(db).getReturnsForPurchase(purchase.id),
            hasLength(1),
          );

          // Tap 'إعادة طباعة' -> succeeds without creating a duplicate return!
          await tester.tap(
            find.byKey(const Key('purchase_return_reprint_button')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('purchase_return_print_ok_banner')),
            findsOneWidget,
          );
          expect(printer.printCount, 1);
          expect(
            await PurchaseService(db).getReturnsForPurchase(purchase.id),
            hasLength(1),
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
        },
      );

      testWidgets('blocks storekeeper lacking receiving.void permission', (
        tester,
      ) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final purchase = await _seedCreditPurchase(db);
        final printer = _StubReceiptPrinter();

        await tester.pumpWidget(
          _buildHost(
            db: db,
            member: _storekeeperMember,
            home: PurchaseReturnScreen(purchase: purchase),
            printer: printer,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('purchase_return_forbidden')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      });

      test(
        'buildPurchaseReturnReceipt builds valid 58mm return slip payload',
        () {
          final doc = buildPurchaseReturnReceipt(
            const CommittedPurchaseReturn(
              id: '01J0000000RET0000000000001',
              returnNo: 'PRN-00001',
              purchaseId: '01J0000000PVR0000000000001',
              purchaseNo: 'PUR-D1-00001',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 2,
              deviceTimeMs: _nowMs,
              businessDay: '20251215',
              createdBy: _ownerId,
              supplierId: _supplierId,
              supplierName: 'شركة الألبان المتحدة',
              paymentMethod: PurchasePaymentMethod.credit,
              pricesIncludeVat: false,
              reason: 'عبوات تالفة',
              subTotal: 12000,
              tax: 1680,
              total: 13680,
              lines: <PurchaseReturnLineSnapshot>[
                PurchaseReturnLineSnapshot(
                  lineNo: 1,
                  productId: _prodMilk,
                  productName: 'لبن جهينة 1 لتر',
                  unitName: 'كرتونة 12',
                  unitFactorMilli: 12000,
                  quantityMilli: 1000,
                  baseQuantityMilli: 12000,
                  unitCost: 1000,
                  vatRateBp: 1400,
                  lineNet: 12000,
                  lineTax: 1680,
                  lineTotal: 13680,
                  trackStock: true,
                ),
              ],
              syncStatus: 'pending',
            ),
            storeName: 'سوبر ماركت تسهيل',
            storeSubtitle: 'الفرع الرئيسي',
            operatorName: 'أحمد المالك',
          );

          expect(doc.invoiceNo, 'PRN-00001');
          expect(doc.storeSubtitle, contains('إذن مرتجع مشتريات'));
          expect(doc.storeSubtitle, contains('PUR-D1-00001'));
          expect(doc.totalPiastres, 13680);
          expect(doc.vatPiastres, 1680);
          expect(doc.footer, contains('عبوات تالفة'));
          expect(doc.footer, contains('يُخصم مبلغ'));
          expect(doc.lines, hasLength(1));
        },
      );

      testWidgets(
        'shows fixed Arabic sync-and-retry message (no raw error code) when '
        'server rejects purchase return due to unsynced return from another '
        'device (TAS2-43 follow-up)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final purchase = await _seedCreditPurchase(db);
          final service = PurchaseService(
            db,
            now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
          );
          final ret = await service.commitPurchaseReturn(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _ownerId,
            purchaseId: purchase.id,
            reason: 'مرتجع متعارض',
            lines: const <PurchaseReturnLineInput>[
              PurchaseReturnLineInput(lineNo: 1, quantityMilli: 1000),
            ],
          );

          // Simulate server rejecting the purchase return because another
          // device's return for the same invoice hasn't synced yet.
          final worker = PushWorker(
            db,
            transport: const _RejectReturnTransport(
              'purchase_return_line_net_mismatch',
            ),
            now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 5000),
          );
          await worker.pushOnce();

          final printer = _StubReceiptPrinter();
          await tester.pumpWidget(
            _buildHost(
              db: db,
              member: _ownerMember,
              home: const RecentPurchasesScreen(),
              printer: printer,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(Key('recent_purchase_card_${purchase.id}')),
          );
          await tester.pumpAndSettle();

          // Fixed Arabic guidance shown; raw server reason is NEVER displayed.
          // Because the only return on this invoice was rejected by the server,
          // voiding remains available alongside creating a new return.
          expect(
            find.byKey(Key('purchase_return_sync_error_${ret.id}')),
            findsOneWidget,
          );
          expect(find.text(kPurchaseReturnStaleSyncMessageAr), findsOneWidget);
          expect(
            find.textContaining('purchase_return_line_net_mismatch'),
            findsNothing,
          );
          expect(
            find.byKey(const Key('purchase_details_void_button')),
            findsOneWidget,
          );

          // Unmount the first ProviderScope cleanly before mounting
          // SyncInspectorScreen with its own overrides.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);

          // SyncInspectorScreen also displays the fixed Arabic message (no raw
          // code) for the failed `purchaseReturns` outbox item.
          await tester.pumpWidget(
            ProviderScope(
              key: const Key('sync_inspector_scope'),
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                isDevFlavorProvider.overrideWithValue(true),
                isOnlineProvider.overrideWithValue(false),
                deviceActivationProvider.overrideWith(
                  () => _FixedActivation(
                    DeviceActivationState.fromIdentity(_identity),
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

          await tester.scrollUntilVisible(
            find.textContaining(kPurchaseReturnStaleSyncMessageAr),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(
            find.textContaining(kPurchaseReturnStaleSyncMessageAr),
            findsOneWidget,
          );
          expect(
            find.textContaining('purchase_return_line_net_mismatch'),
            findsNothing,
          );

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
        },
      );
    },
  );
}

class _RejectReturnTransport implements SyncPushTransport {
  const new(this.reason);

  final String reason;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    return SyncPushResponse(
      serverTimeMs: _nowMs + 5000,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: 1,
      results: [
        for (final item in request.items)
          if (item.collection == 'purchaseReturns')
            SyncPushItemResult(
              seq: item.seq,
              status: SyncPushItemStatus.failed,
              reason: reason,
            )
          else
            SyncPushItemResult(
              seq: item.seq,
              status: SyncPushItemStatus.created,
            ),
      ],
    );
  }
}
