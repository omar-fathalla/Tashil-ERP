import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Shared constants & deterministic test fixtures for Phase 3 Patrol E2E
/// integration tests (`TAS2-103`).
const int kE2eBaseTimeMs = 1797415200000; // 2026-12-16 10:00 UTC (12:00 Cairo)
const String kE2eCompanyId = '01J0000000C0MPANY000000001';
const String kE2eBranchId = '01J0000000BRANCH0000000001';
const String kE2eDeviceId = '01J0000000DEV1CE0000000001';
const String kE2eOwnerId = '01J0000000MEMBER0000000001';
const String kE2eCashierId = '01J0000000MEMBER0000000002';
const String kE2eCategoryId = '01J0000000CATEG0RY00000001';
const String kE2eUnitPieceId = '01J0000000VN1T000000000001';
const String kE2eProductMilkId = '01J0000000PR0DVCT000000001';
const String kE2eProductCheeseId = '01J0000000PR0DVCT000000002';
const String kE2eMilkBarcode = '6221155000014';
const String kE2eCheeseBarcode = '6221155000021';

final DeviceIdentity kE2eDeviceIdentity = DeviceIdentity(
  companyId: kE2eCompanyId,
  branchId: kE2eBranchId,
  branchName: 'فرع المعادي',
  deviceId: kE2eDeviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: kE2eBaseTimeMs,
);

class FixedDeviceActivationNotifier extends DeviceActivationNotifier {
  @override
  DeviceActivationState build() =>
      DeviceActivationState.fromIdentity(kE2eDeviceIdentity);
}

class FixedMemberSessionNotifier extends MemberSessionNotifier {
  new(this._member, this._allMembers);

  final Member _member;
  final List<Member> _allMembers;

  @override
  MemberSessionState build() => MemberSessionState(
    members: _allMembers,
    activeMember: _member,
    selectedMemberId: _member.id,
    deviceActivated: true,
    isLoading: false,
  );
}

/// Deterministic fast renderer capturing every printed [ReceiptDocument] and
/// [Widget] slip (Z-Report) for E2E verification without rasterizing fonts in
/// offscreen pipelines.
class RecordingReceiptRenderer extends ReceiptRenderer {
  final List<ReceiptDocument> renderedDocuments = <ReceiptDocument>[];
  final List<Widget> renderedWidgets = <Widget>[];

  @override
  Future<ReceiptRasterResult> renderDocument(
    ReceiptDocument document, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    renderedDocuments.add(document);
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(const <int>[137, 80, 78, 71]),
      widthPx: width.toInt(),
      heightPx: 520,
      renderDuration: const Duration(milliseconds: 4),
    );
  }

  @override
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    renderedWidgets.add(widget);
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(const <int>[137, 80, 78, 71]),
      widthPx: width.toInt(),
      heightPx: 560,
      renderDuration: const Duration(milliseconds: 4),
    );
  }
}

/// Strict in-order `syncPush` transport verifying that every pushed batch
/// preserves monotonic `seq` ordering and unbroken `prevHash -> payloadHash`
/// hash chain continuity (`TAS2-103` offline burst E2E).
class OrderedRecordingPushTransport implements SyncPushTransport {
  bool online = true;
  final List<SyncPushRequest> receivedBatches = <SyncPushRequest>[];
  final List<SyncPushItem> receivedItems = <SyncPushItem>[];
  final List<String> chainViolations = <String>[];

  int _lastSeq = 0;
  String _lastHash = '';

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    if (!online) {
      throw const SyncPushTransportException(
        kind: SyncTransportErrorKind.transient,
        code: 'unavailable',
        message: 'Device is offline',
      );
    }

