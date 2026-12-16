import 'dart:async' show unawaited;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/party_picker_sheet.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_form_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_form_screen.dart';
import 'package:tashil_erp/features/products/presentation/product_search_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_line_editor_sheet.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_provider.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_review_dialog.dart';
import 'package:tashil_erp/features/receiving/presentation/recent_purchases_screen.dart';
import 'package:tashil_erp/features/scanning/barcode_scanner_listener.dart';
import 'package:tashil_erp/features/scanning/camera_barcode_scanner_screen.dart';

/// Optional barcode-scan trigger override used in widget tests (`TAS2-19`).
typedef ReceivingBarcodeScanCallback = Future<String?> Function(
  BuildContext context,
);

/// M3 RTL goods receiving invoice screen (`TAS2-19`, `docs/plan/steps/10-receiving.md`).
///
/// Works 100% offline:
/// - Add items by barcode scan (camera or USB/Bluetooth wedge), manual barcode,
///   or product search (`ProductSearchScreen`).
/// - When a scanned/entered barcode is not registered yet, offers inline
///   quick-add (`ProductFormScreen(initialBarcode: ...)`) right from this
///   screen and adds the newly created product to the invoice on return.
/// - Supports picking a linked supplier (`PartyPickerSheet`) or typing a
///   free-text supplier name + supplier invoice number.
/// - Supports base and packaging units (e.g. carton of 12) with live
///   weighted-average cost preview per line.
/// - Saves/resumes local drafts (`purchase_drafts`, never synced) and requires
///   totals review (`ReceivingReviewDialog`) before committing via
///   `PurchaseService.commitPurchase`.
class ReceivingInvoiceScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.onScanBarcode,
    this.returnCommittedOnPost = false,
  });

  /// Optional camera barcode trigger override for widget tests.
  final ReceivingBarcodeScanCallback? onScanBarcode;

  /// When `true`, pops the route with the [CommittedPurchase] after posting.
  final bool returnCommittedOnPost;

  @override
  ConsumerState<ReceivingInvoiceScreen> createState() =>
      _ReceivingInvoiceScreenState();
}

class _EditableReceivingLine {
  new({
    required this.productId,
    required this.productName,
    required this.baseUnitName,
    required this.allowsFractional,
    required this.productVatRateBp,
    required this.unitChoices,
    required this.currentStockMilli,
    required this.currentCostPrice,
    required this.productUnitId,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.purchaseUnitCost,
  });

  final String productId;
  final String productName;
  final String baseUnitName;
  final bool allowsFractional;
  final int? productVatRateBp;
  final List<ReceivingUnitChoice> unitChoices;
  final int currentStockMilli;
  final int currentCostPrice;

  String? productUnitId;
  String unitName;
  int unitFactorMilli;
  int quantityMilli;
  int purchaseUnitCost;
  int lineDiscount = 0;

  int get baseQuantityMilli => computeBaseQuantityMilli(
    quantityMilli: quantityMilli,
    unitFactorMilli: unitFactorMilli,
  );
}

