import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';

/// Offline-first receiving / purchase invoice service (`core-schema §5.1`,
/// `§5.3`, `§1.4`, `docs/plan/steps/10-receiving.md`, `TAS2-18`).
///
/// Architectural guarantees:
/// - **Atomic commit:** every posted receiving invoice flows strictly through
///   [DocumentCommitter.commit], writing the immutable `purchases` row,
///   positive `PURCHASE` rows in `local_stock_movements` (in base-unit
///   thousandths), and one `sync_outbox` row in **ONE Drift transaction**.
/// - **Carton / packaging conversion:** selecting a packaging unit (e.g. carton
///   of 12, `unitFactorMilli = 12000`) multiplies `quantityMilli` into
///   `baseQuantityMilli` (`12×` base units) and converts `purchaseUnitCost`
///   into base `unitCost` (integer piastres per base unit).
/// - **Weighted average cost (`§5.3`):** [previewWeightedAverageCost] computes
///   the exact integer preview locally; authoritative `products.costPrice`
///   updates with revision bump happen in the Cloud Functions projector when
///   `purchases` syncs (never mutating server-owned product revisions offline).
/// - **Drafts never sync:** local drafts live in `purchase_drafts` and never
///   touch `sync_outbox` or `local_stock_movements` until posted.
class PurchaseService {
  new(
    this._db, {
    DocumentCommitter? committer,
    StockReader? stockReader,
    UlidFactory? ulidFactory,
    DateTime Function()? now,
  }) : _committer = committer ?? DocumentCommitter(_db, now: now),
       _stockReader = stockReader ?? StockReader(_db),
       _ulid = ulidFactory ?? UlidFactory(),
       _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DocumentCommitter _committer;
  final StockReader _stockReader;
  final UlidFactory _ulid;
  final DateTime Function() _now;