    receivedBatches.add(request);
    final results = <SyncPushItemResult>[];
    for (final item in request.items) {
      if (item.seq != _lastSeq + 1) {
        chainViolations.add(
          'Expected seq ${_lastSeq + 1}, received ${item.seq}',
        );
      }
      if (item.prevHash != _lastHash) {
        chainViolations.add(
          'Hash chain break at seq ${item.seq}: expected prevHash '
          '"$_lastHash", got "${item.prevHash}"',
        );
      }
      _lastSeq = item.seq;
      _lastHash = item.hash;
      receivedItems.add(item);
      results.add(
        SyncPushItemResult(seq: item.seq, status: SyncPushItemStatus.created),
      );
    }

    return SyncPushResponse(
      serverTimeMs: kE2eBaseTimeMs + 60000,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: _lastSeq,
      results: results,
    );
  }
}

/// Seeds a complete realistic store database (company, branch, system roles,
/// owner + cashier members, cash customer, products, barcodes, stock, and
/// `sync_state`) into [db].
Future<({Member owner, Member cashier, List<Role> roles})> seedPosE2eDatabase(
  AppDatabase db, {
  int initialMilkStockMilli = 500000,
  int initialCheeseStockMilli = 500000,
}) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: kE2eCompanyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'ماركت تسهيل',
          taxRegistrationNo: const Value('123456789'),
          commercialRegisterNo: const Value('98765'),
          pricesIncludeVat: const Value(true),
          defaultVatRateBp: const Value(1400),
          maxOfflineHours: const Value(72),
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: kE2eBranchId,
          name: 'فرع المعادي',
          code: 'MAADI',
          phone: const Value('0223581234'),
          revision: 1,
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );

  final roles = <Role>[
    for (final template in kSystemRoles)
      Role.fromSystemTemplate(template, kE2eBaseTimeMs),
  ];
  for (final role in kSystemRoles) {
    await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            id: role.id,
            name: role.name,
            isSystem: const Value(true),
            permissionsJson: Value(
              '[${role.permissions.map((p) => '"$p"').join(',')}]',
            ),
            maxDiscountBp: Value(role.maxDiscountBp),
            revision: 1,
            createdAt: kE2eBaseTimeMs,
            updatedAt: kE2eBaseTimeMs,
          ),
        );
  }

  final ownerPinHash = hashPin('1234', iterations: kMinPinIterations);
  final cashierPinHash = hashPin('5678', iterations: kMinPinIterations);
  final owner = Member(
    id: kE2eOwnerId,
    displayName: 'محمد المالك',
    roleId: SystemRoleId.owner,
    branchIds: const <String>[kE2eBranchId],
    pinHash: ownerPinHash,
    status: MemberStatus.active,
    createdAtMs: kE2eBaseTimeMs,
    updatedAtMs: kE2eBaseTimeMs,
  );
  final cashier = Member(
    id: kE2eCashierId,
    displayName: 'كريم الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const <String>[kE2eBranchId],
    pinHash: cashierPinHash,
    status: MemberStatus.active,
    createdAtMs: kE2eBaseTimeMs,
    updatedAtMs: kE2eBaseTimeMs,
  );
  for (final m in <Member>[owner, cashier]) {
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: m.id,
            displayName: m.displayName,
            roleId: m.roleId,
            branchIdsJson: const Value('["$kE2eBranchId"]'),
            pinHash: Value(m.pinHash),
            revision: 1,
            createdAt: kE2eBaseTimeMs,
            updatedAt: kE2eBaseTimeMs,
          ),
        );
  }

  await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          id: kE2eCategoryId,
          name: 'ألبان ومنتجاتها',
          revision: 1,
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );
  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: kE2eUnitPieceId,
          name: 'قطعة',
          revision: 1,
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );

  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: kE2eProductMilkId,
          name: 'لبن جهينة 1 لتر',
          nameEn: const Value('Juhayna Milk 1L'),
          categoryId: const Value(kE2eCategoryId),
          baseUnitId: kE2eUnitPieceId,
          sku: const Value('MILK-1L'),
          sellingPrice: 5000, // 50.00 EGP
          costPrice: const Value(3500), // 35.00 EGP
          vatRateBp: const Value(1400),
          minStockMilli: const Value(10000),
          revision: 1,
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: kE2eProductCheeseId,
          name: 'جبنة دومتي 500 جم',
          nameEn: const Value('Domty Cheese 500g'),
          categoryId: const Value(kE2eCategoryId),
          baseUnitId: kE2eUnitPieceId,
          sku: const Value('CHS-500'),
          sellingPrice: 7500, // 75.00 EGP
          costPrice: const Value(5000), // 50.00 EGP
          vatRateBp: const Value(1400),
          minStockMilli: const Value(5000),
          revision: 1,
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );

  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: kE2eMilkBarcode,
          productId: kE2eProductMilkId,
          revision: const Value(1),
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: kE2eCheeseBarcode,
          productId: kE2eProductCheeseId,
          revision: const Value(1),
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );

  await db
      .into(db.stockSnapshot)
      .insert(
        StockSnapshotCompanion.insert(
          branchId: kE2eBranchId,
          productId: kE2eProductMilkId,
          quantityMilli: Value(initialMilkStockMilli),
          revision: const Value(1),
          updatedAt: kE2eBaseTimeMs,
        ),
      );
  await db
      .into(db.stockSnapshot)
      .insert(
        StockSnapshotCompanion.insert(
          branchId: kE2eBranchId,
          productId: kE2eProductCheeseId,
          quantityMilli: Value(initialCheeseStockMilli),
          revision: const Value(1),
          updatedAt: kE2eBaseTimeMs,
        ),
      );

  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: kCashCustomerId,
          name: kCashCustomerName,
          phone: '',
          revision: 1,
          createdAt: kE2eBaseTimeMs,
          updatedAt: kE2eBaseTimeMs,
        ),
      );

  final syncPairs = <(String, String)>[
    (SyncStateKeys.deviceId, kE2eDeviceId),
    (SyncStateKeys.branchId, kE2eBranchId),
    (SyncStateKeys.invoicePrefix, 'D1'),
    (SyncStateKeys.nextSeq, '1'),
    (SyncStateKeys.lastHash, ''),
    (SyncStateKeys.lastPullAt, '$kE2eBaseTimeMs'),
  ];
  for (final (key, value) in syncPairs) {
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: key,
            value: value,
            updatedAt: kE2eBaseTimeMs,
          ),
        );
  }

  await ProductsFtsIndex(db).rebuildFromProducts();

  return (owner: owner, cashier: cashier, roles: roles);
}

