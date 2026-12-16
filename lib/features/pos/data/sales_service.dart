import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/pricing/price_resolver.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/offer_engine.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';

/// Offline-first POS sales & void service (`core-schema §1.4`, `§1.6`, `§1.7`,
/// `§5.1`, `§5.4`, `sync-strategy §2`, `docs/plan/steps/11-pos-shifts.md`,
/// `TAS2-21`).
///
/// Architectural guarantees:
/// - **Single atomic Drift transaction:** every sale writes the immutable
///   `sales` row, outbound `SALE` rows (`-baseQuantityMilli`) in
///   `local_stock_movements`, and one `sync_outbox` row atomically via
///   [DocumentCommitter.commit]. If ANY line fails validation or stock checks,
///   the entire invoice rolls back with zero side effects.
/// - **Snapshots (`AGENTS.md` Rule #11):** captures `productName`, `unitName`,
///   `unitFactorMilli`, `unitPrice`, `unitCost` (base-unit cost), `costPrice`
///   (sale-unit cost), `vatRateBp`, ETA item/tax codes, and buyer snapshot at
///   commit time so later catalog edits never alter historical invoices.
/// - **Monotonic invoice numbering (`sync-strategy §2.1`):** formats
///   `{prefix}-{yyyyMMdd}-{seq}` where `seq` is the monotonic device sequence
///   that never resets per day.
/// - **Role enforcement (client + server):** `cashier` may sell at catalog
///   prices, but can NEVER apply line/invoice discounts, override prices, or
///   void/refund sales without an authorized manager `approvedBy`.
/// - **Immutable voids (`AGENTS.md` Rule #7):** voiding a sale NEVER modifies
///   or deletes `sales`; it commits a new immutable `sale_returns`
///   (`kind = 'void'`) document with positive `SALE_RETURN` stock movements
///   (when `restock == true`) and one `sync_outbox` row.
class SalesService {
  new(
    this._db, {
    DocumentCommitter? committer,
    StockReader? stockReader,
    Set<String> Function()? enabledModules,
    ScaleBarcodeConfig Function()? scaleBarcodeConfig,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _committer = committer ?? DocumentCommitter(_db, now: now),
       _stockReader = stockReader ?? StockReader(_db),
       _enabledModules = enabledModules ?? _defaultEnabledModules,
       _scaleBarcodeConfig = scaleBarcodeConfig ?? _defaultScaleBarcodeConfig;

  static Set<String> _defaultEnabledModules() => AppModule.all;

  static ScaleBarcodeConfig _defaultScaleBarcodeConfig() =>
      ScaleBarcodeConfig.defaultConfig;

  static const List<String> _rejectedSyncStatuses = <String>[
    'failed',
    'poison',
  ];

  final AppDatabase _db;
  final DateTime Function() _now;
  final DocumentCommitter _committer;
  final StockReader _stockReader;
  final Set<String> Function() _enabledModules;
  final ScaleBarcodeConfig Function() _scaleBarcodeConfig;

  /// Commits an immutable POS sale (`sales/{id}`), outbound `SALE` local stock
  /// movements, and one `sync_outbox` row inside ONE Drift transaction
  /// (`TAS2-21`).
  ///
  /// - Reads the device's reserved `invoice_prefix` from `sync_state`
  ///   (`SyncStateKeys.invoicePrefix`) inside the transaction and throws
  ///   `SaleException(code: 'missing_invoice_prefix')` if not activated.
  /// - [strictNoNegativeStock]: when `false` (default), enforces each
  ///   product's `allowNegativeStock` flag (`false` throws
  ///   [InsufficientStockException] and rolls back the entire invoice; `true`
  ///   commits and reports the product ID in
  ///   [CommittedSale.negativeStockProductIds]). Pass `true` to reject negative
  ///   stock even when a product has `allowNegativeStock == true` (never
  ///   weakens a product's `allowNegativeStock == false` rule).
  /// - [payments]: when `null`, defaults to a single exact cash payment of
  ///   `total` (`changeDue = 0`). When supplied, must be non-empty and cover
  ///   `total`.
  Future<CommittedSale> commitSale({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required List<SaleLineInput> lines,
    String? shiftId,
    String? customerId,
    List<SalePaymentInput>? payments,
    int invoiceDiscount = 0,
    String? approvedBy,
    String? notes,
    bool? pricesIncludeVat,
    int? defaultVatRateBp,
    bool strictNoNegativeStock = false,
    bool applyAutoOffers = true,
    bool blockOverCreditLimit = false,
    bool allowOverCreditLimit = false,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    final cleanShiftId = _cleanOptional(shiftId);
    if (cleanShiftId != null && !isValidUlid(cleanShiftId)) {
      throw const SaleException(
        'معرّف الوردية غير صالح.',
        code: 'invalid_shift',
      );
    }
    final cleanApprovedBy = _cleanOptional(approvedBy);
    if (cleanApprovedBy != null && !isValidUlid(cleanApprovedBy)) {
      throw const SaleException(
        'معرّف المدير الموافق غير صالح.',
        code: 'invalid_approver',
      );
    }
    if (lines.isEmpty) {
      throw const SaleException(
        'أضف صنفاً واحداً على الأقل في فاتورة البيع.',
        code: 'empty_lines',
      );
    }
    if (invoiceDiscount < 0) {
      throw const SaleException(
        'خصم الفاتورة لا يمكن أن يكون سالباً.',
        code: 'negative_discount',
      );
    }

    final cleanCustomerId = _cleanOptional(customerId) ?? kCashCustomerId;
    if (cleanCustomerId != kCashCustomerId && !isValidUlid(cleanCustomerId)) {
      throw const SaleException(
        'معرّف العميل غير صالح.',
        code: 'invalid_customer',
      );
    }

    final cleanNotes = _cleanOptional(notes);

    final saleDeviceTimeUtc = _now().toUtc();
    final saleDeviceTimeMs = saleDeviceTimeUtc.millisecondsSinceEpoch;

    final committedSale = await _db.transaction<CommittedSale>(() async {
      final cleanPrefix = await _readDeviceInvoicePrefix();
      // 1) Authorize actor (`pos.sell`) inside the transaction.
      final modules = _enabledModules();
      final actor = await _loadAuthorizedMember(
        memberId: createdBy,
        branchId: branchId,
      );
      if (!_memberHasPermission(actor, modules, AppPermission.posSell)) {
        throw const SaleException(
          'لا تملك صلاحية البيع وإصدار الفواتير.',
          code: 'pos_sell_forbidden',
        );
      }

      _AuthorizedMember? approver;
      if (cleanApprovedBy != null) {
        approver = await _loadAuthorizedMember(
          memberId: cleanApprovedBy,
          branchId: branchId,
        );
      }

      // 1b) Enforce an active, open shift on this device (`TAS2-35` AC #2).
      final resolvedShiftId = await _resolveOpenShiftId(
        explicitShiftId: cleanShiftId,
        branchId: branchId,
        deviceId: deviceId,
      );

      // 2) Resolve customer & buyer snapshot (defaults to Cash Customer).
      var resolvedCustomerName = kCashCustomerName;
      var resolvedCustomerCreditLimit = 0;
      var buyerSnapshot = const SaleBuyerSnapshot(
        buyerType: 'P',
        name: kCashCustomerName,
      );
      if (cleanCustomerId != kCashCustomerId) {
        final custRow =
            await (_db.select(_db.customers)..where(
                  (t) => t.id.equals(cleanCustomerId) & t.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (custRow == null || !custRow.isActive) {
          throw const SaleException(
            'العميل المحدد غير موجود أو غير نشط.',
            code: 'customer_not_found',
          );
        }
        resolvedCustomerName = custRow.name;
        resolvedCustomerCreditLimit = custRow.creditLimit;
        buyerSnapshot = SaleBuyerSnapshot(
          buyerType: custRow.buyerType,
          name: custRow.name,
          phone: custRow.phone.isEmpty ? null : custRow.phone,
          taxId: custRow.taxId,
          nationalId: custRow.nationalId,
          addressJson: custRow.addressJson,
        );
      } else {
        final cashRow =
            await (_db.select(_db.customers)..where(
                  (t) => t.id.equals(kCashCustomerId) & t.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (cashRow != null && cashRow.name.trim().isNotEmpty) {
          resolvedCustomerName = cashRow.name.trim();
          buyerSnapshot = SaleBuyerSnapshot(
            buyerType: cashRow.buyerType,
            name: resolvedCustomerName,
          );
        }
      }

      // 3) Resolve company VAT defaults (`core-schema §2.2`).
      final companyRow = await (_db.select(
        _db.company,
      )..limit(1)).getSingleOrNull();
      final effectivePricesIncludeVat =
          pricesIncludeVat ?? companyRow?.pricesIncludeVat ?? true;
      final effectiveDefaultVatBp =
          defaultVatRateBp ?? companyRow?.defaultVatRateBp ?? 1400;

      // 4) Load referenced products, base units, packaging units, and branch
      //    price overrides in batch queries.
      final productIds = lines.map((l) => l.productId).toSet().toList();
      final productRows =
          await (_db.select(_db.products)..where(
                (t) =>
                    t.id.isIn(productIds) &
                    t.deletedAt.isNull() &
                    t.isActive.equals(true),
              ))
              .get();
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

      final branchPriceRows = productIds.isEmpty
          ? const <ProductBranchPriceRow>[]
          : await (_db.select(_db.productBranchPrices)..where(
                  (t) =>
                      t.branchId.equals(branchId) &
                      t.productId.isIn(productIds) &
                      t.deletedAt.isNull(),
                ))
                .get();
      final branchBasePrices = <String, int>{};
      final branchUnitPrices = <String, int>{};
      for (final bp in branchPriceRows) {
        if (bp.productUnitId == null) {
          branchBasePrices[bp.productId] = bp.sellingPrice;
        } else {
          branchUnitPrices['${bp.productId}:${bp.productUnitId}'] =
              bp.sellingPrice;
        }
      }

      // 4b) Load active scheduled offers for this timestamp (`TAS2-38`).
      final activeOffers = applyAutoOffers
          ? [
              for (final row
                  in await (_db.select(_db.offers)..where(
                        (t) =>
                            t.deletedAt.isNull() &
                            t.isActive.equals(true) &
                            t.startsAt.isSmallerOrEqualValue(saleDeviceTimeMs) &
                            t.endsAt.isBiggerOrEqualValue(saleDeviceTimeMs),
                      ))
                      .get())
                ScheduledOffer.fromRow(row),
            ]
          : const <ScheduledOffer>[];

      // 5) Validate lines, resolve prices & snapshots, and check permissions.
      final resolvedLines = <_ResolvedSaleLine>[];
      final priceInputs = <LinePriceInput>[];
      var totalPreNet = 0;
      var totalGross = 0;
      var totalOfferDiscount = 0;
      var totalManualLineDiscounts = 0;
      var anyPriceOverridden = false;

      for (var i = 0; i < lines.length; i++) {
        final input = lines[i];
        if (input.quantityMilli <= 0) {
          throw const SaleException(
            'كمية البيع يجب أن تكون أكبر من صفر.',
            code: 'invalid_quantity',
          );
        }
        if (input.lineDiscount < 0) {
          throw const SaleException(
            'خصم السطر لا يمكن أن يكون سالباً.',
            code: 'negative_line_discount',
          );
        }
        if (input.unitPriceOverride != null && input.unitPriceOverride! < 0) {
          throw const SaleException(
            'سعر البيع لا يمكن أن يكون سالباً.',
            code: 'negative_unit_price',
          );
        }

        final product = productsById[input.productId];
        if (product == null) {
          throw const SaleException(
            'أحد الأصناف المحددة غير موجود أو غير نشط.',
            code: 'product_not_found',
          );
        }

        final baseUnit = baseUnitsById[product.baseUnitId];
        final requestedUnitId = _cleanOptional(input.productUnitId);
        String? resolvedUnitId;
        String resolvedUnitName;
        int resolvedFactorMilli;
        int? productUnitPrice;
        int? branchUnitPrice;

        if (requestedUnitId != null) {
          final pu = productUnitsById[requestedUnitId];
          if (pu == null || pu.productId != product.id) {
            throw const SaleException(
              'وحدة البيع المختارة غير تابعة لهذا الصنف.',
              code: 'invalid_product_unit',
            );
          }
          resolvedUnitId = pu.id;
          resolvedUnitName = pu.name;
          resolvedFactorMilli = pu.factorMilli;
          productUnitPrice = pu.sellingPrice;
          branchUnitPrice = branchUnitPrices['${product.id}:${pu.id}'];
        } else {
          resolvedUnitId = null;
          resolvedUnitName = baseUnit?.name ?? 'وحدة';
          resolvedFactorMilli = 1000;
        }

        final baseQtyMilli = roundMulDiv(
          input.quantityMilli,
          resolvedFactorMilli,
          1000,
        );
        if (baseQtyMilli <= 0) {
          throw const SaleException(
            'الكمية المحوّلة للوحدة الأساسية يجب أن تكون أكبر من صفر.',
            code: 'invalid_base_quantity',
          );
        }

        final catalogPrice = resolveProductPrice(
          companyBasePrice: product.sellingPrice,
          branchBasePrice: branchBasePrices[product.id],
          isPackagingUnit: resolvedUnitId != null,
          factorMilli: resolvedFactorMilli,
          productUnitPrice: productUnitPrice,
          branchUnitPrice: branchUnitPrice,
        ).pricePiastres;

        final cleanBarcode = _cleanOptional(input.barcode);
        int? validatedScaleLabelPrice;
        int? validatedScaleLabelCount;
        if (input.scaleLabelPricePiastres != null) {
          final labelPrice = input.scaleLabelPricePiastres!;
          final labelCount = input.scaleLabelCount ?? 1;
          if (labelPrice <= 0) {
            throw const SaleException(
              'سعر باركود الميزان يجب أن يكون أكبر من صفر.',
              code: 'invalid_scale_label_price',
            );
          }
          if (labelCount <= 0 || labelCount > 1000) {
            throw const SaleException(
              'عدد ملصقات الميزان غير صالح.',
              code: 'invalid_scale_label_count',
            );
          }
          if (input.unitPriceOverride != null) {
            throw const SaleException(
              'لا يمكن الجمع بين تعديل السعر وسعر باركود الميزان.',
              code: 'scale_label_price_override_conflict',
            );
          }
          if (!product.isWeighed) {
            throw const SaleException(
              'باركود الميزان السعري مسموح فقط للأصناف الموزونة.',
              code: 'scale_label_not_weighed',
            );
          }
          if (resolvedUnitId != null) {
            throw const SaleException(
              'باركود الميزان السعري يُطبّق على الوحدة الأساسية فقط.',
              code: 'scale_label_unit_not_allowed',
            );
          }
          if (cleanBarcode == null) {
            throw const SaleException(
              'باركود الميزان مطلوب للتحقق من سعر الملصق.',
              code: 'scale_label_missing_barcode',
            );
          }
          final baseCfg = _scaleBarcodeConfig();
          final priceCfg = ScaleBarcodeConfig(
            prefixes: baseCfg.prefixes,
            itemDigits: baseCfg.itemDigits,
            valueType: ScaleValueType.price,
            valueDigits: baseCfg.valueDigits,
            valueDecimals: baseCfg.valueType == ScaleValueType.price
                ? baseCfg.valueDecimals
                : 2,
            validateCheckDigit: baseCfg.validateCheckDigit,
          );
          final parsedScale = parseScaleBarcode(cleanBarcode, config: priceCfg);
          if (parsedScale == null ||
              parsedScale.pricePiastres == null ||
              parsedScale.pricePiastres! <= 0) {
            throw const SaleException(
              'باركود الميزان السعري غير صالح.',
              code: 'invalid_scale_label_barcode',
            );
          }
          if (parsedScale.pricePiastres! * labelCount != labelPrice) {
            throw const SaleException(
              'سعر ملصق الميزان لا يطابق الباركود الممسوح.',
              code: 'scale_label_price_mismatch',
            );
          }
          final barcodeRow =
              await (_db.select(_db.productBarcodes)..where(
                    (t) =>
                        t.barcode.equals(parsedScale.lookupBarcode) &
                        t.productId.equals(product.id) &
                        t.deletedAt.isNull(),
                  ))
                  .getSingleOrNull();
          if (barcodeRow == null) {
            throw const SaleException(
              'باركود الميزان غير مرتبط بهذا الصنف.',
              code: 'scale_label_barcode_mismatch',
            );
          }
          if (catalogPrice <= 0) {
            throw const SaleException(
              'سعر الكيلو للصنف غير مضبوط لحساب الوزن من باركود الميزان.',
              code: 'scale_label_zero_catalog_price',
            );
          }
          final rawUnitWeight = roundMulDiv(
            parsedScale.pricePiastres!,
            1000,
            catalogPrice,
          );
          final expectedUnitWeight = rawUnitWeight > 0 ? rawUnitWeight : 1;
          if (input.quantityMilli != expectedUnitWeight * labelCount) {
            throw const SaleException(
              'الوزن المحسوب لملصق الميزان غير متطابق.',
              code: 'scale_label_quantity_mismatch',
            );
          }
          validatedScaleLabelPrice = labelPrice;
          validatedScaleLabelCount = labelCount;
        }

        final effectiveUnitPrice = validatedScaleLabelPrice != null
            ? catalogPrice
            : (input.unitPriceOverride ?? catalogPrice);
        final isPriceOverridden =
            validatedScaleLabelPrice == null &&
            input.unitPriceOverride != null &&
            input.unitPriceOverride != catalogPrice;
        if (isPriceOverridden) {
          anyPriceOverridden = true;
        }

        final lineGross =
            validatedScaleLabelPrice ??
            roundMulDiv(effectiveUnitPrice, input.quantityMilli, 1000);
        final appliedOffer = activeOffers.isEmpty
            ? null
            : OfferEngine.evaluateBestOffer(
                offers: activeOffers,
                productId: product.id,
                categoryId: product.categoryId,
                unitPrice: effectiveUnitPrice,
                quantityMilli: input.quantityMilli,
                lineGross: lineGross,
                nowMs: saleDeviceTimeMs,
                branchId: branchId,
              );
        final offerDiscount = appliedOffer?.discountPiastres ?? 0;
        final combinedLineDiscount = offerDiscount + input.lineDiscount;
        if (combinedLineDiscount > lineGross) {
          throw const SaleException(
            'خصم السطر لا يمكن أن يتجاوز إجمالي السطر.',
            code: 'line_discount_exceeds_gross',
          );
        }
        totalGross += lineGross;
        totalOfferDiscount += offerDiscount;
        totalManualLineDiscounts += input.lineDiscount;
        totalPreNet += lineGross - combinedLineDiscount;

        final vatBp = product.vatRateBp ?? effectiveDefaultVatBp;
        if (vatBp < 0 || vatBp > 10000) {
          throw const SaleException(
            'نسبة الضريبة غير صالحة.',
            code: 'invalid_vat_rate',
          );
        }

        final baseUnitCost = product.costPrice;
        final saleUnitCost = roundMulDiv(
          baseUnitCost,
          resolvedFactorMilli,
          1000,
        );

        priceInputs.add(
          LinePriceInput(
            unitPrice: effectiveUnitPrice,
            quantityMilli: input.quantityMilli,
            lineDiscount: combinedLineDiscount,
            vatRateBp: vatBp,
            lineGrossOverride: validatedScaleLabelPrice,
          ),
        );
        resolvedLines.add(
          _ResolvedSaleLine(
            lineNo: i + 1,
            product: product,
            baseUnit: baseUnit,
            barcode: cleanBarcode,
            productUnitId: resolvedUnitId,
            scaleLabelPricePiastres: validatedScaleLabelPrice,
            scaleLabelCount: validatedScaleLabelCount,
            unitName: resolvedUnitName,
            unitFactorMilli: resolvedFactorMilli,
            quantityMilli: input.quantityMilli,
            baseQuantityMilli: baseQtyMilli,
            unitPrice: effectiveUnitPrice,
            unitCost: baseUnitCost,
            costPrice: saleUnitCost,
            priceOverridden: isPriceOverridden,
            lineDiscount: combinedLineDiscount,
            offerId: appliedOffer?.offerId,
            offerRevision: appliedOffer?.offerRevision,
            offerName: appliedOffer?.offerName,
            offerDiscount: offerDiscount,
            vatRateBp: vatBp,
          ),
        );
      }

      if (invoiceDiscount > totalPreNet) {
        throw const SaleException(
          'خصم الفاتورة لا يمكن أن يتجاوز صافي الفاتورة.',
          code: 'invoice_discount_exceeds_net',
        );
      }

      // 6) Enforce manual discount & price-override permissions (`TAS2-38`
      //    AC #4): scheduled automatic offers apply without `pos.discount`,
      //    while manual line/invoice discounts strictly enforce `pos.discount`
      //    and `role.maxDiscountBp` against the post-offer net subtotal.
      final totalManualDiscount = totalManualLineDiscounts + invoiceDiscount;
      if (totalManualDiscount > 0) {
        final manualBase = totalGross - totalOfferDiscount;
        final requestedBp = computeDiscountBp(
          subTotalPiastres: manualBase,
          discountPiastres: totalManualDiscount,
        );
        final actorAllowed = _memberHasDiscountPermission(
          actor,
          modules,
          requestedBp,
        );
        final approverAllowed =
            approver != null &&
            _memberHasDiscountPermission(approver, modules, requestedBp);
        if (!actorAllowed && !approverAllowed) {
          throw const SaleException(
            'لا تملك صلاحية عمل خصم على الفاتورة. يلزم موافقة المدير.',
            code: 'pos_discount_forbidden',
          );
        }
      }

      if (anyPriceOverridden) {
        final actorAllowed = _memberHasPermission(
          actor,
          modules,
          AppPermission.posPriceOverride,
        );
        final approverAllowed =
            approver != null &&
            _memberHasPermission(
              approver,
              modules,
              AppPermission.posPriceOverride,
            );
        if (!actorAllowed && !approverAllowed) {
          throw const SaleException(
            'لا تملك صلاحية تعديل سعر الصنف وقت البيع. يلزم موافقة المدير.',
            code: 'pos_price_override_forbidden',
          );
        }
      }

      // 7) Compute exact integer VAT & totals per `core-schema §1.4`.
      final invoiceMath = computeInvoice(
        lines: priceInputs,
        pricesIncludeVat: effectivePricesIncludeVat,
        invoiceDiscount: invoiceDiscount,
      );

      // 8) Validate payments and compute change due.
      final effectivePaymentInputs =
          payments ??
          <SalePaymentInput>[
            SalePaymentInput(
              method: SalePaymentMethod.cash,
              amount: invoiceMath.total,
            ),
          ];
      if (effectivePaymentInputs.isEmpty) {
        throw const SaleException(
          'أضف طريقة دفع واحدة على الأقل.',
          code: 'empty_payments',
        );
      }

      final paymentSnapshots = <SalePaymentSnapshot>[];
      var paidTotal = 0;
      var cashPaidTotal = 0;
      var hasCreditPayment = false;
      var creditPaidTotal = 0;
      for (var i = 0; i < effectivePaymentInputs.length; i++) {
        final p = effectivePaymentInputs[i];
        if (p.amount < 0 || (p.amount == 0 && invoiceMath.total > 0)) {
          throw const SaleException(
            'مبلغ الدفع يجب أن يكون أكبر من صفر.',
            code: 'invalid_payment_amount',
          );
        }
        if (p.method == SalePaymentMethod.cash) {
          cashPaidTotal += p.amount;
        }
        if (p.method == SalePaymentMethod.credit) {
          hasCreditPayment = true;
          creditPaidTotal += p.amount;
        }
        paidTotal += p.amount;
        paymentSnapshots.add(
          SalePaymentSnapshot(
            lineNo: i + 1,
            method: p.method,
            amount: p.amount,
            reference: _cleanOptional(p.reference),
          ),
        );
      }

      if (hasCreditPayment) {
        if (cleanCustomerId == kCashCustomerId) {
          throw const SaleException(
            'لا يمكن البيع الآجل للعميل النقدي. اختر عميلاً مسجلاً.',
            code: 'credit_requires_customer',
          );
        }
        final actorAllowed = _memberHasPermission(
          actor,
          modules,
          AppPermission.creditSellOnCredit,
        );
        final approverAllowed =
            approver != null &&
            _memberHasPermission(
              approver,
              modules,
              AppPermission.creditSellOnCredit,
            );
        if (!actorAllowed && !approverAllowed) {
          throw const SaleException(
            'لا تملك صلاحية البيع الآجل.',
            code: 'credit_sell_forbidden',
          );
        }

        // Offline customer credit limit check (`TAS2-39`, Step 13 AC #2).
        final currentBalance = await PartyBalanceCalculator(_db)
            .getEffectiveBalance(PartyKind.customer, cleanCustomerId);
        final limitEval = evaluateCreditLimit(
          currentBalance: currentBalance,
          newCreditAmount: creditPaidTotal,
          creditLimit: resolvedCustomerCreditLimit,
        );
        if (limitEval.isOverLimit) {
          if (blockOverCreditLimit && approver == null) {
            throw SaleException(
              'تجاوز حد الائتمان للعميل '
              '(${Money.format(limitEval.projectedBalance)} من حد '
              '${Money.format(limitEval.creditLimit)}). يلزم موافقة مدير.',
              code: 'credit_limit_exceeded',
            );
          }
          if (!blockOverCreditLimit &&
              !allowOverCreditLimit &&
              approver == null) {
            throw SaleException(
              'تجاوز حد الائتمان للعميل '
              '(${Money.format(limitEval.projectedBalance)} من حد '
              '${Money.format(limitEval.creditLimit)}).',
              code: 'credit_limit_warning',
            );
          }
        }
      }

      if (paidTotal < invoiceMath.total) {
        throw const SaleException(
          'المبلغ المدفوع أقل من إجمالي الفاتورة.',
          code: 'insufficient_payment',
        );
      }
      final changeDue = paidTotal - invoiceMath.total;
      if (changeDue > cashPaidTotal) {
        throw const SaleException(
          'الباقي لا يمكن أن يتجاوز المبلغ المدفوع نقداً.',
          code: 'change_exceeds_cash',
        );
      }

      // 9) Aggregate required base quantities per tracked product and enforce
      //    stock policy BEFORE writing anything so any failing line rolls back
      //    the entire invoice cleanly (`TAS2-21` AC #3).
      final neededByProduct = <String, int>{};
      final productByIdForStock = <String, ProductRow>{};
      for (final item in resolvedLines) {
        if (!item.product.trackStock) continue;
        neededByProduct[item.product.id] =
            (neededByProduct[item.product.id] ?? 0) + item.baseQuantityMilli;
        productByIdForStock[item.product.id] = item.product;
      }

      final negativeStockProductIds = <String>[];
      if (neededByProduct.isNotEmpty) {
        final availableByProduct = await _stockReader.availableMany(
          branchId: branchId,
          productIds: neededByProduct.keys,
        );
        for (final entry in neededByProduct.entries) {
          final available = availableByProduct[entry.key] ?? 0;
          if (available < entry.value) {
            final product = productByIdForStock[entry.key]!;
            final allowNeg =
                !strictNoNegativeStock && product.allowNegativeStock;
            if (!allowNeg) {
              throw InsufficientStockException(
                product.name,
                available,
                entry.value,
              );
            }
            negativeStockProductIds.add(product.id);
          }
        }
      }

      // 10) Build immutable line snapshots and outbound `SALE` movements.
      final snapshots = <SaleLineSnapshot>[];
      final movements = <LocalMovementInput>[];
      for (var i = 0; i < resolvedLines.length; i++) {
        final item = resolvedLines[i];
        final computed = invoiceMath.lines[i];
        final effectiveLineDiscount =
            item.lineDiscount + invoiceMath.allocatedInvoiceDiscounts[i];
        snapshots.add(
          SaleLineSnapshot(
            lineNo: item.lineNo,
            productId: item.product.id,
            productName: item.product.name,
            barcode: item.barcode,
            productUnitId: item.productUnitId,
            scaleLabelPricePiastres: item.scaleLabelPricePiastres,
            scaleLabelCount: item.scaleLabelCount,
            unitName: item.unitName,
            unitFactorMilli: item.unitFactorMilli,
            quantityMilli: item.quantityMilli,
            baseQuantityMilli: item.baseQuantityMilli,
            unitPrice: item.unitPrice,
            unitCost: item.unitCost,
            costPrice: item.costPrice,
            priceOverridden: item.priceOverridden,
            lineDiscount: effectiveLineDiscount,
            offerId: item.offerId,
            offerRevision: item.offerRevision,
            offerName: item.offerName,
            offerDiscount: item.offerDiscount,
            vatRateBp: item.vatRateBp,
            lineGross: computed.lineGross,
            lineNet: computed.lineNet,
            lineTax: computed.lineTax,
            lineTotal: computed.lineTotal,
            trackStock: item.product.trackStock,
            etaUnitCode: item.baseUnit?.etaUnitCode,
            etaItemType: item.product.etaItemType,
            etaItemCode: item.product.etaItemCode,
            etaTaxType: item.product.etaTaxType,
            etaTaxSubtype: item.product.etaTaxSubtype,
          ),
        );

        if (item.product.trackStock) {
          movements.add(
            LocalMovementInput(
              productId: item.product.id,
              quantityMilli: -item.baseQuantityMilli,
              sourceType: StockMovementSourceType.sale.code,
              lineNo: item.lineNo,
            ),
          );
        }
      }

      final itemsJsonList = [for (final s in snapshots) s.toJson()];
      final paymentsJsonList = [for (final p in paymentSnapshots) p.toJson()];
      final buyerSnapshotMap = buyerSnapshot.toJson();
      final encodedItems = jsonEncode(itemsJsonList);
      final encodedPayments = jsonEncode(paymentsJsonList);
      final encodedBuyer = jsonEncode(buyerSnapshotMap);

      final committed = await _committer.commit<CommittedSale>(
        docType: 'sale',
        collection: 'sales',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        explicitDeviceTime: saleDeviceTimeUtc,
        movements: movements,
        buildPayload: (env) {
          final invoiceNo = formatSaleInvoiceNo(
            prefix: cleanPrefix,
            businessDay: env.businessDay,
            deviceSeq: env.deviceSeq,
          );
          return <String, Object?>{
            'id': env.id,
            'invoiceNo': invoiceNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'cashierMemberId': env.createdBy,
            'shiftId': resolvedShiftId,
            'customerId': cleanCustomerId,
            'customerName': resolvedCustomerName,
            'buyerSnapshot': buyerSnapshotMap,
            'pricesIncludeVat': effectivePricesIncludeVat,
            'subTotal': invoiceMath.subTotal,
            'discount': invoiceMath.discount,
            'invoiceDiscount': invoiceDiscount,
            'tax': invoiceMath.tax,
            'total': invoiceMath.total,
            'paidTotal': paidTotal,
            'changeDue': changeDue,
            'approvedBy': cleanApprovedBy,
            'notes': cleanNotes,
            'items': itemsJsonList,
            'payments': paymentsJsonList,
          };
        },
        writeDocument: (meta) async {
          final invoiceNo = formatSaleInvoiceNo(
            prefix: cleanPrefix,
            businessDay: meta.businessDay,
            deviceSeq: meta.deviceSeq,
          );
          await _db
              .into(_db.sales)
              .insert(
                SalesCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  invoiceNo: invoiceNo,
                  shiftId: Value(resolvedShiftId),
                  customerId: Value(cleanCustomerId),
                  customerName: resolvedCustomerName,
                  buyerSnapshotJson: Value(encodedBuyer),
                  pricesIncludeVat: Value(effectivePricesIncludeVat),
                  subTotal: invoiceMath.subTotal,
                  discount: Value(invoiceMath.discount),
                  invoiceDiscount: Value(invoiceDiscount),
                  tax: Value(invoiceMath.tax),
                  total: invoiceMath.total,
                  paidTotal: paidTotal,
                  changeDue: Value(changeDue),
                  approvedBy: Value(cleanApprovedBy),
                  notes: Value(cleanNotes),
                  itemsJson: encodedItems,
                  paymentsJson: encodedPayments,
                  lineCount: snapshots.length,
                ),
              );

          return CommittedSale(
            id: meta.id,
            invoiceNo: invoiceNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            shiftId: resolvedShiftId,
            customerId: cleanCustomerId,
            customerName: resolvedCustomerName,
            buyerSnapshot: buyerSnapshot,
            pricesIncludeVat: effectivePricesIncludeVat,
            subTotal: invoiceMath.subTotal,
            discount: invoiceMath.discount,
            invoiceDiscount: invoiceDiscount,
            tax: invoiceMath.tax,
            total: invoiceMath.total,
            paidTotal: paidTotal,
            changeDue: changeDue,
            approvedBy: cleanApprovedBy,
            notes: cleanNotes,
            items: List<SaleLineSnapshot>.unmodifiable(snapshots),
            payments: List<SalePaymentSnapshot>.unmodifiable(paymentSnapshots),
            syncStatus: 'pending',
            negativeStockProductIds: List<String>.unmodifiable(
              negativeStockProductIds,
            ),
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return committedSale;
  }

  /// Voids a committed POS sale by creating a new immutable `saleReturns/{id}`
  /// document (`kind = 'void'`), mirroring the original sale's net payment
  /// split (`refunds`, with cash reduced by `changeDue`), writing positive
  /// `SALE_RETURN` movements (when [restock] is `true`), and enqueueing one
  /// `sync_outbox` row atomically in ONE Drift transaction (`AGENTS.md` Rules
  /// #7 & #8, `TAS2-21` AC #4).
  ///
  /// The original `sales` row is NEVER modified or deleted.
  /// Requires `pos.cancel` on [createdBy] or [approvedBy] (cashier cannot void
  /// without Manager PIN Override).
  Future<CommittedSaleReturn> voidSale({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required String saleId,
    required String reason,
    String? shiftId,
    bool restock = true,
    String? approvedBy,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (!isValidUlid(saleId)) {
      throw const SaleException(
        'معرّف الفاتورة غير صالح.',
        code: 'invalid_sale',
      );
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const SaleException(
        'سبب إلغاء الفاتورة مطلوب.',
        code: 'empty_reason',
      );
    }
    final cleanShiftId = _cleanOptional(shiftId);
    if (cleanShiftId != null && !isValidUlid(cleanShiftId)) {
      throw const SaleException(
        'معرّف الوردية غير صالح.',
        code: 'invalid_shift',
      );
    }
    final cleanApprovedBy = _cleanOptional(approvedBy);
    if (cleanApprovedBy != null && !isValidUlid(cleanApprovedBy)) {
      throw const SaleException(
        'معرّف المدير الموافق غير صالح.',
        code: 'invalid_approver',
      );
    }

    final voidDoc = await _db.transaction<CommittedSaleReturn>(() async {
      final cleanPrefix = await _readDeviceInvoicePrefix();
      // 1) Authorize `pos.cancel` on actor OR manager override approver.
      final modules = _enabledModules();
      final actor = await _loadAuthorizedMember(
        memberId: createdBy,
        branchId: branchId,
      );
      _AuthorizedMember? approver;
      if (cleanApprovedBy != null) {
        approver = await _loadAuthorizedMember(
          memberId: cleanApprovedBy,
          branchId: branchId,
        );
      }
      final actorAllowed = _memberHasPermission(
        actor,
        modules,
        AppPermission.posCancel,
      );
      final approverAllowed =
          approver != null &&
          _memberHasPermission(approver, modules, AppPermission.posCancel);
      if (!actorAllowed && !approverAllowed) {
        throw const SaleException(
          'لا تملك صلاحية إلغاء الفواتير. يلزم موافقة المدير.',
          code: 'pos_cancel_forbidden',
        );
      }

      // 1b) Enforce an active, open shift on this device (`TAS2-35` AC #4).
      final resolvedShiftId = await _resolveOpenShiftId(
        explicitShiftId: cleanShiftId,
        branchId: branchId,
        deviceId: deviceId,
      );

      // 2) Load target sale and enforce sync status + no active prior void or
      //    partial return.
      final saleRow = await (_db.select(
        _db.sales,
      )..where((t) => t.id.equals(saleId))).getSingleOrNull();
      if (saleRow == null || saleRow.branchId != branchId) {
        throw const SaleException(
          'فاتورة البيع غير موجودة في هذا الفرع.',
          code: 'sale_not_found',
        );
      }
      if (_rejectedSyncStatuses.contains(saleRow.syncStatus)) {
        throw const SaleException(
          'لا يمكن إلغاء فاتورة مرفوضة من الخادم.',
          code: 'sale_sync_failed',
        );
      }

      final activeReturns = await _activeReturnsForSale(saleId);
      for (final existing in activeReturns) {
        if (existing.kind == SaleReturnKind.voidSale.code) {
          throw const SaleException(
            'تم إلغاء هذه الفاتورة بالفعل.',
            code: 'sale_already_voided',
          );
        }
        throw const SaleException(
          'لا يمكن إلغاء الفاتورة بعد تسجيل مرتجع جزئي عليها.',
          code: 'sale_has_returns',
        );
      }

      final sale = _mapSaleRow(saleRow);
      final refunds = buildVoidRefundsFromSale(sale);
      final effectiveRefundMethod = refunds.isNotEmpty
          ? refunds.first.method
          : SalePaymentMethod.cash;

      final returnItems = <SaleReturnLineSnapshot>[];
      final movements = <LocalMovementInput>[];
      var subTotal = 0;
      var tax = 0;
      var total = 0;

      for (var i = 0; i < sale.items.length; i++) {
        final orig = sale.items[i];
        final lineNo = i + 1;
        returnItems.add(
          SaleReturnLineSnapshot(
            lineNo: lineNo,
            saleLineNo: orig.lineNo,
            productId: orig.productId,
            productName: orig.productName,
            productUnitId: orig.productUnitId,
            unitName: orig.unitName,
            unitFactorMilli: orig.unitFactorMilli,
            quantityMilli: orig.quantityMilli,
            baseQuantityMilli: orig.baseQuantityMilli,
            unitPrice: orig.unitPrice,
            unitCost: orig.unitCost,
            costPrice: orig.costPrice,
            vatRateBp: orig.vatRateBp,
            lineNet: orig.lineNet,
            lineTax: orig.lineTax,
            lineTotal: orig.lineTotal,
            trackStock: orig.trackStock,
            restock: restock,
          ),
        );
        subTotal += orig.lineNet;
        tax += orig.lineTax;
        total += orig.lineTotal;

        if (restock && orig.trackStock) {
          movements.add(
            LocalMovementInput(
              productId: orig.productId,
              quantityMilli: orig.baseQuantityMilli,
              sourceType: StockMovementSourceType.saleReturn.code,
              lineNo: lineNo,
            ),
          );
        }
      }

      final itemsJsonList = [for (final item in returnItems) item.toJson()];
      final refundsJsonList = [for (final r in refunds) r.toJson()];
      final encodedItems = jsonEncode(itemsJsonList);
      final encodedRefunds = jsonEncode(refundsJsonList);

      final committed = await _committer.commit<CommittedSaleReturn>(
        docType: 'sale_return',
        collection: 'saleReturns',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        movements: movements,
        buildPayload: (env) {
          final returnNo = formatSaleReturnNo(
            prefix: cleanPrefix,
            businessDay: env.businessDay,
            deviceSeq: env.deviceSeq,
          );
          return <String, Object?>{
            'id': env.id,
            'returnNo': returnNo,
            'saleId': sale.id,
            'invoiceNo': sale.invoiceNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'shiftId': resolvedShiftId,
            'kind': SaleReturnKind.voidSale.code,
            'restock': restock,
            'customerId': sale.customerId,
            'customerName': sale.customerName,
            'pricesIncludeVat': sale.pricesIncludeVat,
            'reason': cleanReason,
            'refundMethod': effectiveRefundMethod.code,
            'refunds': refundsJsonList,
            'approvedBy': cleanApprovedBy,
            'subTotal': subTotal,
            'tax': tax,
            'total': total,
            'items': itemsJsonList,
          };
        },
        writeDocument: (meta) async {
          final returnNo = formatSaleReturnNo(
            prefix: cleanPrefix,
            businessDay: meta.businessDay,
            deviceSeq: meta.deviceSeq,
          );
          await _db
              .into(_db.saleReturns)
              .insert(
                SaleReturnsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  returnNo: returnNo,
                  saleId: sale.id,
                  invoiceNo: sale.invoiceNo,
                  shiftId: Value(resolvedShiftId),
                  kind: SaleReturnKind.voidSale.code,
                  restock: Value(restock),
                  customerId: Value(sale.customerId),
                  customerName: sale.customerName,
                  pricesIncludeVat: Value(sale.pricesIncludeVat),
                  reason: cleanReason,
                  refundMethod: Value(effectiveRefundMethod.code),
                  refundsJson: Value(encodedRefunds),
                  approvedBy: Value(cleanApprovedBy),
                  subTotal: subTotal,
                  tax: Value(tax),
                  total: total,
                  itemsJson: encodedItems,
                  lineCount: returnItems.length,
                ),
              );

          return CommittedSaleReturn(
            id: meta.id,
            returnNo: returnNo,
            saleId: sale.id,
            invoiceNo: sale.invoiceNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            shiftId: resolvedShiftId,
            kind: SaleReturnKind.voidSale,
            restock: restock,
            customerId: sale.customerId,
            customerName: sale.customerName,
            pricesIncludeVat: sale.pricesIncludeVat,
            reason: cleanReason,
            refundMethod: effectiveRefundMethod,
            refunds: refunds,
            approvedBy: cleanApprovedBy,
            subTotal: subTotal,
            tax: tax,
            total: total,
            items: List<SaleReturnLineSnapshot>.unmodifiable(returnItems),
            syncStatus: 'pending',
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return voidDoc;
  }

  /// Commits an immutable partial or full POS sale return
  /// (`saleReturns/{id}`, `kind = 'return'`) for one or more lines of
  /// [saleId], computing exact pro-rata net/tax/total via
  /// [computeProRataSaleReturnLine], writing positive `SALE_RETURN` movements
  /// (when [restock] is `true`), and enqueueing one `sync_outbox` row
  /// atomically in ONE Drift transaction (`AGENTS.md` Rules #7 & #8,
  /// `TAS2-34`).
  ///
  /// Enforces:
  /// - `pos.refund` on [createdBy] or [approvedBy] (cashier cannot refund
  ///   without Manager PIN Override).
  /// - Target sale exists in [branchId], is not rejected by server, and has not
  ///   been voided.
  /// - Cumulative returned `baseQuantityMilli` per `saleLineNo` across all
  ///   active prior `sale_returns` never exceeds the original sold quantity.
  /// - Refund tenders always mirror the original sale's net payment methods
  ///   (via [buildPartialRefundsFromSale]), so cash refunds deduct from the
  ///   drawer while card/wallet refunds stay on their original tender.
  Future<CommittedSaleReturn> createPartialReturn({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required String saleId,
    required List<SaleReturnLineInput> lines,
    required String reason,
    String? shiftId,
    bool restock = true,
    String? approvedBy,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (!isValidUlid(saleId)) {
      throw const SaleException(
        'معرّف الفاتورة غير صالح.',
        code: 'invalid_sale',
      );
    }
    if (lines.isEmpty) {
      throw const SaleException(
        'اختر صنفاً واحداً على الأقل للإرجاع.',
        code: 'empty_return_lines',
      );
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const SaleException('سبب المرتجع مطلوب.', code: 'empty_reason');
    }
    final cleanShiftId = _cleanOptional(shiftId);
    if (cleanShiftId != null && !isValidUlid(cleanShiftId)) {
      throw const SaleException(
        'معرّف الوردية غير صالح.',
        code: 'invalid_shift',
      );
    }
    final cleanApprovedBy = _cleanOptional(approvedBy);
    if (cleanApprovedBy != null && !isValidUlid(cleanApprovedBy)) {
      throw const SaleException(
        'معرّف المدير الموافق غير صالح.',
        code: 'invalid_approver',
      );
    }

    final seenLineNos = <int>{};
    for (final line in lines) {
      if (line.saleLineNo < 1) {
        throw const SaleException(
          'رقم السطر غير صالح.',
          code: 'invalid_return_line',
        );
      }
      if (!seenLineNos.add(line.saleLineNo)) {
        throw const SaleException(
          'لا يمكن تكرار نفس السطر في نفس مستند المرتجع.',
          code: 'duplicate_return_line',
        );
      }
      if (line.quantityMilli <= 0) {
        throw const SaleException(
          'الكمية المرتجعة يجب أن تكون أكبر من صفر.',
          code: 'invalid_return_qty',
        );
      }
    }

    final returnDoc = await _db.transaction<CommittedSaleReturn>(() async {
      final cleanPrefix = await _readDeviceInvoicePrefix();
      // 1) Authorize `pos.refund` on actor OR manager override approver.
      final modules = _enabledModules();
      final actor = await _loadAuthorizedMember(
        memberId: createdBy,
        branchId: branchId,
      );
      _AuthorizedMember? approver;
      if (cleanApprovedBy != null) {
        approver = await _loadAuthorizedMember(
          memberId: cleanApprovedBy,
          branchId: branchId,
        );
      }
      final actorAllowed = _memberHasPermission(
        actor,
        modules,
        AppPermission.posRefund,
      );
      final approverAllowed =
          approver != null &&
          _memberHasPermission(approver, modules, AppPermission.posRefund);
      if (!actorAllowed && !approverAllowed) {
        throw const SaleException(
          'لا تملك صلاحية عمل مرتجع مبيعات. يلزم موافقة المدير.',
          code: 'pos_refund_forbidden',
        );
      }

      // 1b) Enforce an active, open shift on this device (`TAS2-35` AC #4).
      final resolvedShiftId = await _resolveOpenShiftId(
        explicitShiftId: cleanShiftId,
        branchId: branchId,
        deviceId: deviceId,
      );

      // 2) Load target sale and enforce branch, sync status, and not voided.
      final saleRow = await (_db.select(
        _db.sales,
      )..where((t) => t.id.equals(saleId))).getSingleOrNull();
      if (saleRow == null || saleRow.branchId != branchId) {
        throw const SaleException(
          'فاتورة البيع غير موجودة في هذا الفرع.',
          code: 'sale_not_found',
        );
      }
      if (_rejectedSyncStatuses.contains(saleRow.syncStatus)) {
        throw const SaleException(
          'لا يمكن عمل مرتجع على فاتورة مرفوضة من الخادم.',
          code: 'sale_sync_failed',
        );
      }

      final activeReturns = await _activeReturnsForSale(saleId);
      for (final existing in activeReturns) {
        if (existing.kind == SaleReturnKind.voidSale.code) {
          throw const SaleException(
            'تم إلغاء هذه الفاتورة بالكامل بالفعل.',
            code: 'sale_already_voided',
          );
        }
      }

      final priorByLine = await getReturnedProgressByLine(saleId);
      final priorRefundedByMethod = await getRefundedTotalsByMethod(saleId);
      final sale = _mapSaleRow(saleRow);
      final origByLineNo = <int, SaleLineSnapshot>{
        for (final item in sale.items) item.lineNo: item,
      };

      final returnItems = <SaleReturnLineSnapshot>[];
      final movements = <LocalMovementInput>[];
      var subTotal = 0;
      var tax = 0;
      var total = 0;

      for (var i = 0; i < lines.length; i++) {
        final input = lines[i];
        final orig = origByLineNo[input.saleLineNo];
        if (orig == null) {
          throw const SaleException(
            'السطر المحدد غير موجود في الفاتورة الأصلية.',
            code: 'return_line_not_found',
          );
        }

        final prior =
            priorByLine[orig.lineNo] ?? const SaleLineReturnProgress();
        final baseQtyMilli = roundMulDiv(
          input.quantityMilli,
          orig.unitFactorMilli,
          1000,
        );
        if (baseQtyMilli <= 0) {
          throw const SaleException(
            'الكمية المرتجعة صغيرة جداً.',
            code: 'invalid_return_qty',
          );
        }
        if (prior.baseQuantityMilli + baseQtyMilli > orig.baseQuantityMilli) {
          throw const SaleException(
            'الكمية المرتجعة تتجاوز الكمية المتبقية في الفاتورة.',
            code: 'return_qty_exceeded',
          );
        }

        final lineNo = i + 1;
        final snap = computeProRataSaleReturnLine(
          lineNo: lineNo,
          originalLine: orig,
          quantityMilli: input.quantityMilli,
          pricesIncludeVat: sale.pricesIncludeVat,
          restock: restock,
          prior: prior,
        );
        returnItems.add(snap);
        subTotal += snap.lineNet;
        tax += snap.lineTax;
        total += snap.lineTotal;

        if (restock && orig.trackStock) {
          movements.add(
            LocalMovementInput(
              productId: orig.productId,
              quantityMilli: snap.baseQuantityMilli,
              sourceType: StockMovementSourceType.saleReturn.code,
              lineNo: lineNo,
            ),
          );
        }
      }

      final refunds = buildPartialRefundsFromSale(
        sale: sale,
        refundTotal: total,
        priorRefundedByMethod: priorRefundedByMethod,
      );
      final effectiveRefundMethod = refunds.isNotEmpty
          ? refunds.first.method
          : SalePaymentMethod.cash;

      final itemsJsonList = [for (final item in returnItems) item.toJson()];
      final refundsJsonList = [for (final r in refunds) r.toJson()];
      final encodedItems = jsonEncode(itemsJsonList);
      final encodedRefunds = jsonEncode(refundsJsonList);

      final committed = await _committer.commit<CommittedSaleReturn>(
        docType: 'sale_return',
        collection: 'saleReturns',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        movements: movements,
        buildPayload: (env) {
          final returnNo = formatSaleReturnNo(
            prefix: cleanPrefix,
            businessDay: env.businessDay,
            deviceSeq: env.deviceSeq,
          );
          return <String, Object?>{
            'id': env.id,
            'returnNo': returnNo,
            'saleId': sale.id,
            'invoiceNo': sale.invoiceNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'shiftId': resolvedShiftId,
            'kind': SaleReturnKind.partialReturn.code,
            'restock': restock,
            'customerId': sale.customerId,
            'customerName': sale.customerName,
            'pricesIncludeVat': sale.pricesIncludeVat,
            'reason': cleanReason,
            'refundMethod': effectiveRefundMethod.code,
            'refunds': refundsJsonList,
            'approvedBy': cleanApprovedBy,
            'subTotal': subTotal,
            'tax': tax,
            'total': total,
            'items': itemsJsonList,
          };
        },
        writeDocument: (meta) async {
          final returnNo = formatSaleReturnNo(
            prefix: cleanPrefix,
            businessDay: meta.businessDay,
            deviceSeq: meta.deviceSeq,
          );
          await _db
              .into(_db.saleReturns)
              .insert(
                SaleReturnsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  returnNo: returnNo,
                  saleId: sale.id,
                  invoiceNo: sale.invoiceNo,
                  shiftId: Value(resolvedShiftId),
                  kind: SaleReturnKind.partialReturn.code,
                  restock: Value(restock),
                  customerId: Value(sale.customerId),
                  customerName: sale.customerName,
                  pricesIncludeVat: Value(sale.pricesIncludeVat),
                  reason: cleanReason,
                  refundMethod: Value(effectiveRefundMethod.code),
                  refundsJson: Value(encodedRefunds),
                  approvedBy: Value(cleanApprovedBy),
                  subTotal: subTotal,
                  tax: Value(tax),
                  total: total,
                  itemsJson: encodedItems,
                  lineCount: returnItems.length,
                ),
              );

          return CommittedSaleReturn(
            id: meta.id,
            returnNo: returnNo,
            saleId: sale.id,
            invoiceNo: sale.invoiceNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            shiftId: resolvedShiftId,
            kind: SaleReturnKind.partialReturn,
            restock: restock,
            customerId: sale.customerId,
            customerName: sale.customerName,
            pricesIncludeVat: sale.pricesIncludeVat,
            reason: cleanReason,
            refundMethod: effectiveRefundMethod,
            refunds: refunds,
            approvedBy: cleanApprovedBy,
            subTotal: subTotal,
            tax: tax,
            total: total,
            items: List<SaleReturnLineSnapshot>.unmodifiable(returnItems),
            syncStatus: 'pending',
          );
        },
      );

      return committed.value;
    });

    await _committer.runAfterCommit();
    return returnDoc;
  }

  /// Loads one committed sale by ID (with derived void status), or `null`.
  Future<CommittedSale?> getSaleById(String saleId) async {
    final row = await (_db.select(
      _db.sales,
    )..where((t) => t.id.equals(saleId))).getSingleOrNull();
    if (row == null) return null;
    final voidRow = await _activeVoidForSale(saleId);
    return _mapSaleRow(row, voidRow: voidRow);
  }

  /// Loads one committed sale by printed [invoiceNo], or `null`.
  Future<CommittedSale?> getSaleByInvoiceNo(String invoiceNo) async {
    final row = await (_db.select(
      _db.sales,
    )..where((t) => t.invoiceNo.equals(invoiceNo.trim()))).getSingleOrNull();
    if (row == null) return null;
    final voidRow = await _activeVoidForSale(row.id);
    return _mapSaleRow(row, voidRow: voidRow);
  }

  /// Extracts a printed invoice number from a raw search query or scanned
  /// receipt QR payload (`tashil://inv/<invoiceNo>?...`, `TAS2-25`, `TAS2-34`).
  static String extractInvoiceNoFromQuery(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        uri.scheme == 'tashil' &&
        uri.host == 'inv' &&
        uri.pathSegments.isNotEmpty) {
      final segment = uri.pathSegments.first.trim();
      if (segment.isNotEmpty) return segment;
    }
    return trimmed;
  }

  /// Watches recent committed sales for [branchId], joining active void rows
  /// so voided invoices immediately display as cancelled without ever mutating
  /// `sales`.
  Stream<List<CommittedSale>> watchRecentSales({
    required String branchId,
    int limit = 50,
  }) => watchSales(branchId: branchId, limit: limit);

  /// Watches committed sales for [branchId] with optional Cairo [businessDay]
  /// (`yyyyMMdd`) and [searchQuery] (matches invoice number — including scanned
  /// `tashil://inv/...` QR strings — or customer name) (`TAS2-25`).
  ///
  /// The search filter is pushed into the SQL `WHERE` clause before `LIMIT` so
  /// older invoices beyond the newest [limit] rows are always discoverable.
  Stream<List<CommittedSale>> watchSales({
    required String branchId,
    String? businessDay,
    String? searchQuery,
    int limit = 100,
  }) {
    final cleanDay = _cleanOptional(businessDay);
    final rawTrimmed = searchQuery?.trim() ?? '';
    final isQrInvoiceLookup = rawTrimmed.startsWith('tashil://inv/');
    final extractedQuery = extractInvoiceNoFromQuery(rawTrimmed);
    final normalizedQuery = extractedQuery.toLowerCase();

    var predicate = _db.sales.branchId.equals(branchId);
    if (cleanDay != null) {
      predicate = predicate & _db.sales.businessDay.equals(cleanDay);
    }
    if (normalizedQuery.isNotEmpty) {
      if (isQrInvoiceLookup) {
        predicate =
            predicate & _db.sales.invoiceNo.lower().equals(normalizedQuery);
      } else {
        predicate =
            predicate &
            (_db.sales.invoiceNo.lower().contains(normalizedQuery) |
                _db.sales.customerName.lower().contains(normalizedQuery));
      }
    }

    final query =
        _db.select(_db.sales).join(<Join<HasResultSet, Object?>>[
            leftOuterJoin(
              _db.saleReturns,
              _db.saleReturns.saleId.equalsExp(_db.sales.id) &
                  _db.saleReturns.kind.equals(SaleReturnKind.voidSale.code) &
                  _db.saleReturns.syncStatus.isNotIn(_rejectedSyncStatuses),
            ),
          ])
          ..where(predicate)
          ..orderBy(<OrderingTerm>[OrderingTerm.desc(_db.sales.deviceTime)])
          ..limit(limit);

    return query.watch().map((rows) {
      // Deduplicate by sale.id in case a malformed local fixture ever had two
      // void rows; keep newest ordering.
      final seen = <String>{};
      final out = <CommittedSale>[];
      for (final r in rows) {
        final saleRow = r.readTable(_db.sales);
        if (!seen.add(saleRow.id)) continue;
        out.add(
          _mapSaleRow(saleRow, voidRow: r.readTableOrNull(_db.saleReturns)),
        );
      }
      return List<CommittedSale>.unmodifiable(out);
    });
  }

  /// Loads all committed voids/returns for [saleId], newest first, joined with
  /// `sync_outbox` so server-rejected rows expose their reason.
  Future<List<CommittedSaleReturn>> getReturnsForSale(String saleId) async {
    final rows = await _returnsWithOutboxQuery(saleId).get();
    return List<CommittedSaleReturn>.unmodifiable([
      for (final r in rows)
        _mapSaleReturnRow(
          r.readTable(_db.saleReturns),
          syncErrorReason: r.readTableOrNull(_db.syncOutbox)?.lastError,
        ),
    ]);
  }

  /// Watches committed voids/returns for [saleId], newest first.
  Stream<List<CommittedSaleReturn>> watchReturnsForSale(String saleId) {
    return _returnsWithOutboxQuery(saleId).watch().map(
      (rows) => List<CommittedSaleReturn>.unmodifiable([
        for (final r in rows)
          _mapSaleReturnRow(
            r.readTable(_db.saleReturns),
            syncErrorReason: r.readTableOrNull(_db.syncOutbox)?.lastError,
          ),
      ]),
    );
  }

  /// Watches active (non-`failed`, non-`poison`) partial sale returns
  /// (`kind = 'return'`) for [branchId] and optional Cairo [businessDay]
  /// (`yyyyMMdd`) so daily summaries and sales history report returns
  /// accurately (`TAS2-34` AC #4).
  Stream<List<CommittedSaleReturn>> watchPartialReturns({
    required String branchId,
    String? businessDay,
  }) {
    final cleanDay = _cleanOptional(businessDay);
    var predicate =
        _db.saleReturns.branchId.equals(branchId) &
        _db.saleReturns.kind.equals(SaleReturnKind.partialReturn.code) &
        _db.saleReturns.syncStatus.isNotIn(_rejectedSyncStatuses);
    if (cleanDay != null) {
      predicate = predicate & _db.saleReturns.businessDay.equals(cleanDay);
    }
    final query = _db.select(_db.saleReturns)
      ..where((_) => predicate)
      ..orderBy([(t) => OrderingTerm.desc(t.deviceTime)]);
    return query.watch().map(
      (rows) => List<CommittedSaleReturn>.unmodifiable([
        for (final row in rows) _mapSaleReturnRow(row),
      ]),
    );
  }

  /// Loads one committed sale void/return by ID, or `null`.
  Future<CommittedSaleReturn?> getSaleReturnById(String returnId) async {
    final row = await (_db.select(
      _db.saleReturns,
    )..where((t) => t.id.equals(returnId))).getSingleOrNull();
    if (row == null) return null;
    final outboxRow =
        await (_db.select(_db.syncOutbox)..where(
              (t) =>
                  t.collection.equals('saleReturns') & t.docId.equals(returnId),
            ))
            .getSingleOrNull();
    return _mapSaleReturnRow(row, syncErrorReason: outboxRow?.lastError);
  }

  /// Returns cumulative already-returned quantities and net/tax amounts keyed
  /// by original `saleLineNo` across active (non-`failed`, non-`poison`)
  /// `sale_returns` for [saleId].
  Future<Map<int, SaleLineReturnProgress>> getReturnedProgressByLine(
    String saleId,
  ) async {
    final rows = await _activeReturnsForSale(saleId);
    final baseByLine = <int, int>{};
    final netByLine = <int, int>{};
    final taxByLine = <int, int>{};
    for (final row in rows) {
      final rawList = jsonDecode(row.itemsJson) as List<dynamic>;
      for (final entry in rawList) {
        final map = (entry as Map<Object?, Object?>).cast<String, Object?>();
        final saleLineNo = (map['saleLineNo']! as num).toInt();
        final baseQty = (map['baseQuantityMilli']! as num).toInt();
        final lineNet = (map['lineNet'] as num?)?.toInt() ?? 0;
        final lineTax = (map['lineTax'] as num?)?.toInt() ?? 0;
        baseByLine[saleLineNo] = (baseByLine[saleLineNo] ?? 0) + baseQty;
        netByLine[saleLineNo] = (netByLine[saleLineNo] ?? 0) + lineNet;
        taxByLine[saleLineNo] = (taxByLine[saleLineNo] ?? 0) + lineTax;
      }
    }
    return <int, SaleLineReturnProgress>{
      for (final lineNo in baseByLine.keys)
        lineNo: SaleLineReturnProgress(
          baseQuantityMilli: baseByLine[lineNo] ?? 0,
          netPiastres: netByLine[lineNo] ?? 0,
          taxPiastres: taxByLine[lineNo] ?? 0,
        ),
    };
  }

  /// Returns cumulative already-refunded amounts (piastres) keyed by
  /// [SalePaymentMethod] across active (non-`failed`, non-`poison`)
  /// `sale_returns` for [saleId] (`TAS2-34`).
  Future<Map<SalePaymentMethod, int>> getRefundedTotalsByMethod(
    String saleId,
  ) async {
    final rows = await _activeReturnsForSale(saleId);
    final totals = <SalePaymentMethod, int>{};
    for (final row in rows) {
      final rawList = jsonDecode(row.refundsJson) as List<dynamic>;
      if (rawList.isEmpty && row.total > 0) {
        final m = SalePaymentMethod.parse(row.refundMethod);
        totals[m] = (totals[m] ?? 0) + row.total;
        continue;
      }
      for (final entry in rawList) {
        final map = (entry as Map<Object?, Object?>).cast<String, Object?>();
        final method = SalePaymentMethod.parse(
          (map['method'] as String?) ?? row.refundMethod,
        );
        final amount = (map['amount'] as num?)?.toInt() ?? 0;
        if (amount > 0) {
          totals[method] = (totals[method] ?? 0) + amount;
        }
      }
    }
    return totals;
  }

  Future<String> _resolveOpenShiftId({
    required String? explicitShiftId,
    required String branchId,
    required String deviceId,
  }) async {
    if (explicitShiftId != null) {
      final shiftRow = await (_db.select(
        _db.shifts,
      )..where((t) => t.id.equals(explicitShiftId))).getSingleOrNull();
      if (shiftRow == null ||
          shiftRow.branchId != branchId ||
          shiftRow.deviceId != deviceId ||
          _rejectedSyncStatuses.contains(shiftRow.syncStatus)) {
        throw const SaleException(
          'الوردية غير موجودة أو غير صالحة على هذا الجهاز.',
          code: 'shift_not_found',
        );
      }
      final closeRow =
          await (_db.select(_db.shiftCloses)
                ..where(
                  (t) =>
                      t.shiftId.equals(explicitShiftId) &
                      t.syncStatus.isNotIn(_rejectedSyncStatuses),
                )
                ..limit(1))
              .getSingleOrNull();
      if (closeRow != null) {
        throw const SaleException(
          'تم إغلاق هذه الوردية. افتح وردية جديدة أولاً.',
          code: 'shift_closed',
        );
      }
      return shiftRow.id;
    }

    final openQuery =
        _db.select(_db.shifts).join(<Join<HasResultSet, Object?>>[
            leftOuterJoin(
              _db.shiftCloses,
              _db.shiftCloses.shiftId.equalsExp(_db.shifts.id) &
                  _db.shiftCloses.syncStatus.isNotIn(_rejectedSyncStatuses),
            ),
          ])
          ..where(
            _db.shifts.branchId.equals(branchId) &
                _db.shifts.deviceId.equals(deviceId) &
                _db.shifts.syncStatus.isNotIn(_rejectedSyncStatuses) &
                _db.shiftCloses.id.isNull(),
          )
          ..orderBy(<OrderingTerm>[OrderingTerm.desc(_db.shifts.deviceTime)])
          ..limit(1);
    final rows = await openQuery.get();
    if (rows.isEmpty) {
      throw const SaleException(
        'يجب فتح وردية قبل إتمام البيع.',
        code: 'shift_required',
      );
    }
    return rows.first.readTable(_db.shifts).id;
  }

  Future<String> _readDeviceInvoicePrefix() async {
    final row =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.invoicePrefix)))
            .getSingleOrNull();
    final prefix = row?.value.trim().toUpperCase() ?? '';
    if (prefix.isEmpty || prefix.contains('/')) {
      throw const SaleException(
        'الجهاز غير مفعّل أو بادئة ترقيم الفواتير غير محفوظة.',
        code: 'missing_invoice_prefix',
      );
    }
    return prefix;
  }

  Future<List<SaleReturnRow>> _activeReturnsForSale(String saleId) {
    return (_db.select(_db.saleReturns)..where(
          (t) =>
              t.saleId.equals(saleId) &
              t.syncStatus.isNotIn(_rejectedSyncStatuses),
        ))
        .get();
  }

  Future<SaleReturnRow?> _activeVoidForSale(String saleId) {
    return (_db.select(_db.saleReturns)
          ..where(
            (t) =>
                t.saleId.equals(saleId) &
                t.kind.equals(SaleReturnKind.voidSale.code) &
                t.syncStatus.isNotIn(_rejectedSyncStatuses),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  JoinedSelectStatement<HasResultSet, dynamic> _returnsWithOutboxQuery(
    String saleId,
  ) {
    return _db.select(_db.saleReturns).join(<Join<HasResultSet, Object?>>[
        leftOuterJoin(
          _db.syncOutbox,
          _db.syncOutbox.collection.equals('saleReturns') &
              _db.syncOutbox.docId.equalsExp(_db.saleReturns.id),
        ),
      ])
      ..where(_db.saleReturns.saleId.equals(saleId))
      ..orderBy(<OrderingTerm>[OrderingTerm.desc(_db.saleReturns.deviceTime)]);
  }

  Future<_AuthorizedMember> _loadAuthorizedMember({
    required String memberId,
    required String branchId,
  }) async {
    final memberRow =
        await (_db.select(_db.members)
              ..where((t) => t.id.equals(memberId) & t.deletedAt.isNull()))
            .getSingleOrNull();
    if (memberRow == null || memberRow.status != 'active') {
      throw const SaleException(
        'حساب الموظف غير نشط أو غير موجود.',
        code: 'member_inactive',
      );
    }

    final rawBranchIds = jsonDecode(memberRow.branchIdsJson);
    if (rawBranchIds is List && rawBranchIds.isNotEmpty) {
      final allowed = rawBranchIds.map((e) => e.toString()).toSet();
      if (!allowed.contains(branchId)) {
        throw const SaleException(
          'الموظف غير مخوّل للعمل على هذا الفرع.',
          code: 'member_branch_forbidden',
        );
      }
    }

    if (memberRow.roleId == SystemRoleId.owner) {
      return const _AuthorizedMember(
        roleId: SystemRoleId.owner,
        permissions: <String>[],
        maxDiscountBp: 10000,
      );
    }

    final roleRow =
        await (_db.select(_db.roles)..where(
              (t) => t.id.equals(memberRow.roleId) & t.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (roleRow != null) {
      final rawPerms = jsonDecode(roleRow.permissionsJson);
      final perms = rawPerms is List
          ? rawPerms.map((e) => e.toString()).toList(growable: false)
          : const <String>[];
      return _AuthorizedMember(
        roleId: roleRow.id,
        permissions: perms,
        maxDiscountBp: roleRow.maxDiscountBp,
      );
    }

    // Fallback to built-in system role template when roles table is not yet
    // seeded on a fresh offline terminal.
    for (final template in kSystemRoles) {
      if (template.id == memberRow.roleId) {
        return _AuthorizedMember(
          roleId: template.id,
          permissions: template.permissions,
          maxDiscountBp: template.maxDiscountBp,
        );
      }
    }

    throw const SaleException(
      'دور الموظف غير صالح أو محذوف.',
      code: 'role_not_found',
    );
  }

  static bool _memberHasPermission(
    _AuthorizedMember member,
    Set<String> enabledModules,
    String permission,
  ) {
    return hasPermission(
      roleId: member.roleId,
      rolePermissions: member.permissions,
      enabledModules: enabledModules,
      permission: permission,
    );
  }

  static bool _memberHasDiscountPermission(
    _AuthorizedMember member,
    Set<String> enabledModules,
    int requestedDiscountBp,
  ) {
    return hasDiscountPermission(
      roleId: member.roleId,
      rolePermissions: member.permissions,
      maxDiscountBp: member.maxDiscountBp,
      enabledModules: enabledModules,
      requestedDiscountBp: requestedDiscountBp,
    );
  }

  static CommittedSale _mapSaleRow(SaleRow row, {SaleReturnRow? voidRow}) {
    final rawItems = jsonDecode(row.itemsJson) as List<dynamic>;
    final items = <SaleLineSnapshot>[
      for (final entry in rawItems)
        SaleLineSnapshot.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    final rawPayments = jsonDecode(row.paymentsJson) as List<dynamic>;
    final payments = <SalePaymentSnapshot>[
      for (final entry in rawPayments)
        SalePaymentSnapshot.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    SaleBuyerSnapshot? buyer;
    if (row.buyerSnapshotJson != null && row.buyerSnapshotJson!.isNotEmpty) {
      final rawBuyer = jsonDecode(row.buyerSnapshotJson!);
      if (rawBuyer is Map) {
        buyer = SaleBuyerSnapshot.fromJson(rawBuyer.cast<String, Object?>());
      }
    }
    return CommittedSale(
      id: row.id,
      invoiceNo: row.invoiceNo,
      branchId: row.branchId,
      deviceId: row.deviceId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      shiftId: row.shiftId,
      customerId: row.customerId,
      customerName: row.customerName,
      buyerSnapshot: buyer,
      pricesIncludeVat: row.pricesIncludeVat,
      subTotal: row.subTotal,
      discount: row.discount,
      invoiceDiscount: row.invoiceDiscount,
      tax: row.tax,
      total: row.total,
      paidTotal: row.paidTotal,
      changeDue: row.changeDue,
      approvedBy: row.approvedBy,
      notes: row.notes,
      items: List<SaleLineSnapshot>.unmodifiable(items),
      payments: List<SalePaymentSnapshot>.unmodifiable(payments),
      syncStatus: row.syncStatus,
      voidId: voidRow?.id,
      voidReason: voidRow?.reason,
      voidedAtMs: voidRow?.deviceTime,
    );
  }

  static CommittedSaleReturn _mapSaleReturnRow(
    SaleReturnRow row, {
    String? syncErrorReason,
  }) {
    final rawItems = jsonDecode(row.itemsJson) as List<dynamic>;
    final items = <SaleReturnLineSnapshot>[
      for (final entry in rawItems)
        SaleReturnLineSnapshot.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    final rawRefunds = jsonDecode(row.refundsJson) as List<dynamic>;
    final refunds = <SaleRefundSnapshot>[
      for (final entry in rawRefunds)
        SaleRefundSnapshot.fromJson(
          (entry as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    return CommittedSaleReturn(
      id: row.id,
      returnNo: row.returnNo,
      saleId: row.saleId,
      invoiceNo: row.invoiceNo,
      branchId: row.branchId,
      deviceId: row.deviceId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      shiftId: row.shiftId,
      kind: SaleReturnKind.parse(row.kind),
      restock: row.restock,
      customerId: row.customerId,
      customerName: row.customerName,
      pricesIncludeVat: row.pricesIncludeVat,
      reason: row.reason,
      refundMethod: SalePaymentMethod.parse(row.refundMethod),
      refunds: List<SaleRefundSnapshot>.unmodifiable(refunds),
      approvedBy: row.approvedBy,
      subTotal: row.subTotal,
      tax: row.tax,
      total: row.total,
      items: List<SaleReturnLineSnapshot>.unmodifiable(items),
      syncStatus: row.syncStatus,
      syncErrorReason: syncErrorReason,
    );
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
      throw const SaleException(
        'معرّف الفرع غير صالح.',
        code: 'invalid_branch',
      );
    }
    if (!isValidUlid(deviceId)) {
      throw const SaleException(
        'معرّف الجهاز غير صالح.',
        code: 'invalid_device',
      );
    }
    if (!isValidUlid(createdBy)) {
      throw const SaleException(
        'معرّف الموظف غير صالح.',
        code: 'invalid_actor',
      );
    }
  }
}

class _AuthorizedMember {
  const new({
    required this.roleId,
    required this.permissions,
    required this.maxDiscountBp,
  });

  final String roleId;
  final List<String> permissions;
  final int maxDiscountBp;
}

class _ResolvedSaleLine {
  const new({
    required this.lineNo,
    required this.product,
    required this.baseUnit,
    required this.barcode,
    required this.productUnitId,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.baseQuantityMilli,
    required this.unitPrice,
    required this.unitCost,
    required this.costPrice,
    required this.priceOverridden,
    required this.lineDiscount,
    required this.vatRateBp,
    this.offerId,
    this.offerRevision,
    this.offerName,
    this.offerDiscount = 0,
    this.scaleLabelPricePiastres,
    this.scaleLabelCount,
  });

  final int lineNo;
  final ProductRow product;
  final UnitRow? baseUnit;
  final String? barcode;
  final String? productUnitId;
  final int? scaleLabelPricePiastres;
  final int? scaleLabelCount;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int baseQuantityMilli;
  final int unitPrice;
  final int unitCost;
  final int costPrice;
  final bool priceOverridden;
  final int lineDiscount;
  final String? offerId;
  final int? offerRevision;
  final String? offerName;
  final int offerDiscount;
  final int vatRateBp;
}