  /// Commits an immutable supplier receiving invoice (`purchases`), adds
  /// positive `PURCHASE` local stock movements (in base units), and enqueues
  /// one `sync_outbox` row in a single Drift transaction (`TAS2-18`).
  Future<CommittedPurchase> commitPurchase({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required List<PurchaseLineInput> lines,
    String? supplierId,
    String? supplierName,
    String? supplierInvoiceNo,
    PurchasePaymentMethod paymentMethod = PurchasePaymentMethod.cash,
    int invoiceDiscount = 0,
    String? notes,
    String invoicePrefix = 'PUR',
    bool? pricesIncludeVat,
    int? defaultVatRateBp,
    String? draftIdToDelete,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (lines.isEmpty) {
      throw const PurchaseException(
        'أضف صنفاً واحداً على الأقل في فاتورة الاستلام.',
      );
    }
    if (invoiceDiscount < 0) {
      throw const PurchaseException('خصم الفاتورة لا يمكن أن يكون سالباً.');
    }

    // Resolve supplier name (linked supplier ULID or free-text name).
    final cleanSupplierId = _cleanOptional(supplierId);
    if (paymentMethod == PurchasePaymentMethod.credit &&
        cleanSupplierId == null) {
      throw const PurchaseException(
        'اختر مورداً مسجلاً لفاتورة الاستلام الآجلة.',
      );
    }
    if (cleanSupplierId != null && !isValidUlid(cleanSupplierId)) {
      throw const PurchaseException('معرّف المورد غير صالح.');
    }
    var resolvedSupplierName = supplierName?.trim() ?? '';
    if (cleanSupplierId != null) {
      final supplierRow =
          await (_db.select(_db.suppliers)..where(
                (t) => t.id.equals(cleanSupplierId) & t.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (supplierRow == null) {
        throw const PurchaseException('المورد المحدد غير موجود أو محذوف.');
      }
      if (resolvedSupplierName.isEmpty) {
        resolvedSupplierName = supplierRow.name;
      }
    }
    if (resolvedSupplierName.isEmpty) {
      throw const PurchaseException('اسم المورد مطلوب.');
    }

    // Resolve company VAT defaults when caller does not override them.
    final companyRow = await (_db.select(
      _db.company,
    )..limit(1)).getSingleOrNull();
    final effectivePricesIncludeVat =
        pricesIncludeVat ?? companyRow?.pricesIncludeVat ?? true;
    final effectiveDefaultVatBp =
        defaultVatRateBp ?? companyRow?.defaultVatRateBp ?? 0;

    // Validate lines and hydrate products, base units, and packaging units.
    final productIds = lines.map((l) => l.productId).toSet().toList();
    final productRows = await (_db.select(
      _db.products,
    )..where((t) => t.id.isIn(productIds) & t.deletedAt.isNull())).get();
    final productsById = <String, ProductRow>{
      for (final p in productRows) p.id: p,
    };

    final baseUnitIds = productRows.map((p) => p.baseUnitId).toSet().toList();
    final baseUnitRows = baseUnitIds.isEmpty
        ? const <UnitRow>[]
        : await (_db.select(
            _db.units,
          )..where((t) => t.id.isIn(baseUnitIds))).get();
    final baseUnitsById = <String, UnitRow>{
      for (final u in baseUnitRows) u.id: u,
    };

    final productUnitRows = productIds.isEmpty
        ? const <ProductUnitRow>[]
        : await (_db.select(
            _db.productUnits,
          )..where((t) => t.productId.isIn(productIds))).get();
    final productUnitsById = <String, ProductUnitRow>{
      for (final pu in productUnitRows) pu.id: pu,
    };

    final resolvedInputs = <_ResolvedPurchaseLine>[];
    final priceInputs = <LinePriceInput>[];
    var totalPreNet = 0;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.quantityMilli <= 0) {
        throw const PurchaseException('كمية الاستلام يجب أن تكون أكبر من صفر.');
      }
      if (line.purchaseUnitCost < 0) {
        throw const PurchaseException('تكلفة الوحدة لا يمكن أن تكون سالبة.');
      }
      if (line.lineDiscount < 0) {
        throw const PurchaseException('خصم السطر لا يمكن أن يكون سالباً.');
      }

      final product = productsById[line.productId];
      if (product == null) {
        throw const PurchaseException(
          'أحد الأصناف المحددة غير موجود أو محذوف.',
        );
      }

      String? resolvedProductUnitId;
      String resolvedUnitName;
      int resolvedFactorMilli;

      final requestedUnitId = _cleanOptional(line.productUnitId);
      if (requestedUnitId != null) {
        final pu = productUnitsById[requestedUnitId];
        if (pu == null || pu.productId != product.id) {
          throw const PurchaseException(
            'وحدة العبوة المختارة غير تابعة لهذا الصنف.',
          );
        }
        resolvedProductUnitId = pu.id;
        resolvedUnitName = pu.name;
        resolvedFactorMilli = pu.factorMilli;
      } else {
        resolvedProductUnitId = null;
        resolvedUnitName = baseUnitsById[product.baseUnitId]?.name ?? 'وحدة';
        resolvedFactorMilli = 1000;
      }

      final baseQtyMilli = computeBaseQuantityMilli(
        quantityMilli: line.quantityMilli,
        unitFactorMilli: resolvedFactorMilli,
      );
      if (baseQtyMilli <= 0) {
        throw const PurchaseException(
          'الكمية المحوّلة للوحدة الأساسية يجب أن تكون أكبر من صفر.',
        );
      }

      final lineGross = roundMulDiv(
        line.purchaseUnitCost,
        line.quantityMilli,
        1000,
      );
      if (line.lineDiscount > lineGross) {
        throw const PurchaseException(
          'خصم السطر لا يمكن أن يتجاوز إجمالي السطر.',
        );
      }
      totalPreNet += lineGross - line.lineDiscount;

      final vatBp =
          line.vatRateBp ?? product.vatRateBp ?? effectiveDefaultVatBp;
      if (vatBp < 0 || vatBp > 10000) {
        throw const PurchaseException('نسبة الضريبة غير صالحة.');
      }

      priceInputs.add(
        LinePriceInput(
          unitPrice: line.purchaseUnitCost,
          quantityMilli: line.quantityMilli,
          lineDiscount: line.lineDiscount,
          vatRateBp: vatBp,
        ),
      );
      resolvedInputs.add(
        _ResolvedPurchaseLine(
          lineNo: i + 1,
          product: product,
          productUnitId: resolvedProductUnitId,
          unitName: resolvedUnitName,
          unitFactorMilli: resolvedFactorMilli,
          quantityMilli: line.quantityMilli,
          baseQuantityMilli: baseQtyMilli,
          purchaseUnitCost: line.purchaseUnitCost,
          lineDiscount: line.lineDiscount,
          vatRateBp: vatBp,
        ),
      );
    }

    if (invoiceDiscount > totalPreNet) {
      throw const PurchaseException(
        'خصم الفاتورة لا يمكن أن يتجاوز صافي الفاتورة.',
      );
    }

    final invoiceMath = computeInvoice(
      lines: priceInputs,
      pricesIncludeVat: effectivePricesIncludeVat,
      invoiceDiscount: invoiceDiscount,
    );

    final snapshots = <PurchaseLineSnapshot>[];
    final movements = <LocalMovementInput>[];

    for (var i = 0; i < resolvedInputs.length; i++) {
      final item = resolvedInputs[i];
      final computed = invoiceMath.lines[i];
      final effectiveLineDiscount =
          item.lineDiscount + invoiceMath.allocatedInvoiceDiscounts[i];
      // Effective base-unit cost derived from lineNet (after line + allocated
      // invoice discounts, leaving out recoverable exclusive VAT).
      final effectiveBaseUnitCost = computeNetBaseUnitCost(
        lineNet: computed.lineNet,
        baseQuantityMilli: item.baseQuantityMilli,
      );
      snapshots.add(
        PurchaseLineSnapshot(
          lineNo: item.lineNo,
          productId: item.product.id,
          productName: item.product.name,
          productUnitId: item.productUnitId,
          unitName: item.unitName,
          unitFactorMilli: item.unitFactorMilli,
          quantityMilli: item.quantityMilli,
          baseQuantityMilli: item.baseQuantityMilli,
          purchaseUnitCost: item.purchaseUnitCost,
          unitCost: effectiveBaseUnitCost,
          lineDiscount: effectiveLineDiscount,
          vatRateBp: item.vatRateBp,
          lineGross: computed.lineGross,
          lineNet: computed.lineNet,
          lineTax: computed.lineTax,
          lineTotal: computed.lineTotal,
          trackStock: item.product.trackStock,
        ),
      );

      if (item.product.trackStock) {
        movements.add(
          LocalMovementInput(
            productId: item.product.id,
            quantityMilli: item.baseQuantityMilli,
            sourceType: StockMovementSourceType.purchase.code,
            lineNo: item.lineNo,
          ),
        );
      }
    }

    final cleanSupplierInvoiceNo = _cleanOptional(supplierInvoiceNo);
    final cleanNotes = _cleanOptional(notes);
    final cleanPrefix = invoicePrefix.trim().isEmpty
        ? 'PUR'
        : invoicePrefix.trim().toUpperCase();
    final linesJsonList = [for (final s in snapshots) s.toJson()];
    final encodedLines = jsonEncode(linesJsonList);

    final committed = await _committer.commit<CommittedPurchase>(
      docType: 'purchase',
      collection: 'purchases',
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
      movements: movements,
      buildPayload: (env) {
        final purchaseNo = _formatPurchaseNo(cleanPrefix, env.deviceSeq);
        return <String, Object?>{
          'id': env.id,
          'purchaseNo': purchaseNo,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'supplierId': cleanSupplierId,
          'supplierName': resolvedSupplierName,
          'supplierInvoiceNo': cleanSupplierInvoiceNo,
          'paymentMethod': paymentMethod.code,
          'pricesIncludeVat': effectivePricesIncludeVat,
          'subTotal': invoiceMath.subTotal,
          'discount': invoiceMath.discount,
          'tax': invoiceMath.tax,
          'total': invoiceMath.total,
          'notes': cleanNotes,
          'lines': linesJsonList,
        };
      },
      writeDocument: (meta) async {
        final purchaseNo = _formatPurchaseNo(cleanPrefix, meta.deviceSeq);
        await _db
            .into(_db.purchases)
            .insert(
              PurchasesCompanion.insert(
                id: meta.id,
                branchId: meta.branchId,
                deviceId: meta.deviceId,
                deviceSeq: meta.deviceSeq,
                deviceTime: meta.deviceTimeMs,
                businessDay: meta.businessDay,
                createdBy: meta.createdBy,
                payloadHash: meta.payloadHash,
                purchaseNo: purchaseNo,
                supplierId: Value(cleanSupplierId),
                supplierName: resolvedSupplierName,
                supplierInvoiceNo: Value(cleanSupplierInvoiceNo),
                paymentMethod: Value(paymentMethod.code),
                subTotal: invoiceMath.subTotal,
                discount: Value(invoiceMath.discount),
                tax: Value(invoiceMath.tax),
                total: invoiceMath.total,
                notes: Value(cleanNotes),
                linesJson: encodedLines,
                lineCount: snapshots.length,
              ),
            );

        if (draftIdToDelete != null && draftIdToDelete.isNotEmpty) {
          await (_db.delete(
            _db.purchaseDrafts,
          )..where((t) => t.id.equals(draftIdToDelete))).go();
        }

        return CommittedPurchase(
          id: meta.id,
          purchaseNo: purchaseNo,
          branchId: meta.branchId,
          deviceId: meta.deviceId,
          deviceSeq: meta.deviceSeq,
          deviceTimeMs: meta.deviceTimeMs,
          businessDay: meta.businessDay,
          createdBy: meta.createdBy,
          supplierId: cleanSupplierId,
          supplierName: resolvedSupplierName,
          supplierInvoiceNo: cleanSupplierInvoiceNo,
          paymentMethod: paymentMethod,
          subTotal: invoiceMath.subTotal,
          discount: invoiceMath.discount,
          tax: invoiceMath.tax,
          total: invoiceMath.total,
          notes: cleanNotes,
          lines: List<PurchaseLineSnapshot>.unmodifiable(snapshots),
          syncStatus: 'pending',
        );
      },
    );

    return committed.value;
  }

  /// Previews the post-receiving weighted-average cost in integer piastres per
  /// base unit for [productId] in [branchId] using local available stock +
  /// current `products.costPrice` (`core-schema §5.3`, `TAS2-18`).
  ///
  /// Accounts for [lineDiscount] and [allocatedInvoiceDiscount] using the exact
  /// same net-cost formula as [commitPurchase].
  Future<int> previewWeightedAverageCost({
    required String branchId,
    required String productId,
    required int inQuantityMilli,
    required int purchaseUnitCost,
    int unitFactorMilli = 1000,
    int lineDiscount = 0,
    int allocatedInvoiceDiscount = 0,
  }) async {
    if (lineDiscount < 0 || allocatedInvoiceDiscount < 0) {
      throw const PurchaseException('الخصم لا يمكن أن يكون سالباً.');
    }
    final product = await (_db.select(
      _db.products,
    )..where((t) => t.id.equals(productId))).getSingleOrNull();
    final oldCost = product?.costPrice ?? 0;
    final oldQty = await _stockReader.available(
      branchId: branchId,
      productId: productId,
    );
    final baseInQty = computeBaseQuantityMilli(
      quantityMilli: inQuantityMilli,
      unitFactorMilli: unitFactorMilli,
    );
    final lineGross = roundMulDiv(purchaseUnitCost, inQuantityMilli, 1000);
    final totalDiscount = lineDiscount + allocatedInvoiceDiscount;
    if (totalDiscount > lineGross) {
      throw const PurchaseException(
        'خصم السطر لا يمكن أن يتجاوز إجمالي السطر.',
      );
    }
    final lineNet = lineGross - totalDiscount;
    final baseInCost = computeNetBaseUnitCost(
      lineNet: lineNet,
      baseQuantityMilli: baseInQty,
    );
    return computeWeightedAverageCost(
      oldQtyMilli: oldQty,
      oldCostPiastres: oldCost,
      inQtyMilli: baseInQty,
      inCostPiastres: baseInCost,
    );
  }

  /// Pre-checks whether [purchaseId] can be voided in [branchId] and detects
  /// any lines whose received stock was partially sold (`TAS2-20`).
  Future<PurchaseVoidPrecheck> precheckVoidPurchase({
    required String branchId,
    required String purchaseId,
  }) async {
    final existingVoid = await (_db.select(
      _db.purchaseVoids,
    )..where((t) => t.purchaseId.equals(purchaseId))).getSingleOrNull();
    if (existingVoid != null) {
      return const PurchaseVoidPrecheck(
        alreadyVoided: true,
        blockedProductNames: <String>[],
        negativeStockProductNames: <String>[],
      );
    }

    final existingReturn =
        await (_db.select(_db.purchaseReturns)
              ..where(
                (t) =>
                    t.purchaseId.equals(purchaseId) &
                    t.syncStatus.isNotIn(_rejectedSyncStatuses),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existingReturn != null) {
      return const PurchaseVoidPrecheck(
        alreadyVoided: false,
        hasReturns: true,
        blockedProductNames: <String>[],
        negativeStockProductNames: <String>[],
      );
    }

    final purchase = await getPurchaseById(purchaseId);
    if (purchase == null || purchase.branchId != branchId) {
      throw const PurchaseException('فاتورة الاستلام غير موجودة في هذا الفرع.');
    }

    final trackedProductIds = purchase.lines
        .where((l) => l.trackStock)
        .map((l) => l.productId)
        .toSet()
        .toList();
    final productRows = trackedProductIds.isEmpty
        ? const <ProductRow>[]
        : await (_db.select(
            _db.products,
          )..where((t) => t.id.isIn(trackedProductIds))).get();
    final productsById = <String, ProductRow>{
      for (final p in productRows) p.id: p,
    };

    // Aggregate total reversed base quantity per product in case a purchase
    // contains multiple lines for the same product.
    final neededByProduct = <String, int>{};
    final nameByProduct = <String, String>{};
    for (final line in purchase.lines) {
      if (!line.trackStock) continue;
      neededByProduct[line.productId] =
          (neededByProduct[line.productId] ?? 0) + line.baseQuantityMilli;
      nameByProduct[line.productId] = line.productName;
    }

    final blocked = <String>[];
    final negative = <String>[];
    for (final entry in neededByProduct.entries) {
      final available = await _stockReader.available(
        branchId: branchId,
        productId: entry.key,
      );
      if (available < entry.value) {
        // Missing/deleted products default to disallowing negative stock
        // (`TAS2-20` follow-up).
        final allowNeg = productsById[entry.key]?.allowNegativeStock ?? false;
        final label = nameByProduct[entry.key] ?? entry.key;
        if (allowNeg) {
          negative.add(label);
        } else {
          blocked.add(label);
        }
      }
    }

    return PurchaseVoidPrecheck(
      alreadyVoided: false,
      blockedProductNames: List<String>.unmodifiable(blocked),
      negativeStockProductNames: List<String>.unmodifiable(negative),
    );
  }

  /// Voids a committed receiving invoice by creating a new immutable
  /// `purchaseVoids/{id}` document, writing reverse `PURCHASE_RETURN`
  /// movements (`-baseQuantityMilli`), and enqueueing one `sync_outbox` row
  /// atomically in ONE Drift transaction (`AGENTS.md` Rule #7, `TAS2-20`).
  ///
  /// The original `purchases` row is NEVER modified or deleted.
  /// - Performs the duplicate-void check, product lookup, negative-stock check,
  ///   reverse movements, outbox insert, and `purchase_voids` insert inside ONE
  ///   Drift transaction so concurrent sales or errors leave zero side effects.
  /// - Missing/deleted products are treated as NOT allowing negative stock
  ///   (rejected when available stock is insufficient).
  /// - Moving weighted-average `products.costPrice` stays unchanged on void by
  ///   design (`core-schema §5.3`: only inbound `PURCHASE`/`OPENING` receipts
  ///   recalculate `costPrice` so COGS booked on intervening sales remains
  ///   consistent and backing out partial stock cannot produce negative costs);
  ///   the reverse `PURCHASE_RETURN` movements carry the purchase's original
  ///   `unitCost`.
  Future<CommittedPurchaseVoid> voidPurchase({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required String purchaseId,
    required String reason,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (!isValidUlid(purchaseId)) {
      throw const PurchaseException('معرّف فاتورة الاستلام غير صالح.');
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const PurchaseException('سبب إلغاء فاتورة الاستلام مطلوب.');
    }

    final voidDoc = await _db.transaction<CommittedPurchaseVoid>(() async {
      final purchaseRow = await (_db.select(
        _db.purchases,
      )..where((t) => t.id.equals(purchaseId))).getSingleOrNull();
      if (purchaseRow == null || purchaseRow.branchId != branchId) {
        throw const PurchaseException(
          'فاتورة الاستلام غير موجودة في هذا الفرع.',
        );
      }
      final existingVoid = await (_db.select(
        _db.purchaseVoids,
      )..where((t) => t.purchaseId.equals(purchaseId))).getSingleOrNull();
      if (existingVoid != null) {
        throw const PurchaseException('تم إلغاء فاتورة الاستلام هذه بالفعل.');
      }
      final existingReturn =
          await (_db.select(_db.purchaseReturns)
                ..where(
                  (t) =>
                      t.purchaseId.equals(purchaseId) &
                      t.syncStatus.isNotIn(_rejectedSyncStatuses),
                )
                ..limit(1))
              .getSingleOrNull();
      if (existingReturn != null) {
        throw const PurchaseException(
          'لا يمكن إلغاء الفاتورة بعد تسجيل مرتجع مشتريات عليها.',
        );
      }

      final purchase = _mapPurchaseRow(purchaseRow);
      final trackedProductIds = purchase.lines
          .where((l) => l.trackStock)
          .map((l) => l.productId)
          .toSet()
          .toList();
      final productRows = trackedProductIds.isEmpty
          ? const <ProductRow>[]
          : await (_db.select(
              _db.products,
            )..where((t) => t.id.isIn(trackedProductIds))).get();
      final productsById = <String, ProductRow>{
        for (final p in productRows) p.id: p,
      };

      // Aggregate reversed base quantities per product to enforce
      // `allowNegativeStock` accurately inside the same transaction as the
      // reverse stock movements (missing product => disallow negative stock).
      final neededByProduct = <String, int>{};
      final nameByProduct = <String, String>{};
      for (final line in purchase.lines) {
        if (!line.trackStock) continue;
        neededByProduct[line.productId] =
            (neededByProduct[line.productId] ?? 0) + line.baseQuantityMilli;
        nameByProduct[line.productId] = line.productName;
      }

      final negativeProductIds = <String>[];
      for (final entry in neededByProduct.entries) {
        final available = await _stockReader.available(
          branchId: branchId,
          productId: entry.key,
        );
        if (available < entry.value) {
          final allowNeg = productsById[entry.key]?.allowNegativeStock ?? false;
          if (!allowNeg) {
            throw PurchaseException(
              'لا يمكن إلغاء الفاتورة لأن جزءاً من كمية '
              '"${nameByProduct[entry.key]}" تم بيعه والرصيد السالب غير مسموح.',
            );
          }
          negativeProductIds.add(entry.key);
        }
      }

      final voidLines = <PurchaseVoidLineSnapshot>[
        for (final line in purchase.lines)
          PurchaseVoidLineSnapshot(
            lineNo: line.lineNo,
            productId: line.productId,
            productName: line.productName,
            productUnitId: line.productUnitId,
            unitName: line.unitName,
            unitFactorMilli: line.unitFactorMilli,
            quantityMilli: line.quantityMilli,
            baseQuantityMilli: line.baseQuantityMilli,
            unitCost: line.unitCost,
            lineTotal: line.lineTotal,
            trackStock: line.trackStock,
          ),
      ];
      final movements = <LocalMovementInput>[
        for (final line in voidLines)
          if (line.trackStock)
            LocalMovementInput(
              productId: line.productId,
              quantityMilli: -line.baseQuantityMilli,
              sourceType: StockMovementSourceType.purchaseReturn.code,
              lineNo: line.lineNo,
            ),
      ];

      final voidLinesJsonList = [for (final l in voidLines) l.toJson()];
      final encodedVoidLines = jsonEncode(voidLinesJsonList);

      final committed = await _committer.commit<CommittedPurchaseVoid>(
        docType: 'purchase_void',
        collection: 'purchaseVoids',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        movements: movements,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'purchaseId': purchase.id,
          'purchaseNo': purchase.purchaseNo,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'supplierId': purchase.supplierId,
          'supplierName': purchase.supplierName,
          'paymentMethod': purchase.paymentMethod.code,
          'reason': cleanReason,
          'total': purchase.total,
          'lines': voidLinesJsonList,
        },
        writeDocument: (meta) async {
          await _db
              .into(_db.purchaseVoids)
              .insert(
                PurchaseVoidsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  purchaseId: purchase.id,
                  purchaseNo: purchase.purchaseNo,
                  supplierId: Value(purchase.supplierId),
                  supplierName: purchase.supplierName,
                  reason: cleanReason,
                  total: purchase.total,
                  linesJson: encodedVoidLines,
                  lineCount: voidLines.length,
                ),
              );

          return CommittedPurchaseVoid(
            id: meta.id,
            purchaseId: purchase.id,
            purchaseNo: purchase.purchaseNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            supplierId: purchase.supplierId,
            supplierName: purchase.supplierName,
            reason: cleanReason,
            total: purchase.total,
            lines: List<PurchaseVoidLineSnapshot>.unmodifiable(voidLines),
            syncStatus: 'pending',
            negativeStockProductIds: List<String>.unmodifiable(
              negativeProductIds,
            ),
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return voidDoc;
  }

  /// Loads one committed purchase void by ID, or `null` if not found.
  Future<CommittedPurchaseVoid?> getPurchaseVoidById(String voidId) async {
    final row = await (_db.select(
      _db.purchaseVoids,
    )..where((t) => t.id.equals(voidId))).getSingleOrNull();
    return row == null ? null : _mapPurchaseVoidRow(row);
  }

  /// Loads the void document for [purchaseId], or `null` if still active.
  Future<CommittedPurchaseVoid?> getVoidForPurchase(String purchaseId) async {
    final row = await (_db.select(
      _db.purchaseVoids,
    )..where((t) => t.purchaseId.equals(purchaseId))).getSingleOrNull();
    return row == null ? null : _mapPurchaseVoidRow(row);
  }

  // ---------------------------------------------------------------------------
  // Supplier purchase returns (`purchaseReturns/{id}`, TAS2-43)
  // ---------------------------------------------------------------------------

  static const List<String> _rejectedSyncStatuses = <String>[
    'failed',
    'poison',
  ];

  Future<List<PurchaseReturnRow>> _activeReturnsForPurchase(String purchaseId) {
    return (_db.select(_db.purchaseReturns)..where(
          (t) =>
              t.purchaseId.equals(purchaseId) &
              t.syncStatus.isNotIn(_rejectedSyncStatuses),
        ))
        .get();
  }

  /// Returns cumulative already-returned quantities and net/tax amounts keyed
  /// by original `lineNo` across active (non-`failed`, non-`poison`)
  /// `purchase_returns` for [purchaseId].
  Future<Map<int, PurchaseLineReturnProgress>> getReturnedProgressByLine(
    String purchaseId,
  ) async {
    final rows = await _activeReturnsForPurchase(purchaseId);
    return _sumReturnedProgressByLine(rows);
  }

  /// Returns cumulative already-returned base quantities (`*Milli`) keyed by
  /// original `lineNo` across all committed `purchase_returns` for
  /// [purchaseId].
  Future<Map<int, int>> getReturnedBaseQtyByLine(String purchaseId) async {
    final progress = await getReturnedProgressByLine(purchaseId);
    return <int, int>{
      for (final entry in progress.entries)
        entry.key: entry.value.baseQuantityMilli,
    };
  }

  /// Loads all committed supplier returns for [purchaseId], newest first,
  /// joined with `sync_outbox` so server-rejected returns expose their reason.
  Future<List<CommittedPurchaseReturn>> getReturnsForPurchase(
    String purchaseId,
  ) async {
    final rows = await _returnsWithOutboxQuery(purchaseId).get();
    return List<CommittedPurchaseReturn>.unmodifiable([
      for (final r in rows)
        _mapPurchaseReturnRow(
          r.readTable(_db.purchaseReturns),
          syncErrorReason: r.readTableOrNull(_db.syncOutbox)?.lastError,
        ),
    ]);
  }

  /// Watches committed supplier returns for [purchaseId], newest first,
  /// joined with `sync_outbox` so server-rejected returns surface immediately.
  Stream<List<CommittedPurchaseReturn>> watchReturnsForPurchase(
    String purchaseId,
  ) {
    return _returnsWithOutboxQuery(purchaseId).watch().map(
      (rows) => List<CommittedPurchaseReturn>.unmodifiable([
        for (final r in rows)
          _mapPurchaseReturnRow(
            r.readTable(_db.purchaseReturns),
            syncErrorReason: r.readTableOrNull(_db.syncOutbox)?.lastError,
          ),
      ]),
    );
  }

  JoinedSelectStatement<HasResultSet, dynamic> _returnsWithOutboxQuery(
    String purchaseId,
  ) {
    return _db.select(_db.purchaseReturns).join(<Join<HasResultSet, Object?>>[
        leftOuterJoin(
          _db.syncOutbox,
          _db.syncOutbox.collection.equals('purchaseReturns') &
              _db.syncOutbox.docId.equalsExp(_db.purchaseReturns.id),
        ),
      ])
      ..where(_db.purchaseReturns.purchaseId.equals(purchaseId))
      ..orderBy(<OrderingTerm>[
        OrderingTerm.desc(_db.purchaseReturns.deviceTime),
      ]);
  }

  /// Loads one committed supplier purchase return by ID, or `null` if absent.
  Future<CommittedPurchaseReturn?> getPurchaseReturnById(
    String returnId,
  ) async {
    final row = await (_db.select(
      _db.purchaseReturns,
    )..where((t) => t.id.equals(returnId))).getSingleOrNull();
    if (row == null) return null;
    final outboxRow =
        await (_db.select(_db.syncOutbox)..where(
              (t) =>
                  t.collection.equals('purchaseReturns') &
                  t.docId.equals(returnId),
            ))
            .getSingleOrNull();
    return _mapPurchaseReturnRow(row, syncErrorReason: outboxRow?.lastError);
  }

  /// Pre-checks stock availability and eligibility before committing a
  /// supplier return (`TAS2-43`).
  Future<PurchaseReturnPrecheck> precheckPurchaseReturn({
    required String branchId,
    required String purchaseId,
    required List<PurchaseReturnLineInput> lines,
  }) async {
    final purchase = await getPurchaseById(purchaseId);
    if (purchase == null || purchase.branchId != branchId) {
      throw const PurchaseException('فاتورة الاستلام غير موجودة في هذا الفرع.');
    }
    if (purchase.isVoided) {
      return const PurchaseReturnPrecheck(
        purchaseVoided: true,
        blockedProductNames: <String>[],
        negativeStockProductNames: <String>[],
      );
    }

    final origByLineNo = <int, PurchaseLineSnapshot>{
      for (final l in purchase.lines) l.lineNo: l,
    };
    final trackedProductIds = <String>{};
    final neededByProduct = <String, int>{};
    final nameByProduct = <String, String>{};
    for (final input in lines) {
      if (input.quantityMilli <= 0) continue;
      final orig = origByLineNo[input.lineNo];
      if (orig == null || !orig.trackStock) continue;
      final baseQty = computeBaseQuantityMilli(
        quantityMilli: input.quantityMilli,
        unitFactorMilli: orig.unitFactorMilli,
      );
      trackedProductIds.add(orig.productId);
      neededByProduct[orig.productId] =
          (neededByProduct[orig.productId] ?? 0) + baseQty;
      nameByProduct[orig.productId] = orig.productName;
    }

    final productRows = trackedProductIds.isEmpty
        ? const <ProductRow>[]
        : await (_db.select(
            _db.products,
          )..where((t) => t.id.isIn(trackedProductIds.toList()))).get();
    final productsById = <String, ProductRow>{
      for (final p in productRows) p.id: p,
    };

    final blocked = <String>[];
    final negative = <String>[];
    for (final entry in neededByProduct.entries) {
      final available = await _stockReader.available(
        branchId: branchId,
        productId: entry.key,
      );
      if (available < entry.value) {
        final allowNeg = productsById[entry.key]?.allowNegativeStock ?? false;
        final label = nameByProduct[entry.key] ?? entry.key;
        if (allowNeg) {
          negative.add(label);
        } else {
          blocked.add(label);
        }
      }
    }

    return PurchaseReturnPrecheck(
      purchaseVoided: false,
      blockedProductNames: List<String>.unmodifiable(blocked),
      negativeStockProductNames: List<String>.unmodifiable(negative),
    );
  }

  /// Commits an immutable supplier purchase return (`purchaseReturns/{id}`),
  /// writes outbound `PURCHASE_RETURN` rows (`-baseQuantityMilli`) at the
  /// original purchase line's `unitCost`, and enqueues one `sync_outbox` row
  /// atomically in ONE Drift transaction (`AGENTS.md` Rules #7 & #8,
  /// `TAS2-43`).
  ///
  /// - Supports partial or full returns across multiple return documents as
  ///   long as cumulative returned quantity per line does not exceed the
  ///   original purchased quantity.
  /// - Performs purchase lookup, void check, cumulative quantity check,
  ///   negative-stock check (missing product => `allowNegativeStock == false`),
  ///   outbound movements, outbox insert, and `purchase_returns` insert inside
  ///   ONE Drift transaction.
  /// - Moving weighted-average `products.costPrice` stays unchanged by design
  ///   (`core-schema §5.3`); when `paymentMethod == 'credit'` and
  ///   `supplierId != null`, the cloud projector posts `accountEntries` and
  ///   reduces the supplier payable in `partyBalances/supplier_<id>`.
  Future<CommittedPurchaseReturn> commitPurchaseReturn({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required String purchaseId,
    required String reason,
    required List<PurchaseReturnLineInput> lines,
    String returnPrefix = 'PRN',
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (!isValidUlid(purchaseId)) {
      throw const PurchaseException('معرّف فاتورة الاستلام غير صالح.');
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const PurchaseException('سبب مرتجع المشتريات مطلوب.');
    }
    final nonZeroInputs = lines.where((l) => l.quantityMilli > 0).toList();
    if (nonZeroInputs.isEmpty) {
      throw const PurchaseException('حدد صنفاً واحداً على الأقل لإرجاعه.');
    }

    final returnDoc = await _db.transaction<CommittedPurchaseReturn>(() async {
      final purchaseRow = await (_db.select(
        _db.purchases,
      )..where((t) => t.id.equals(purchaseId))).getSingleOrNull();
      if (purchaseRow == null || purchaseRow.branchId != branchId) {
        throw const PurchaseException(
          'فاتورة الاستلام غير موجودة في هذا الفرع.',
        );
      }
      final existingVoid = await (_db.select(
        _db.purchaseVoids,
      )..where((t) => t.purchaseId.equals(purchaseId))).getSingleOrNull();
      if (existingVoid != null) {
        throw const PurchaseException(
          'لا يمكن عمل مرتجع على فاتورة استلام ملغاة.',
        );
      }

      final purchase = _mapPurchaseRow(purchaseRow);
      final pricesIncludeVat = inferPurchasePricesIncludeVat(purchase.lines);
      final origByLineNo = <int, PurchaseLineSnapshot>{
        for (final l in purchase.lines) l.lineNo: l,
      };
      final priorReturns = await _activeReturnsForPurchase(purchaseId);
      final priorProgressByLine = _sumReturnedProgressByLine(priorReturns);

      final seenLineNos = <int>{};
      final returnLines = <PurchaseReturnLineSnapshot>[];
      var subTotal = 0;
      var tax = 0;
      var total = 0;

      for (final input in nonZeroInputs) {
        if (!seenLineNos.add(input.lineNo)) {
          throw const PurchaseException('لا يمكن تكرار نفس السطر في المرتجع.');
        }
        final orig = origByLineNo[input.lineNo];
        if (orig == null) {
          throw const PurchaseException(
            'أحد الأصناف المختارة غير موجود في فاتورة الاستلام الأصلية.',
          );
        }
        final prior =
            priorProgressByLine[orig.lineNo] ??
            const PurchaseLineReturnProgress();
        final remainingBase = orig.baseQuantityMilli - prior.baseQuantityMilli;
        final requestedBase = computeBaseQuantityMilli(
          quantityMilli: input.quantityMilli,
          unitFactorMilli: orig.unitFactorMilli,
        );
        if (requestedBase > remainingBase) {
          throw PurchaseException(
            'الكمية المرتجعة لصنف "${orig.productName}" تتجاوز الكمية '
            'المتبقية في الفاتورة.',
          );
        }
        final snapshot = computeProRataReturnLine(
          originalLine: orig,
          quantityMilli: input.quantityMilli,
          pricesIncludeVat: pricesIncludeVat,
          prior: prior,
        );
        returnLines.add(snapshot);
        subTotal += snapshot.lineNet;
        tax += snapshot.lineTax;
        total += snapshot.lineTotal;
      }

      final trackedProductIds = returnLines
          .where((l) => l.trackStock)
          .map((l) => l.productId)
          .toSet()
          .toList();
      final productRows = trackedProductIds.isEmpty
          ? const <ProductRow>[]
          : await (_db.select(
              _db.products,
            )..where((t) => t.id.isIn(trackedProductIds))).get();
      final productsById = <String, ProductRow>{
        for (final p in productRows) p.id: p,
      };

      final neededByProduct = <String, int>{};
      final nameByProduct = <String, String>{};
      for (final line in returnLines) {
        if (!line.trackStock) continue;
        neededByProduct[line.productId] =
            (neededByProduct[line.productId] ?? 0) + line.baseQuantityMilli;
        nameByProduct[line.productId] = line.productName;
      }

      final negativeProductIds = <String>[];
      for (final entry in neededByProduct.entries) {
        final available = await _stockReader.available(
          branchId: branchId,
          productId: entry.key,
        );
        if (available < entry.value) {
          final allowNeg = productsById[entry.key]?.allowNegativeStock ?? false;
          if (!allowNeg) {
            throw PurchaseException(
              'لا يمكن إرجاع "${nameByProduct[entry.key]}" لعدم توفر '
              'رصيد كافٍ والرصيد السالب غير مسموح.',
            );
          }
          negativeProductIds.add(entry.key);
        }
      }

      final movements = <LocalMovementInput>[
        for (final line in returnLines)
          if (line.trackStock)
            LocalMovementInput(
              productId: line.productId,
              quantityMilli: -line.baseQuantityMilli,
              sourceType: StockMovementSourceType.purchaseReturn.code,
              lineNo: line.lineNo,
            ),
      ];

      final returnLinesJsonList = [for (final l in returnLines) l.toJson()];
      final encodedReturnLines = jsonEncode(returnLinesJsonList);
      final cleanPrefix = returnPrefix.trim().isEmpty
          ? 'PRN'
          : returnPrefix.trim();

      final committed = await _committer.commit<CommittedPurchaseReturn>(
        docType: 'purchase_return',
        collection: 'purchaseReturns',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        movements: movements,
        buildPayload: (env) {
          final returnNo = _formatPurchaseNo(cleanPrefix, env.deviceSeq);
          return <String, Object?>{
            'id': env.id,
            'returnNo': returnNo,
            'purchaseId': purchase.id,
            'purchaseNo': purchase.purchaseNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'supplierId': purchase.supplierId,
            'supplierName': purchase.supplierName,
            'paymentMethod': purchase.paymentMethod.code,
            'pricesIncludeVat': pricesIncludeVat,
            'reason': cleanReason,
            'subTotal': subTotal,
            'tax': tax,
            'total': total,
            'lines': returnLinesJsonList,
          };
        },
        writeDocument: (meta) async {
          final returnNo = _formatPurchaseNo(cleanPrefix, meta.deviceSeq);
          await _db
              .into(_db.purchaseReturns)
              .insert(
                PurchaseReturnsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  returnNo: returnNo,
                  purchaseId: purchase.id,
                  purchaseNo: purchase.purchaseNo,
                  supplierId: Value(purchase.supplierId),
                  supplierName: purchase.supplierName,
                  paymentMethod: Value(purchase.paymentMethod.code),
                  pricesIncludeVat: Value(pricesIncludeVat),
                  reason: cleanReason,
                  subTotal: subTotal,
                  tax: Value(tax),
                  total: total,
                  linesJson: encodedReturnLines,
                  lineCount: returnLines.length,
                ),
              );

          return CommittedPurchaseReturn(
            id: meta.id,
            returnNo: returnNo,
            purchaseId: purchase.id,
            purchaseNo: purchase.purchaseNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            supplierId: purchase.supplierId,
            supplierName: purchase.supplierName,
            paymentMethod: purchase.paymentMethod,
            pricesIncludeVat: pricesIncludeVat,
            reason: cleanReason,
            subTotal: subTotal,
            tax: tax,
            total: total,
            lines: List<PurchaseReturnLineSnapshot>.unmodifiable(returnLines),
            syncStatus: 'pending',
            negativeStockProductIds: List<String>.unmodifiable(
              negativeProductIds,
            ),
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return returnDoc;
  }

  /// Loads one committed purchase invoice by ID (with derived void status),
  /// or `null` if not found.
  Future<CommittedPurchase?> getPurchaseById(String purchaseId) async {
    final row = await (_db.select(
      _db.purchases,
    )..where((t) => t.id.equals(purchaseId))).getSingleOrNull();
    if (row == null) return null;
    final voidRow = await (_db.select(
      _db.purchaseVoids,
    )..where((t) => t.purchaseId.equals(purchaseId))).getSingleOrNull();
    return _mapPurchaseRow(row, voidRow: voidRow);
  }

  /// Watches recent committed receiving invoices for [branchId], joining
  /// `purchase_voids` so voided invoices immediately show as cancelled without
  /// ever mutating `purchases`.
  Stream<List<CommittedPurchase>> watchRecentPurchases({
    required String branchId,
    int limit = 50,
  }) {
    final query =
        _db.select(_db.purchases).join(<Join<HasResultSet, Object?>>[
            leftOuterJoin(
              _db.purchaseVoids,
              _db.purchaseVoids.purchaseId.equalsExp(_db.purchases.id),
            ),
          ])
          ..where(_db.purchases.branchId.equals(branchId))
          ..orderBy(<OrderingTerm>[OrderingTerm.desc(_db.purchases.deviceTime)])
          ..limit(limit);
    return query.watch().map(
      (rows) => List<CommittedPurchase>.unmodifiable([
        for (final r in rows)
          _mapPurchaseRow(
            r.readTable(_db.purchases),
            voidRow: r.readTableOrNull(_db.purchaseVoids),
          ),
      ]),
    );
  }

  // ---------------------------------------------------------------------------
  // Local-only mutable receiving drafts (NEVER sync — AGENTS.md Rule #7)
  // ---------------------------------------------------------------------------

  Future<PurchaseDraft> saveDraft({
    required String branchId,
    required String createdBy,
    required List<PurchaseDraftLine> lines,
    String? draftId,
    String? supplierId,
    String supplierName = '',
    String? supplierInvoiceNo,
    PurchasePaymentMethod paymentMethod = PurchasePaymentMethod.cash,
    int invoiceDiscount = 0,
    String? notes,
  }) async {
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final id = (draftId != null && draftId.isNotEmpty) ? draftId : _ulid.next();
    final existing = await (_db.select(
      _db.purchaseDrafts,
    )..where((t) => t.id.equals(id))).getSingleOrNull();

    final cleanSupplierId = _cleanOptional(supplierId);
    final cleanSupplierInvoiceNo = _cleanOptional(supplierInvoiceNo);
    final cleanNotes = _cleanOptional(notes);
    final encodedLines = jsonEncode([for (final l in lines) l.toJson()]);

    await _db
        .into(_db.purchaseDrafts)
        .insertOnConflictUpdate(
          PurchaseDraftsCompanion.insert(
            id: id,
            branchId: branchId,
            supplierId: Value(cleanSupplierId),
            supplierName: Value(supplierName.trim()),
            supplierInvoiceNo: Value(cleanSupplierInvoiceNo),
            paymentMethod: Value(paymentMethod.code),
            invoiceDiscount: Value(invoiceDiscount < 0 ? 0 : invoiceDiscount),
            notes: Value(cleanNotes),
            createdBy: existing?.createdBy ?? createdBy,
            createdAt: existing?.createdAt ?? nowMs,
            updatedAt: nowMs,
            linesJson: Value(encodedLines),
          ),
        );

    return PurchaseDraft(
      id: id,
      branchId: branchId,
      supplierId: cleanSupplierId,
      supplierName: supplierName.trim(),
      supplierInvoiceNo: cleanSupplierInvoiceNo,
      paymentMethod: paymentMethod,
      invoiceDiscount: invoiceDiscount < 0 ? 0 : invoiceDiscount,
      notes: cleanNotes,
      createdBy: existing?.createdBy ?? createdBy,
      createdAtMs: existing?.createdAt ?? nowMs,
      updatedAtMs: nowMs,
      lines: List<PurchaseDraftLine>.unmodifiable(lines),
    );
  }

  Future<PurchaseDraft?> loadDraft(String draftId) async {
    final row = await (_db.select(
      _db.purchaseDrafts,
    )..where((t) => t.id.equals(draftId))).getSingleOrNull();
    return row == null ? null : _mapDraftRow(row);
  }

  Future<List<PurchaseDraft>> listDrafts({required String branchId}) async {
    final rows =
        await (_db.select(_db.purchaseDrafts)
              ..where((t) => t.branchId.equals(branchId))
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();
    return List<PurchaseDraft>.unmodifiable(rows.map(_mapDraftRow));
  }

  Future<void> deleteDraft(String draftId) async {
    await (_db.delete(
      _db.purchaseDrafts,
    )..where((t) => t.id.equals(draftId))).go();
  }

  static CommittedPurchase _mapPurchaseRow(
    PurchaseRow row, {
    PurchaseVoidRow? voidRow,
  }) {
    final rawList = jsonDecode(row.linesJson) as List<dynamic>;
    final lines = <PurchaseLineSnapshot>[
      for (final entry in rawList)
        PurchaseLineSnapshot.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    return CommittedPurchase(
      id: row.id,
      purchaseNo: row.purchaseNo,
      branchId: row.branchId,
      deviceId: row.deviceId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      supplierId: row.supplierId,
      supplierName: row.supplierName,
      supplierInvoiceNo: row.supplierInvoiceNo,
      paymentMethod: PurchasePaymentMethod.parse(row.paymentMethod),
      subTotal: row.subTotal,
      discount: row.discount,
      tax: row.tax,
      total: row.total,
      notes: row.notes,
      lines: List<PurchaseLineSnapshot>.unmodifiable(lines),
      syncStatus: row.syncStatus,
      voidId: voidRow?.id,
      voidReason: voidRow?.reason,
      voidedAtMs: voidRow?.deviceTime,
    );
  }

  static CommittedPurchaseVoid _mapPurchaseVoidRow(PurchaseVoidRow row) {
    final rawList = jsonDecode(row.linesJson) as List<dynamic>;
    final lines = <PurchaseVoidLineSnapshot>[
      for (final entry in rawList)
        PurchaseVoidLineSnapshot.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    return CommittedPurchaseVoid(
      id: row.id,
      purchaseId: row.purchaseId,
      purchaseNo: row.purchaseNo,
      branchId: row.branchId,
      deviceId: row.deviceId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      supplierId: row.supplierId,
      supplierName: row.supplierName,
      reason: row.reason,
      total: row.total,
      lines: List<PurchaseVoidLineSnapshot>.unmodifiable(lines),
      syncStatus: row.syncStatus,
    );
  }

  static CommittedPurchaseReturn _mapPurchaseReturnRow(
    PurchaseReturnRow row, {
    String? syncErrorReason,
  }) {
    final rawList = jsonDecode(row.linesJson) as List<dynamic>;
    final lines = <PurchaseReturnLineSnapshot>[
      for (final entry in rawList)
        PurchaseReturnLineSnapshot.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    return CommittedPurchaseReturn(
      id: row.id,
      returnNo: row.returnNo,
      purchaseId: row.purchaseId,
      purchaseNo: row.purchaseNo,
      branchId: row.branchId,
      deviceId: row.deviceId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      supplierId: row.supplierId,
      supplierName: row.supplierName,
      paymentMethod: PurchasePaymentMethod.parse(row.paymentMethod),
      pricesIncludeVat: row.pricesIncludeVat,
      reason: row.reason,
      subTotal: row.subTotal,
      tax: row.tax,
      total: row.total,
      lines: List<PurchaseReturnLineSnapshot>.unmodifiable(lines),
      syncStatus: row.syncStatus,
      syncErrorReason: syncErrorReason,
    );
  }

  static Map<int, PurchaseLineReturnProgress> _sumReturnedProgressByLine(
    List<PurchaseReturnRow> rows,
  ) {
    final baseByLine = <int, int>{};
    final netByLine = <int, int>{};
    final taxByLine = <int, int>{};
    for (final row in rows) {
      final rawList = jsonDecode(row.linesJson) as List<dynamic>;
      for (final entry in rawList) {
        final map = (entry as Map<Object?, Object?>).cast<String, Object?>();
        final lineNo = (map['lineNo']! as num).toInt();
        final baseQty = (map['baseQuantityMilli']! as num).toInt();
        final lineNet = (map['lineNet'] as num?)?.toInt() ?? 0;
        final lineTax = (map['lineTax'] as num?)?.toInt() ?? 0;
        baseByLine[lineNo] = (baseByLine[lineNo] ?? 0) + baseQty;
        netByLine[lineNo] = (netByLine[lineNo] ?? 0) + lineNet;
        taxByLine[lineNo] = (taxByLine[lineNo] ?? 0) + lineTax;
      }
    }
    return <int, PurchaseLineReturnProgress>{
      for (final lineNo in baseByLine.keys)
        lineNo: PurchaseLineReturnProgress(
          baseQuantityMilli: baseByLine[lineNo] ?? 0,
          netPiastres: netByLine[lineNo] ?? 0,
          taxPiastres: taxByLine[lineNo] ?? 0,
        ),
    };
  }

  static PurchaseDraft _mapDraftRow(PurchaseDraftRow row) {
    final rawList = jsonDecode(row.linesJson) as List<dynamic>;
    final lines = <PurchaseDraftLine>[
      for (final entry in rawList)
        PurchaseDraftLine.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    return PurchaseDraft(
      id: row.id,
      branchId: row.branchId,
      supplierId: row.supplierId,
      supplierName: row.supplierName,
      supplierInvoiceNo: row.supplierInvoiceNo,
      paymentMethod: PurchasePaymentMethod.parse(row.paymentMethod),
      invoiceDiscount: row.invoiceDiscount,
      notes: row.notes,
      createdBy: row.createdBy,
      createdAtMs: row.createdAt,
      updatedAtMs: row.updatedAt,
      lines: List<PurchaseDraftLine>.unmodifiable(lines),
    );
  }

  static String _formatPurchaseNo(String prefix, int deviceSeq) {
    final padded = deviceSeq.toString().padLeft(5, '0');
    return '$prefix-$padded';
  }

  static String? _cleanOptional(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static void _requireActorAndBranch({
    required String branchId,
    required String deviceId,
    required String createdBy,
  }) {
    if (!isValidUlid(branchId)) {
      throw const PurchaseException('معرّف الفرع غير صالح.');
    }
    if (!isValidUlid(deviceId)) {
      throw const PurchaseException('معرّف الجهاز غير صالح.');
    }
    if (!isValidUlid(createdBy)) {
      throw const PurchaseException('معرّف الموظف غير صالح.');
    }
  }
}

class _ResolvedPurchaseLine {
  const new({
    required this.lineNo,
    required this.product,
    required this.productUnitId,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.baseQuantityMilli,
    required this.purchaseUnitCost,
    required this.lineDiscount,
    required this.vatRateBp,
  });

  final int lineNo;
  final ProductRow product;
  final String? productUnitId;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int baseQuantityMilli;
  final int purchaseUnitCost;
  final int lineDiscount;
  final int vatRateBp;
}