class _ReceivingInvoiceScreenState
    extends ConsumerState<ReceivingInvoiceScreen> {
  final _barcodeController = TextEditingController();
  final _supplierNameController = TextEditingController();
  final _supplierInvoiceNoController = TextEditingController();
  final _invoiceDiscountController = TextEditingController();
  final _notesController = TextEditingController();

  final List<_EditableReceivingLine> _lines = <_EditableReceivingLine>[];

  String? _supplierId;
  String? _activeDraftId;
  PurchasePaymentMethod _paymentMethod = PurchasePaymentMethod.cash;
  bool _pricesIncludeVat = true;
  int _companyDefaultVatRateBp = 0;

  bool _busy = false;
  bool _saving = false;
  int _draftCount = 0;
  String? _notFoundBarcode;
  String? _errorBanner;
  String? _infoBanner;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCompanyDefaultsAndDraftCount());
  }

  @override
  void dispose() {
    _barcodeController.dispose();
    _supplierNameController.dispose();
    _supplierInvoiceNoController.dispose();
    _invoiceDiscountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadCompanyDefaultsAndDraftCount() async {
    final db = ref.read(appDatabaseProvider);
    final companyRow = await (db.select(
      db.company,
    )..limit(1)).getSingleOrNull();
    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    var drafts = 0;
    if (branchId != null && branchId.isNotEmpty) {
      final list = await ref
          .read(purchaseServiceProvider)
          .listDrafts(branchId: branchId);
      drafts = list.length;
    }
    if (!mounted) return;
    setState(() {
      _pricesIncludeVat = companyRow?.pricesIncludeVat ?? true;
      _companyDefaultVatRateBp = companyRow?.defaultVatRateBp ?? 0;
      _draftCount = drafts;
    });
  }

  int get _parsedInvoiceDiscount =>
      Money.parsePiastres(_invoiceDiscountController.text) ?? 0;

  InvoicePriceResult _computeLiveInvoice() {
    if (_lines.isEmpty) {
      return const InvoicePriceResult(
        lines: <LinePriceResult>[],
        allocatedInvoiceDiscounts: <int>[],
        subTotal: 0,
        discount: 0,
        tax: 0,
        total: 0,
      );
    }
    final inputs = <LinePriceInput>[
      for (final line in _lines)
        LinePriceInput(
          unitPrice: line.purchaseUnitCost,
          quantityMilli: line.quantityMilli,
          lineDiscount: line.lineDiscount,
          vatRateBp: line.productVatRateBp ?? _companyDefaultVatRateBp,
        ),
    ];
    var totalPreNet = 0;
    for (final input in inputs) {
      final gross = roundMulDiv(input.unitPrice, input.quantityMilli, 1000);
      totalPreNet += gross - input.lineDiscount;
    }
    final rawInvDiscount = _parsedInvoiceDiscount;
    final clampedInvDiscount = rawInvDiscount > totalPreNet
        ? totalPreNet
        : (rawInvDiscount < 0 ? 0 : rawInvDiscount);
    return computeInvoice(
      lines: inputs,
      pricesIncludeVat: _pricesIncludeVat,
      invoiceDiscount: clampedInvDiscount,
    );
  }

  Future<_EditableReceivingLine?> _hydrateProductForReceiving(
    String productId, {
    String? preferredUnitId,
  }) async {
    final db = ref.read(appDatabaseProvider);
    final product =
        await (db.select(db.products)
              ..where((t) => t.id.equals(productId) & t.deletedAt.isNull()))
            .getSingleOrNull();
    if (product == null) return null;

    final baseUnit = await (db.select(
      db.units,
    )..where((t) => t.id.equals(product.baseUnitId))).getSingleOrNull();
    final baseUnitName = baseUnit?.name ?? 'وحدة';
    final allowsFractional = (baseUnit?.decimals ?? 0) > 0 || product.isWeighed;

    final productUnits = await (db.select(
      db.productUnits,
    )..where((t) => t.productId.equals(product.id))).get();

    final choices = <ReceivingUnitChoice>[
      ReceivingUnitChoice(name: baseUnitName, factorMilli: 1000),
      for (final pu in productUnits)
        ReceivingUnitChoice(
          productUnitId: pu.id,
          name: pu.name,
          factorMilli: pu.factorMilli,
        ),
    ];

    var initialChoice = choices.first;
    if (preferredUnitId != null && preferredUnitId.isNotEmpty) {
      initialChoice = choices.firstWhere(
        (c) => c.productUnitId == preferredUnitId,
        orElse: () => choices.first,
      );
    } else {
      final defaultPurchase = productUnits.where((u) => u.isDefaultPurchase);
      if (defaultPurchase.isNotEmpty) {
        final dp = defaultPurchase.first;
        initialChoice = choices.firstWhere(
          (c) => c.productUnitId == dp.id,
          orElse: () => choices.first,
        );
      }
    }

    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    final currentStockMilli = (branchId != null && branchId.isNotEmpty)
        ? await StockReader(db)
              .available(branchId: branchId, productId: product.id)
        : 0;

    final suggestedUnitCost = product.costPrice > 0
        ? roundMulDiv(product.costPrice, initialChoice.factorMilli, 1000)
        : 0;

    return _EditableReceivingLine(
      productId: product.id,
      productName: product.name,
      baseUnitName: baseUnitName,
      allowsFractional: allowsFractional,
      productVatRateBp: product.vatRateBp,
      unitChoices: choices,
      currentStockMilli: currentStockMilli,
      currentCostPrice: product.costPrice,
      productUnitId: initialChoice.productUnitId,
      unitName: initialChoice.name,
      unitFactorMilli: initialChoice.factorMilli,
      quantityMilli: 1000,
      purchaseUnitCost: suggestedUnitCost,
    );
  }

  Future<void> _addOrEditProduct(
    String productId, {
    String? preferredUnitId,
  }) async {
    final hydrated = await _hydrateProductForReceiving(
      productId,
      preferredUnitId: preferredUnitId,
    );
    if (!mounted) return;
    if (hydrated == null) {
      setState(() => _errorBanner = 'الصنف المحدد غير موجود على هذا الجهاز.');
      return;
    }

    // Check if an identical (productId, productUnitId) line is already present.
    final existingIdx = _lines.indexWhere(
      (l) =>
          l.productId == hydrated.productId &&
          l.productUnitId == hydrated.productUnitId,
    );
    final seed = existingIdx >= 0 ? _lines[existingIdx] : hydrated;
    final initialQty = existingIdx >= 0
        ? seed.quantityMilli + 1000
        : hydrated.quantityMilli;

    final result = await showReceivingLineEditorSheet(
      context,
      productName: seed.productName,
      baseUnitName: seed.baseUnitName,
      currentStockMilli: seed.currentStockMilli,
      currentCostPrice: seed.currentCostPrice,
      unitChoices: seed.unitChoices,
      initialUnitId: seed.productUnitId,
      initialQuantityMilli: initialQty,
      initialPurchaseUnitCost: seed.purchaseUnitCost,
      initialLineDiscount: seed.lineDiscount,
      allowsFractional: seed.allowsFractional,
      isEditingExisting: existingIdx >= 0,
    );
    if (!mounted || result == null) return;

    setState(() {
      _notFoundBarcode = null;
      _errorBanner = null;
      _infoBanner = null;
      if (result.deleted) {
        if (existingIdx >= 0) {
          _lines.removeAt(existingIdx);
        }
        return;
      }
      if (existingIdx >= 0) {
        _lines[existingIdx]
          ..productUnitId = result.productUnitId
          ..unitName = result.unitName
          ..unitFactorMilli = result.unitFactorMilli
          ..quantityMilli = result.quantityMilli
          ..purchaseUnitCost = result.purchaseUnitCost
          ..lineDiscount = result.lineDiscount;
      } else {
        hydrated
          ..productUnitId = result.productUnitId
          ..unitName = result.unitName
          ..unitFactorMilli = result.unitFactorMilli
          ..quantityMilli = result.quantityMilli
          ..purchaseUnitCost = result.purchaseUnitCost
          ..lineDiscount = result.lineDiscount;
        _lines.add(hydrated);
      }
    });
  }

  Future<void> _editExistingLine(int index) async {
    final line = _lines[index];
    final result = await showReceivingLineEditorSheet(
      context,
      productName: line.productName,
      baseUnitName: line.baseUnitName,
      currentStockMilli: line.currentStockMilli,
      currentCostPrice: line.currentCostPrice,
      unitChoices: line.unitChoices,
      initialUnitId: line.productUnitId,
      initialQuantityMilli: line.quantityMilli,
      initialPurchaseUnitCost: line.purchaseUnitCost,
      initialLineDiscount: line.lineDiscount,
      allowsFractional: line.allowsFractional,
      isEditingExisting: true,
    );
    if (!mounted || result == null) return;
    setState(() {
      _errorBanner = null;
      if (result.deleted) {
        _lines.removeAt(index);
      } else {
        line
          ..productUnitId = result.productUnitId
          ..unitName = result.unitName
          ..unitFactorMilli = result.unitFactorMilli
          ..quantityMilli = result.quantityMilli
          ..purchaseUnitCost = result.purchaseUnitCost
          ..lineDiscount = result.lineDiscount;
      }
    });
  }

  Future<void> _lookupBarcode(String rawBarcode) async {
    final normalized = normalizeBarcodeInput(rawBarcode);
    if (normalized.isEmpty || _busy) return;

    setState(() {
      _busy = true;
      _errorBanner = null;
      _infoBanner = null;
      _notFoundBarcode = null;
    });
    try {
      final branchId = ref.read(deviceActivationProvider).identity?.branchId;
      final hit = await ref
          .read(productSearchRepositoryProvider)
          .lookupByBarcode(normalized, branchId: branchId);
      if (!mounted) return;
      if (hit == null) {
        setState(() {
          _notFoundBarcode = normalized;
          _busy = false;
        });
        return;
      }
      _barcodeController.clear();
      setState(() => _busy = false);
      await _addOrEditProduct(
        hit.productId,
        preferredUnitId: hit.matchedUnitId,
      );
    } on Object catch (e, st) {
      debugPrint('Receiving barcode lookup failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorBanner = 'تعذّر البحث عن الباركود. حاول مرة أخرى.';
      });
    }
  }

  Future<void> _scanWithCamera() async {
    String? scanned;
    if (widget.onScanBarcode != null) {
      scanned = await widget.onScanBarcode!(context);
    } else {
      final event = await CameraBarcodeScannerScreen.scanOnce(
        context,
        title: 'مسح باركود للاستلام',
      );
      scanned = event?.lookupBarcode;
    }
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    await _lookupBarcode(scanned);
  }

  Future<void> _openProductSearch() async {
    ProductSearchHit? picked;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (routeContext) => ProductSearchScreen(
          onProductSelected: (hit) {
            picked = hit;
            Navigator.of(routeContext).pop();
          },
        ),
      ),
    );
    if (!mounted || picked == null) return;
    await _addOrEditProduct(
      picked!.productId,
      preferredUnitId: picked!.matchedUnitId,
    );
  }

  Future<void> _quickAddProductForBarcode(String barcode) async {
    final saved = await Navigator.of(context).push<SavedProductResult>(
      MaterialPageRoute<SavedProductResult>(
        builder: (_) => ProductFormScreen(
          initialBarcode: barcode,
          onScanBarcode: widget.onScanBarcode,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    _barcodeController.clear();
    setState(() => _notFoundBarcode = null);
    await _addOrEditProduct(saved.productId);
  }

  Future<void> _pickSupplier() async {
    final picked = await PartyPickerSheet.pickSupplier(
      context,
      selectedId: _supplierId,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _supplierId = picked.id;
      _supplierNameController.text = picked.name;
      _errorBanner = null;
    });
  }

  Future<void> _saveDraft() async {
    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) {
      setState(
        () => _errorBanner = 'فعّل الجهاز وسجّل الدخول أولاً لحفظ المسودة.',
      );
      return;
    }
    final parsedDiscount = Money.parsePiastres(_invoiceDiscountController.text);
    if (parsedDiscount == null || parsedDiscount < 0) {
      setState(() => _errorBanner = 'خصم الفاتورة غير صالح.');
      return;
    }

    setState(() {
      _saving = true;
      _errorBanner = null;
      _infoBanner = null;
    });
    try {
      final draft = await ref
          .read(purchaseServiceProvider)
          .saveDraft(
            draftId: _activeDraftId,
            branchId: identity.branchId,
            createdBy: actor.id,
            supplierId: _supplierId,
            supplierName: _supplierNameController.text.trim(),
            supplierInvoiceNo: _supplierInvoiceNoController.text.trim(),
            paymentMethod: _paymentMethod,
            invoiceDiscount: parsedDiscount,
            notes: _notesController.text.trim(),
            lines: [
              for (final l in _lines)
                PurchaseDraftLine(
                  productId: l.productId,
                  productName: l.productName,
                  productUnitId: l.productUnitId,
                  unitName: l.unitName,
                  unitFactorMilli: l.unitFactorMilli,
                  quantityMilli: l.quantityMilli,
                  purchaseUnitCost: l.purchaseUnitCost,
                  lineDiscount: l.lineDiscount,
                  vatRateBp: l.productVatRateBp ?? _companyDefaultVatRateBp,
                ),
            ],
          );
      final allDrafts = await ref
          .read(purchaseServiceProvider)
          .listDrafts(branchId: identity.branchId);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _activeDraftId = draft.id;
        _draftCount = allDrafts.length;
        _infoBanner = 'تم حفظ المسودة محلياً على هذا الجهاز.';
      });
    } on Object catch (e, st) {
      debugPrint('Receiving draft save failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorBanner = 'تعذّر حفظ المسودة. حاول مرة أخرى.';
      });
    }
  }

  Future<void> _openDraftsSheet() async {
    final identity = ref.read(deviceActivationProvider).identity;
    if (identity == null) return;
    final drafts = await ref
        .read(purchaseServiceProvider)
        .listDrafts(branchId: identity.branchId);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        final textTheme = Theme.of(sheetContext).textTheme;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  0,
                  TashilSpacing.page,
                  TashilSpacing.page,
                ),
                child: Column(
                  key: const Key('receiving_drafts_sheet'),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'مسودات الاستلام المحلية',
                      style: textTheme.titleLarge,
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      'المسودات تُحفظ محلياً فقط ولا تؤثر على المخزون قبل '
                      'التأكيد.',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: TashilSpacing.md),
                    if (drafts.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: TashilSpacing.lg,
                        ),
                        child: Text(
                          'لا توجد مسودات محفوظة حالياً.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 360),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: drafts.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: TashilSpacing.xs),
                          itemBuilder: (_, index) {
                            final d = drafts[index];
                            final title = d.supplierName.isEmpty
                                ? 'مورد غير محدد'
                                : d.supplierName;
                            final paymentLabel =
                                d.paymentMethod == PurchasePaymentMethod.credit
                                ? 'آجل'
                                : 'نقدي';
                            return Card(
                              child: ListTile(
                                key: Key('receiving_draft_item_${d.id}'),
                                title: Text(title),
                                subtitle: Text(
                                  '${d.lines.length} أصناف · $paymentLabel',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      key: Key(
                                        'receiving_draft_delete_${d.id}',
                                      ),
                                      tooltip: 'حذف المسودة',
                                      icon: Icon(
                                        Icons.delete_outline,
                                        color: scheme.error,
                                      ),
                                      onPressed: () async {
                                        await ref
                                            .read(purchaseServiceProvider)
                                            .deleteDraft(d.id);
                                        drafts.removeAt(index);
                                        if (_activeDraftId == d.id) {
                                          _activeDraftId = null;
                                        }
                                        if (mounted) {
                                          setState(
                                            () => _draftCount = drafts.length,
                                          );
                                        }
                                        setSheetState(() {});
                                      },
                                    ),
                                    FilledButton.tonal(
                                      key: Key(
                                        'receiving_draft_resume_${d.id}',
                                      ),
                                      onPressed: () async {
                                        Navigator.of(sheetContext).pop();
                                        await _resumeDraft(d);
                                      },
                                      child: const Text(
                                        'استئناف',
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: TashilSpacing.sm),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text(
                          'إغلاق',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _resumeDraft(PurchaseDraft draft) async {
    setState(() {
      _busy = true;
      _errorBanner = null;
      _infoBanner = null;
    });
    try {
      final loadedLines = <_EditableReceivingLine>[];
      final skippedProductNames = <String>[];
      for (final dl in draft.lines) {
        final hydrated = await _hydrateProductForReceiving(
          dl.productId,
          preferredUnitId: dl.productUnitId,
        );
        if (hydrated == null) {
          skippedProductNames.add(dl.productName);
          continue;
        }
        hydrated
          ..productUnitId = dl.productUnitId
          ..unitName = dl.unitName
          ..unitFactorMilli = dl.unitFactorMilli
          ..quantityMilli = dl.quantityMilli
          ..purchaseUnitCost = dl.purchaseUnitCost
          ..lineDiscount = dl.lineDiscount;
        loadedLines.add(hydrated);
      }
      if (!mounted) return;
      setState(() {
        _activeDraftId = draft.id;
        _supplierId = draft.supplierId;
        _supplierNameController.text = draft.supplierName;
        _supplierInvoiceNoController.text = draft.supplierInvoiceNo ?? '';
        _paymentMethod = draft.paymentMethod;
        _invoiceDiscountController.text = draft.invoiceDiscount > 0
            ? formatPiastresForInput(draft.invoiceDiscount)
            : '';
        _notesController.text = draft.notes ?? '';
        _lines
          ..clear()
          ..addAll(loadedLines);
        if (skippedProductNames.isNotEmpty) {
          _errorBanner =
              'تم تجاهل أصناف غير موجودة أو محذوفة: '
              '${skippedProductNames.join('، ')}';
        }
        _infoBanner = 'تم تحميل المسودة.';
      });
    } on Object catch (e, st) {
      debugPrint('Receiving draft resume failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _errorBanner = 'تعذّر تحميل المسودة. حاول مرة أخرى.';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _reviewAndCommit() async {
    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) {
      setState(
        () => _errorBanner = 'فعّل الجهاز وسجّل الدخول أولاً لتأكيد الاستلام.',
      );
      return;
    }

    final supplierName = _supplierNameController.text.trim();
    if (supplierName.isEmpty) {
      setState(() => _errorBanner = 'أدخل اسم المورد أو اختره من القائمة.');
      return;
    }
    if (_lines.isEmpty) {
      setState(
        () => _errorBanner = 'أضف صنفاً واحداً على الأقل في فاتورة الاستلام.',
      );
      return;
    }

    final parsedDiscount = Money.parsePiastres(_invoiceDiscountController.text);
    if (parsedDiscount == null || parsedDiscount < 0) {
      setState(() => _errorBanner = 'خصم الفاتورة غير صالح.');
      return;
    }

    var totalPreNet = 0;
    var totalBaseQtyMilli = 0;
    for (final line in _lines) {
      final gross = roundMulDiv(
        line.purchaseUnitCost,
        line.quantityMilli,
        1000,
      );
      totalPreNet += gross - line.lineDiscount;
      totalBaseQtyMilli += line.baseQuantityMilli;
    }
    if (parsedDiscount > totalPreNet) {
      setState(
        () => _errorBanner = 'خصم الفاتورة لا يمكن أن يتجاوز صافي الفاتورة.',
      );
      return;
    }

    final liveInvoice = _computeLiveInvoice();
    final confirmed = await showReceivingReviewDialog(
      context,
      summary: ReceivingReviewSummary(
        supplierName: supplierName,
        supplierInvoiceNo: _supplierInvoiceNoController.text.trim().isEmpty
            ? null
            : _supplierInvoiceNoController.text.trim(),
        paymentMethod: _paymentMethod,
        lineCount: _lines.length,
        totalBaseQuantityMilli: totalBaseQtyMilli,
        subTotal: liveInvoice.subTotal,
        discount: liveInvoice.discount,
        tax: liveInvoice.tax,
        total: liveInvoice.total,
        pricesIncludeVat: _pricesIncludeVat,
      ),
    );
    if (!mounted || !confirmed) return;

    setState(() {
      _saving = true;
      _errorBanner = null;
      _infoBanner = null;
    });
    try {
      final prefix = identity.invoicePrefix.trim().isEmpty
          ? 'PUR'
          : 'PUR-${identity.invoicePrefix.trim().toUpperCase()}';
      final committed = await ref
          .read(purchaseServiceProvider)
          .commitPurchase(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: actor.id,
            supplierId: _supplierId,
            supplierName: supplierName,
            supplierInvoiceNo: _supplierInvoiceNoController.text.trim(),
            paymentMethod: _paymentMethod,
            invoiceDiscount: parsedDiscount,
            notes: _notesController.text.trim(),
            invoicePrefix: prefix,
            draftIdToDelete: _activeDraftId,
            lines: [
              for (final l in _lines)
                PurchaseLineInput(
                  productId: l.productId,
                  productUnitId: l.productUnitId,
                  quantityMilli: l.quantityMilli,
                  purchaseUnitCost: l.purchaseUnitCost,
                  lineDiscount: l.lineDiscount,
                  vatRateBp: l.productVatRateBp ?? _companyDefaultVatRateBp,
                ),
            ],
          );

      final allDrafts = await ref
          .read(purchaseServiceProvider)
          .listDrafts(branchId: identity.branchId);
      if (!mounted) return;

      if (widget.returnCommittedOnPost) {
        Navigator.of(context).pop(committed);
        return;
      }

      setState(() {
        _saving = false;
        _activeDraftId = null;
        _supplierId = null;
        _supplierNameController.clear();
        _supplierInvoiceNoController.clear();
        _invoiceDiscountController.clear();
        _notesController.clear();
        _paymentMethod = PurchasePaymentMethod.cash;
        _lines.clear();
        _notFoundBarcode = null;
        _draftCount = allDrafts.length;
        _infoBanner =
            'تم حفظ فاتورة الاستلام ${committed.purchaseNo} بنجاح '
            '(${Money.format(committed.total)}).';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم حفظ فاتورة الاستلام ${committed.purchaseNo}'),
        ),
      );
    } on PurchaseException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorBanner = e.messageAr;
      });
    } on Object catch (e, st) {
      debugPrint('Receiving commit failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorBanner = 'تعذّر حفظ فاتورة الاستلام. حاول مرة أخرى.';
      });
    }
  }

  static String _buildFooterBreakdown(InvoicePriceResult invoice) {
    final parts = <String>['الإجمالي: ${Money.format(invoice.subTotal)}'];
    if (invoice.discount > 0) {
      parts.add('خصم: ${Money.format(invoice.discount)}');
    }
    if (invoice.tax > 0) {
      parts.add('ضريبة: ${Money.format(invoice.tax)}');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = ref.watch(canCreateReceivingProvider);
    final canEditProducts = ref.watch(canEditProductsProvider);
    final enabledModules = ref.watch(enabledModulesProvider);
    final hasPartiesModule = enabledModules.contains(AppModule.parties);
    final identity = ref.watch(deviceActivationProvider).identity;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (!canCreate) {
      return Scaffold(
        appBar: AppBar(title: const Text('استلام بضاعة')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Column(
              key: const Key('receiving_forbidden_view'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 48, color: scheme.error),
                const SizedBox(height: TashilSpacing.md),
                Text(
                  'لا تملك صلاحية استلام البضاعة',
                  style: textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  'تحتاج صلاحية إنشاء فواتير الاستلام وتفعيل موديول الاستلام.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final liveInvoice = _computeLiveInvoice();

    return BarcodeScannerListener(
      onScan: (event) => _lookupBarcode(event.lookupBarcode),
      child: Scaffold(
        key: const Key('receiving_invoice_screen'),
        appBar: AppBar(
          title: const Text('فاتورة استلام بضاعة'),
          actions: [
            IconButton(
              key: const Key('receiving_history_button'),
              tooltip: 'فواتير الاستلام',
              icon: const Icon(Icons.history_outlined),
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RecentPurchasesScreen(),
                      ),
                    ),
            ),
            TextButton.icon(
              key: const Key('receiving_drafts_button'),
              onPressed: _saving ? null : _openDraftsSheet,
              icon: const Icon(Icons.drafts_outlined, size: 18),
              label: Text(
                _draftCount > 0 ? 'المسودات ($_draftCount)' : 'المسودات',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(TashilSpacing.page),
                children: [
                  if (identity == null) ...[
                    Card(
                      color: scheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        child: Text(
                          'الجهاز غير مفعّل بعد. فعّل الجهاز للتمكن من حفظ '
                          'فاتورة الاستلام.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: TashilSpacing.sm),
                  ],
                  if (_errorBanner != null) ...[
                    Card(
                      key: const Key('receiving_error_banner'),
                      color: scheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        child: Text(
                          _errorBanner!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: TashilSpacing.sm),
                  ],
                  if (_infoBanner != null) ...[
                    Card(
                      key: const Key('receiving_info_banner'),
                      color: scheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        child: Text(
                          _infoBanner!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: TashilSpacing.sm),
                  ],

                  // 1) Supplier & invoice header
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'بيانات المورد والفاتورة',
                                  style: textTheme.titleMedium,
                                ),
                              ),
                              if (hasPartiesModule)
                                FilledButton.tonalIcon(
                                  key: const Key(
                                    'receiving_pick_supplier_button',
                                  ),
                                  onPressed: _saving ? null : _pickSupplier,
                                  icon: const Icon(
                                    Icons.store_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'اختر مورد',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: TashilSpacing.sm),
                          TashilTextField(
                            key: const Key('receiving_supplier_name_field'),
                            controller: _supplierNameController,
                            label: 'اسم المورد',
                            isRequired: true,
                            leadingIcon: Icons.local_shipping_outlined,
                            clearable: true,
                            onChanged: (_) {
                              if (_supplierId != null) {
                                setState(() => _supplierId = null);
                              }
                            },
                          ),
                          const SizedBox(height: TashilSpacing.sm),
                          if (_supplierId != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: TashilSpacing.sm,
                              ),
                              child: _SupplierBalanceChip(
                                supplierId: _supplierId!,
                              ),
                            ),
                          if (_paymentMethod == PurchasePaymentMethod.credit &&
                              _supplierId == null)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: TashilSpacing.sm,
                              ),
                              child: Text(
                                'يجب اختيار مورد مسجل لفاتورة الاستلام الآجلة.',
                                key: const Key(
                                  'receiving_credit_supplier_hint',
                                ),
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.error,
                                ),
                              ),
                            ),
                          TashilTextField(
                            key: const Key('receiving_supplier_invoice_field'),
                            controller: _supplierInvoiceNoController,
                            label: 'رقم فاتورة المورد (اختياري)',
                            leadingIcon: Icons.receipt_long_outlined,
                            textDirection: TextDirection.ltr,
                            clearable: true,
                          ),
                          const SizedBox(height: TashilSpacing.sm),
                          SegmentedButton<PurchasePaymentMethod>(
                            key: const Key('receiving_payment_method_segment'),
                            segments: const [
                              ButtonSegment<PurchasePaymentMethod>(
                                value: PurchasePaymentMethod.cash,
                                icon: Icon(Icons.payments_outlined),
                                label: Text(
                                  'نقدي',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ButtonSegment<PurchasePaymentMethod>(
                                value: PurchasePaymentMethod.credit,
                                icon: Icon(
                                  Icons.account_balance_wallet_outlined,
                                ),
                                label: Text(
                                  'آجل',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            selected: <PurchasePaymentMethod>{_paymentMethod},
                            onSelectionChanged: (selection) {
                              if (selection.isEmpty) return;
                              setState(() => _paymentMethod = selection.first);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.md),

                  // 2) Barcode scan & product search card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'إضافة أصناف للاستلام',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: TashilSpacing.sm),
                          TashilTextField(
                            key: const Key('receiving_barcode_field'),
                            controller: _barcodeController,
                            label: 'باركود الصنف أو العبوة',
                            leadingIcon: Icons.qr_code_scanner,
                            textDirection: TextDirection.ltr,
                            trailing: IconButton(
                              key: const Key('receiving_camera_scan_button'),
                              tooltip: 'مسح بالكاميرا',
                              icon: const Icon(Icons.photo_camera_outlined),
                              onPressed: _busy ? null : _scanWithCamera,
                            ),
                          ),
                          const SizedBox(height: TashilSpacing.sm),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  key: const Key(
                                    'receiving_lookup_barcode_button',
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _lookupBarcode(
                                          _barcodeController.text,
                                        ),
                                  icon: const Icon(Icons.add, size: 18),
                                  label: const Text(
                                    'إضافة',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: TashilSpacing.sm),
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key(
                                    'receiving_search_product_button',
                                  ),
                                  onPressed: _busy ? null : _openProductSearch,
                                  icon: const Icon(Icons.search, size: 18),
                                  label: const Text(
                                    'بحث',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_notFoundBarcode != null) ...[
                            const SizedBox(height: TashilSpacing.sm),
                            Container(
                              key: const Key(
                                'receiving_barcode_not_found_card',
                              ),
                              padding: const EdgeInsets.all(TashilSpacing.sm),
                              decoration: BoxDecoration(
                                color: scheme.tertiaryContainer,
                                borderRadius: BorderRadius.circular(
                                  TashilRadius.medium,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'الباركود ${Bidi.ltr(_notFoundBarcode!)} '
                                      'غير مسجل في الأصناف.',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: scheme.onTertiaryContainer,
                                      ),
                                    ),
                                  ),
                                  if (canEditProducts) ...[
                                    const SizedBox(width: TashilSpacing.xs),
                                    FilledButton(
                                      key: const Key(
                                        'receiving_quick_add_product_button',
                                      ),
                                      onPressed: () =>
                                          _quickAddProductForBarcode(
                                            _notFoundBarcode!,
                                          ),
                                      child: const Text(
                                        'إضافة صنف',
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.md),

                  // 3) Receiving lines list
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الأصناف المضافة (${_lines.length})',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      if (_busy)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: DelayedLoadingIndicator(),
                        ),
                    ],
                  ),
                  const SizedBox(height: TashilSpacing.xs),
                  if (_lines.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.lg),
                        child: Text(
                          'امسح باركود الصنف أو ابحث عنه لإضافته إلى الفاتورة.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < _lines.length; i++) ...[
                      _ReceivingLineCard(
                        key: Key('receiving_line_card_$i'),
                        line: _lines[i],
                        computedLine: liveInvoice.lines[i],
                        onTap: () => _editExistingLine(i),
                        onDelete: () => setState(() => _lines.removeAt(i)),
                      ),
                      const SizedBox(height: TashilSpacing.xs),
                    ],

                  // 4) Optional invoice discount & notes
                  const SizedBox(height: TashilSpacing.md),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TashilTextField(
                            key: const Key('receiving_invoice_discount_field'),
                            controller: _invoiceDiscountController,
                            label: 'خصم إضافي على الفاتورة (اختياري)',
                            suffixText: Money.currency,
                            textDirection: TextDirection.ltr,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: TashilSpacing.sm),
                          TashilTextField(
                            key: const Key('receiving_notes_field'),
                            controller: _notesController,
                            label: 'ملاحظات (اختياري)',
                            lines: TextFieldLines.multi,
                            maxLines: 3,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Sticky totals footer
            Material(
              elevation: 2,
              color: scheme.surfaceContainerLow,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TashilSpacing.page,
                    TashilSpacing.sm,
                    TashilSpacing.page,
                    TashilSpacing.sm,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _buildFooterBreakdown(liveInvoice),
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: TashilSpacing.xs),
                          Text(
                            Money.format(liveInvoice.total),
                            key: const Key('receiving_footer_total'),
                            style: textTheme.titleMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: TashilSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const Key('receiving_save_draft_button'),
                              onPressed: _saving ? null : _saveDraft,
                              child: const Text(
                                'حفظ مسودة',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          Expanded(
                            child: FilledButton(
                              key: const Key('receiving_review_submit_button'),
                              onPressed: _saving ? null : _reviewAndCommit,
                              child: const Text(
                                'مراجعة وحفظ',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceivingLineCard extends StatelessWidget {
  const new({
    super.key,
    required this.line,
    required this.computedLine,
    required this.onTap,
    required this.onDelete,
  });

  final _EditableReceivingLine line;
  final LinePriceResult computedLine;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final qtyText = '${Money.qty(line.quantityMilli)} ${line.unitName}';
    final baseConversion = line.unitFactorMilli != 1000
        ? ' (= ${Money.qty(line.baseQuantityMilli)} ${line.baseUnitName})'
        : '';

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(TashilRadius.medium),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.productName,
                      style: textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: TashilSpacing.xs / 2),
                    Text(
                      '$qtyText$baseConversion × '
                      '${Money.format(line.purchaseUnitCost)}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (line.lineDiscount > 0)
                      Text(
                        'خصم السطر: -${Money.format(line.lineDiscount)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: TashilSpacing.xs),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Money.format(computedLine.lineTotal),
                    style: textTheme.titleSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    tooltip: 'حذف السطر',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: scheme.error,
                    ),
                    onPressed: onDelete,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SupplierBalanceChip extends ConsumerWidget {
  const new({required this.supplierId});

  final String supplierId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balanceAsync = ref.watch(
      partyEffectiveBalanceProvider((PartyKind.supplier, supplierId)),
    );
    final balance = balanceAsync.value ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final summary = formatPartyBalanceSummaryAr(
      kind: PartyKind.supplier,
      balancePiastres: balance,
    );
    return Container(
      key: const Key('receiving_supplier_balance_chip'),
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.sm,
        vertical: TashilSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TashilRadius.small),
      ),
      child: Row(
        children: [
          Icon(
            Icons.account_balance_wallet_outlined,
            size: 16,
            color: scheme.primary,
          ),
          const SizedBox(width: TashilSpacing.xs),
          Expanded(
            child: Text(
              'رصيد المورد: $summary',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