/// Wraps [home] in an Arabic RTL [ProviderScope] + [MaterialApp] configured
/// with [db], [printer], [renderer], and deterministic member/device state.
Widget buildPosE2eApp({
  required AppDatabase db,
  required Member activeMember,
  required List<Member> allMembers,
  required List<Role> roles,
  required FakeReceiptPrinter printer,
  required RecordingReceiptRenderer renderer,
  required Widget home,
  DateTime Function()? clock,
}) {
  final effectiveClock =
      clock ??
      () => DateTime.fromMillisecondsSinceEpoch(kE2eBaseTimeMs, isUtc: true);
  final memberRepo = InMemoryMemberRepository(allMembers);
  final sessionService = MemberSessionService(
    repository: memberRepo,
    lockoutStore: InMemoryPinLockoutStore(),
    now: effectiveClock,
    pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
  );
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(effectiveClock),
      enabledModulesProvider.overrideWithValue(AppModule.all),
      deviceActivationProvider.overrideWith(FixedDeviceActivationNotifier.new),
      roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository(roles)),
      sensitiveAuditRepositoryProvider.overrideWithValue(
        InMemorySensitiveAuditRepository(),
      ),
      memberRepositoryProvider.overrideWithValue(memberRepo),
      memberSessionServiceProvider.overrideWithValue(sessionService),
      memberSessionProvider.overrideWith(
        () => FixedMemberSessionNotifier(activeMember, allMembers),
      ),
      receiptPrinterProvider.overrideWithValue(printer),
      receiptRendererProvider.overrideWithValue(renderer),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      home: home,
    ),
  );
}
