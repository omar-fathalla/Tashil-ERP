import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/printing/barcode_label_service.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/catalog/domain/catalog_models.dart';
import 'package:tashil_erp/features/catalog/presentation/catalog_provider.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/barcode_label_sheet.dart';
import 'package:tashil_erp/features/products/presentation/duplicate_barcode_conflict_dialog.dart';
import 'package:tashil_erp/features/products/presentation/product_form_provider.dart';
import 'package:tashil_erp/features/scanning/barcode_scanner_listener.dart';
import 'package:tashil_erp/features/scanning/camera_barcode_scanner_screen.dart';

/// Optional callback invoked when the user taps the barcode scan icon inside a
/// barcode field (wired to ML Kit camera / external scanner in `TAS2-10` and
/// `TAS2-11`).
typedef BarcodeScanCallback = Future<String?> Function(BuildContext context);

/// M3 RTL product creation and editing screen (`TAS2-8`, `TAS2-116`,
/// Decision #23, `core-schema §3.3–§3.6`).
///
/// Key invariants:
/// - Prices are entered in EGP and converted to integer piastres without
///   `double` ([parseEgpToPiastres]).
/// - Quantities (`minStockMilli`, packaging `factorMilli`) use integer `*Milli`
///   without `double` ([parseQuantityToMilli]).
/// - Server-computed `costPrice` is read-only on edit (`core-schema §3.3`).
/// - Products cannot be deleted from the UI — only deactivated via `isActive`.
/// - Adding a new product works offline (saved locally as pending with
///   `revision = 0` and queued in `sync_outbox`). Editing an existing synced
///   product requires connectivity.
/// - `cashier` (anyone without `products.edit`) is blocked from this screen.
class ProductFormScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.productId,
    this.initialBarcode,
    this.resolvingPendingProductId,
    this.onScanBarcode,
  });

  /// `null` for creating a new product, or the ULID of an existing product.
  final String? productId;

  /// Optional barcode pre-populated when creating a new product inline (for
  /// example from an unrecognized barcode on the receiving screen, `TAS2-19`).
  final String? initialBarcode;

  /// When non-null, saving edits to [productId] discards this pending offline
  /// product (`revision == 0`) and re-points any local references to
  /// [productId] (`TAS2-116`).
  final String? resolvingPendingProductId;

  /// Optional barcode scanner trigger for primary/extra barcode fields.
  final BarcodeScanCallback? onScanBarcode;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _EditableUnit {
  new({
    required this.name,
    required this.factorMilli,
    this.id,
    this.sellingPrice,
    this.branchSellingPrice,
    this.isDefaultSale = false,
    this.isDefaultPurchase = false,
  });

  String? id;
  String name;
  int factorMilli;
  int? sellingPrice;
  int? branchSellingPrice;
  bool isDefaultSale;
  bool isDefaultPurchase;
}

class _EditableBarcode {
  new({required this.barcode, this.unitIndex, this.existingRevision});

  String barcode;
  int? unitIndex;
  int? existingRevision;
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _nameController = TextEditingController();
  final _nameEnController = TextEditingController();
  final _skuController = TextEditingController();
  final _sellingPriceController = TextEditingController();
  final _branchBasePriceController = TextEditingController();
  final _minStockController = TextEditingController(text: '0');
  final _newBarcodeController = TextEditingController();

  bool _loading = false;
  bool _saving = false;
  String? _loadError;
  String? _formError;
  String? _barcodeError;

  String? _activeProductId;
  int? _expectedRevision;
  int? _initialSellingPrice;
  int _readOnlyCostPrice = 0;
  String? _selectedCategoryId;
  String? _selectedBaseUnitId;
  bool _trackStock = true;
  bool _allowNegativeStock = true;
  bool _isWeighed = false;
  bool _isActive = true;

  int? _newBarcodeUnitIndex;
  final List<_EditableUnit> _units = <_EditableUnit>[];
  final List<_EditableBarcode> _barcodes = <_EditableBarcode>[];

  bool get _isEdit => _activeProductId != null && _activeProductId!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _activeProductId = widget.productId;
    if (_isEdit) {
      _loading = true;
      unawaited(_loadExistingProduct());
    } else if (widget.initialBarcode != null) {
      final normalized = normalizeBarcodeInput(widget.initialBarcode!);
      if (normalized.isNotEmpty) {
        _barcodes.add(_EditableBarcode(barcode: normalized));
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameEnController.dispose();
    _skuController.dispose();
    _sellingPriceController.dispose();
    _branchBasePriceController.dispose();
    _minStockController.dispose();
    _newBarcodeController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingProduct() async {
    try {
      final branchId = ref.read(deviceActivationProvider).identity?.branchId;
      var record = await ref
          .read(productRepositoryProvider)
          .loadForEdit(_activeProductId!, branchId: branchId);
      if (record == null &&
          ref.read(isOnlineProvider) &&
          ref.read(syncLifecycleProvider).isActive) {
        await ref.read(syncLifecycleProvider).triggerPull();
        if (!mounted) return;
        record = await ref
            .read(productRepositoryProvider)
            .loadForEdit(_activeProductId!, branchId: branchId);
      }
      if (!mounted) return;
      if (record == null) {
        setState(() {
          _loading = false;
          _loadError = 'الصنف المطلوب غير موجود على هذا الجهاز.';
        });
        return;
      }

      final resolvedRecord = record;
      setState(() {
        _loading = false;
        _expectedRevision = resolvedRecord.revision;
        _initialSellingPrice = resolvedRecord.sellingPrice;
        _readOnlyCostPrice = resolvedRecord.costPrice;
        _nameController.text = resolvedRecord.name;
        _nameEnController.text = resolvedRecord.nameEn ?? '';
        _skuController.text = resolvedRecord.sku ?? '';
        _selectedCategoryId = resolvedRecord.categoryId;
        _selectedBaseUnitId = resolvedRecord.baseUnitId;
        _sellingPriceController.text = formatPiastresForInput(
          resolvedRecord.sellingPrice,
        );
        _branchBasePriceController.text = resolvedRecord.branchBasePrice == null
            ? ''
            : formatPiastresForInput(resolvedRecord.branchBasePrice!);
        _minStockController.text = formatQuantityMilli(
          resolvedRecord.minStockMilli,
        );
        _trackStock = resolvedRecord.trackStock;
        _allowNegativeStock = resolvedRecord.allowNegativeStock;
        _isWeighed = resolvedRecord.isWeighed;
        _isActive = resolvedRecord.isActive;
        _units
          ..clear()
          ..addAll([
            for (final u in resolvedRecord.units)
              _EditableUnit(
                id: u.id,
                name: u.name,
                factorMilli: u.factorMilli,
                sellingPrice: u.sellingPrice,
                branchSellingPrice: u.branchSellingPrice,
                isDefaultSale: u.isDefaultSale,
                isDefaultPurchase: u.isDefaultPurchase,
              ),
          ]);
        _barcodes
          ..clear()
          ..addAll([
            for (final b in resolvedRecord.barcodes)
              _EditableBarcode(
                barcode: b.barcode,
                unitIndex: b.unitIndex,
                existingRevision: b.existingRevision,
              ),
          ]);
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'تعذّر تحميل بيانات الصنف: $error';
      });
    }
  }

  Future<void> _handleBarcodeConflict(BarcodeConflictInfo conflict) async {
    final action = await showDuplicateBarcodeConflictDialog(
      context,
      conflict: conflict,
    );
    if (!mounted || action != DuplicateBarcodeConflictAction.editExisting) {
      return;
    }
    await Navigator.of(context).pushReplacement<SavedProductResult, Object?>(
      MaterialPageRoute<SavedProductResult>(
        builder: (_) => ProductFormScreen(
          productId: conflict.existingProductId,
          resolvingPendingProductId: widget.resolvingPendingProductId,
          onScanBarcode: widget.onScanBarcode,
        ),
      ),
    );
  }

  Future<void> _addBarcodeFromInput() async {
    final raw = _newBarcodeController.text;
    final err = validateProductBarcode(raw);
    if (err != null) {
      setState(() => _barcodeError = err);
      return;
    }
    final normalized = normalizeBarcodeInput(raw);
    if (_barcodes.any((b) => b.barcode == normalized)) {
      setState(() => _barcodeError = 'الباركود $normalized مضاف بالفعل.');
      return;
    }

    final conflict = await ref
        .read(productRepositoryProvider)
        .findConflictingBarcode(
          normalized,
          excludingProductId: _activeProductId,
        );
    if (!mounted) return;
    if (conflict != null) {
      setState(
        () => _barcodeError =
            'الباركود $normalized مسجل بالفعل للصنف '
            '"${conflict.existingProductName}".',
      );
      await _handleBarcodeConflict(conflict);
      return;
    }

    setState(() {
      _barcodeError = null;
      _barcodes.add(
        _EditableBarcode(barcode: normalized, unitIndex: _newBarcodeUnitIndex),
      );
      _newBarcodeController.clear();
      _newBarcodeUnitIndex = null;
    });
  }

  Future<void> _scanIntoBarcodeField() async {
    final String? scanned;
    final customScanner = widget.onScanBarcode;
    if (customScanner != null) {
      scanned = await customScanner(context);
    } else {
      final event = await CameraBarcodeScannerScreen.scanOnce(
        context,
        title: 'مسح باركود الصنف',
      );
      scanned = event?.lookupBarcode;
    }
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    _newBarcodeController.text = normalizeBarcodeInput(scanned);
    await _addBarcodeFromInput();
  }

  Future<void> _generateInternalBarcode() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final exclude = _barcodes.map((b) => b.barcode).toSet();
      final generated = await generateUniqueInternalBarcode(
        db,
        exclude: exclude,
      );
      if (!mounted) return;
      _newBarcodeController.text = generated;
      await _addBarcodeFromInput();
    } on Object {
      if (!mounted) return;
      setState(
        () => _barcodeError = 'تعذّر توليد باركود داخلي فريد. حاول مرة أخرى.',
      );
    }
  }

  Future<void> _printBarcodeLabel(_EditableBarcode entry) async {
    if (!_isEdit || entry.existingRevision == null) return;

    final branchPrice = parseEgpToPiastres(_branchBasePriceController.text);
    final sellingPrice = parseEgpToPiastres(_sellingPriceController.text);
    final unit = entry.unitIndex == null ? null : _units[entry.unitIndex!];
    final pricePiastres =
        unit?.branchSellingPrice ??
        unit?.sellingPrice ??
        branchPrice ??
        sellingPrice;

    if (pricePiastres == null || pricePiastres <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('أدخل سعراً صالحاً أكبر من صفر قبل طباعة الليبل.'),
        ),
      );
      return;
    }

    final productName = _nameController.text.trim().isEmpty
        ? 'صنف بدون اسم'
        : _nameController.text.trim();

    final result = await BarcodeLabelPrintSheet.show(
      context,
      sheet: BarcodeLabelPrintSheet(
        productName: productName,
        options: <PrintableBarcodeOption>[
          PrintableBarcodeOption(
            barcode: entry.barcode,
            pricePiastres: pricePiastres,
            unitName: unit?.name,
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.copiesPrinted == 1
              ? 'تمت طباعة ليبل الباركود بنجاح.'
              : 'تمت طباعة ${result.copiesPrinted} ليبل باركود بنجاح.',
        ),
      ),
    );
  }

  void _removeUnitAt(int index) {
    setState(() {
      _units.removeAt(index);
      // Re-align barcode unit indices so none point to the removed unit.
      for (final b in _barcodes) {
        if (b.unitIndex == index) {
          b.unitIndex = null;
        } else if (b.unitIndex != null && b.unitIndex! > index) {
          b.unitIndex = b.unitIndex! - 1;
        }
      }
      if (_newBarcodeUnitIndex == index) {
        _newBarcodeUnitIndex = null;
      } else if (_newBarcodeUnitIndex != null &&
          _newBarcodeUnitIndex! > index) {
        _newBarcodeUnitIndex = _newBarcodeUnitIndex! - 1;
      }
    });
  }

  Future<void> _openUnitDialog({int? editIndex}) async {
    final existing = editIndex == null ? null : _units[editIndex];
    final canChangePrice = ref.read(canChangeProductPriceProvider);
    final hasBranch =
        (ref.read(deviceActivationProvider).identity?.branchId ?? '')
            .isNotEmpty;

    final result = await showDialog<_EditableUnit>(
      context: context,
      builder: (_) => _UnitEditorDialog(
        existing: existing,
        isEditProduct: _isEdit,
        canChangePrice: canChangePrice,
        hasBranch: hasBranch,
      ),
    );

    if (!mounted || result == null) return;
    setState(() {
      if (editIndex == null) {
        _units.add(result);
      } else {
        _units[editIndex] = result;
      }
    });
  }

  Future<void> _save({required List<CatalogUnit> availableUnits}) async {
    if (_saving) return;

    // If the user typed a barcode into the field without tapping "+", add it.
    if (_newBarcodeController.text.trim().isNotEmpty) {
      await _addBarcodeFromInput();
      if (_barcodeError != null) return;
    }

    final nameError = validateProductName(_nameController.text);
    if (nameError != null) {
      setState(() => _formError = nameError);
      return;
    }

    final baseUnitId =
        _selectedBaseUnitId ??
        (availableUnits.isNotEmpty ? availableUnits.first.id : null);
    if (baseUnitId == null || baseUnitId.isEmpty) {
      setState(
        () =>
            _formError = 'اختر وحدة قياس أساسية أولاً (أضف وحدة من التصنيفات).',
      );
      return;
    }

    final sellingPrice = parseEgpToPiastres(_sellingPriceController.text);
    if (sellingPrice == null) {
      setState(() => _formError = 'أدخل سعر بيع صالح بالجنيه (مثال: 35.50).');
      return;
    }

    final canChangePrice = ref.read(canChangeProductPriceProvider);
    if (_isEdit &&
        !canChangePrice &&
        _initialSellingPrice != null &&
        sellingPrice != _initialSellingPrice) {
      setState(
        () => _formError = 'ليس لديك صلاحية تغيير سعر البيع لهذا الصنف.',
      );
      return;
    }

    final minStockText = _minStockController.text.trim();
    final minStockMilli = minStockText.isEmpty
        ? 0
        : parseQuantityToMilli(minStockText);
    if (minStockMilli == null) {
      setState(() => _formError = 'الحد الأدنى للمخزون غير صالح.');
      return;
    }

    final identity = ref.read(deviceActivationProvider).identity;
    final branchId = identity?.branchId;
    final hasBranch = branchId != null && branchId.isNotEmpty;
    final isOnline = ref.read(isOnlineProvider);
    final isDeviceActivated = identity != null && !identity.isRevoked;
    final shouldCreateOffline = !_isEdit && (!isOnline || !isDeviceActivated);

    int? branchBasePrice;
    if (!shouldCreateOffline &&
        hasBranch &&
        _branchBasePriceController.text.trim().isNotEmpty) {
      branchBasePrice = parseEgpToPiastres(_branchBasePriceController.text);
      if (branchBasePrice == null) {
        setState(() => _formError = 'سعر الفرع غير صالح.');
        return;
      }
    }

    setState(() {
      _saving = true;
      _formError = null;
      _barcodeError = null;
    });

    final draft = ProductFormDraft(
      id: _activeProductId,
      expectedRevision: _expectedRevision,
      name: _nameController.text.trim(),
      nameEn: _nameEnController.text.trim().isEmpty
          ? null
          : _nameEnController.text.trim(),
      categoryId: _selectedCategoryId,
      baseUnitId: baseUnitId,
      sku: _skuController.text.trim().isEmpty
          ? null
          : _skuController.text.trim(),
      sellingPrice: sellingPrice,
      minStockMilli: minStockMilli,
      trackStock: _trackStock,
      allowNegativeStock: _allowNegativeStock,
      isWeighed: _isWeighed,
      isActive: _isActive,
      branchBasePrice: branchBasePrice,
      units: <ProductUnitDraft>[
        for (final u in _units)
          ProductUnitDraft(
            id: u.id,
            name: u.name,
            factorMilli: u.factorMilli,
            sellingPrice: u.sellingPrice,
            branchSellingPrice: u.branchSellingPrice,
            isDefaultSale: u.isDefaultSale,
            isDefaultPurchase: u.isDefaultPurchase,
          ),
      ],
      barcodes: <ProductBarcodeDraft>[
        for (final b in _barcodes)
          ProductBarcodeDraft(
            barcode: b.barcode,
            unitIndex: b.unitIndex,
            existingRevision: b.existingRevision,
          ),
      ],
    );

    try {
      final repo = ref.read(productRepositoryProvider);
      final SavedProductResult saved;
      if (shouldCreateOffline) {
        final memberId =
            ref.read(memberSessionProvider).activeMember?.id ??
            '01J00000000000000000000000';
        saved = await repo.createProductOffline(
          draft,
          createdBy: memberId,
          deviceId: identity?.deviceId,
          branchId: hasBranch ? branchId : null,
        );
      } else {
        saved = await repo.saveProduct(
          draft,
          branchId: hasBranch ? branchId : null,
        );
        final pendingToResolve = widget.resolvingPendingProductId;
        if (pendingToResolve != null &&
            pendingToResolve.isNotEmpty &&
            pendingToResolve != saved.productId) {
          await repo.resolvePendingProductConflict(
            pendingProductId: pendingToResolve,
            existingProductId: saved.productId,
          );
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ProductPartialSaveException catch (partial) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        // Carry forward the server-confirmed product ID, revision, and minted
        // unit IDs so retrying after fixing the barcode/branch-price error
        // updates the same product without creating a duplicate or hitting a
        // revision conflict (`TAS2-8`).
        _activeProductId = partial.productId;
        _expectedRevision = partial.revision;
        _initialSellingPrice = sellingPrice;
        for (var i = 0; i < _units.length && i < partial.unitIds.length; i++) {
          _units[i].id = partial.unitIds[i];
        }
        if (partial.cause.kind == UpsertMasterErrorKind.alreadyExists) {
          _barcodeError = partial.cause.messageAr;
        } else {
          _formError = partial.cause.messageAr;
        }
      });
      if (partial.cause.barcodeConflict != null) {
        await _handleBarcodeConflict(partial.cause.barcodeConflict!);
      }
    } on ProductIntegrityException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (error.kind == ProductIntegrityErrorKind.duplicateBarcode) {
          _barcodeError = error.messageAr;
        } else {
          _formError = error.messageAr;
        }
      });
      if (error.barcodeConflict != null) {
        await _handleBarcodeConflict(error.barcodeConflict!);
      }
    } on UpsertMasterException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (error.kind == UpsertMasterErrorKind.alreadyExists) {
          _barcodeError = error.messageAr;
        } else {
          _formError = error.messageAr;
        }
      });
      if (error.barcodeConflict != null) {
        await _handleBarcodeConflict(error.barcodeConflict!);
      }
    }
  }

  String _unitSummarySubtitle(_EditableUnit unit) {
    final factor = formatQuantityMilli(unit.factorMilli);
    if (unit.sellingPrice == null) return 'المعامل: $factor';
    final price = formatPiastresForInput(unit.sellingPrice!);
    return 'المعامل: $factor · سعر: $price ج.م';
  }

  @override
  Widget build(BuildContext context) {
    final isOnline = ref.watch(isOnlineProvider);
    final canEdit = ref.watch(canEditProductsProvider);
    final canChangePrice = ref.watch(canChangeProductPriceProvider);
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CatalogCategory>[];
    final units = ref.watch(unitsStreamProvider).value ?? const <CatalogUnit>[];
    final identity = ref.watch(
      deviceActivationProvider.select((s) => s.identity),
    );
    final branchId = identity?.branchId;
    final hasBranch = branchId != null && branchId.isNotEmpty;
    final isDeviceActivated = identity != null && !identity.isRevoked;
    final willCreateOffline = !_isEdit && (!isOnline || !isDeviceActivated);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (!canEdit) {
      return Scaffold(
        appBar: AppBar(title: Text(_isEdit ? 'تعديل صنف' : 'إضافة صنف جديد')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(TashilSpacing.page),
            child: _OfflineNoticeBanner(
              key: Key('product_form_readonly_banner'),
              message: 'ليس لديك صلاحية إضافة أو تعديل الأصناف.',
            ),
          ),
        ),
      );
    }

    final effectiveBaseUnitId =
        _selectedBaseUnitId != null &&
            units.any((u) => u.id == _selectedBaseUnitId)
        ? _selectedBaseUnitId
        : (units.isNotEmpty ? units.first.id : null);

    final effectiveCategoryId =
        _selectedCategoryId != null &&
            categories.any((c) => c.id == _selectedCategoryId)
        ? _selectedCategoryId
        : null;

    final canSubmit =
        canEdit && !_saving && !_loading && (!_isEdit || isOnline);

    return BarcodeScannerListener(
      enabled: canEdit && !_saving && !_loading,
      onScan: (event) {
        _newBarcodeController.text = event.lookupBarcode;
        unawaited(_addBarcodeFromInput());
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_isEdit ? 'تعديل صنف' : 'إضافة صنف جديد')),
        body: _loading
            ? const Center(child: DelayedLoadingIndicator())
            : _loadError != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.page),
                  child: Text(_loadError!, textAlign: TextAlign.center),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  TashilSpacing.md,
                  TashilSpacing.page,
                  TashilSpacing.xl,
                ),
                children: [
                  if (willCreateOffline) ...[
                    const _OfflineNoticeBanner(
                      key: Key('product_form_offline_banner'),
                      message:
                          'سيُحفظ الصنف محلياً كصنف معلق ويعمل فوراً في البحث '
                          'والبيع، وستتم مزامنته تلقائياً عند الاتصال.',
                    ),
                    const SizedBox(height: TashilSpacing.md),
                  ] else if (_isEdit && !isOnline) ...[
                    const _OfflineNoticeBanner(
                      key: Key('product_form_offline_banner'),
                      message:
                          'تعديل الأصناف المسجّلة متاح عند الاتصال بالإنترنت '
                          'فقط. أعد الاتصال بالشبكة لحفظ التعديلات.',
                    ),
                    const SizedBox(height: TashilSpacing.md),
                  ],
                  if (_formError != null) ...[
                    Card(
                      color: scheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.md),
                        child: Text(
                          _formError!,
                          key: const Key('product_form_error_banner'),
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: TashilSpacing.md),
                  ],

                  // 1. Core identity fields.
                  TashilTextField(
                    key: const Key('product_form_name_field'),
                    controller: _nameController,
                    label: 'اسم الصنف (عربي) *',
                    enabled: canEdit && !_saving,
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                  TashilTextField(
                    key: const Key('product_form_name_en_field'),
                    controller: _nameEnController,
                    label: 'الاسم الإنجليزي (اختياري)',
                    enabled: canEdit && !_saving,
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                  TashilTextField(
                    key: const Key('product_form_sku_field'),
                    controller: _skuController,
                    label: 'كود الصنف الداخلي SKU (اختياري)',
                    enabled: canEdit && !_saving,
                  ),
                  const SizedBox(height: TashilSpacing.md),

                  // 2. Category & Base Unit selectors.
                  DropdownButtonFormField<String?>(
                    key: const Key('product_form_category_dropdown'),
                    initialValue: effectiveCategoryId,
                    decoration: const InputDecoration(
                      labelText: 'التصنيف (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        child: Text('بدون تصنيف'),
                      ),
                      for (final c in categories)
                        DropdownMenuItem<String?>(
                          value: c.id,
                          child: Text(c.name),
                        ),
                    ],
                    onChanged: canEdit && !_saving
                        ? (v) => setState(() => _selectedCategoryId = v)
                        : null,
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                  DropdownButtonFormField<String>(
                    key: const Key('product_form_unit_dropdown'),
                    initialValue: effectiveBaseUnitId,
                    decoration: const InputDecoration(
                      labelText: 'الوحدة الأساسية *',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final u in units)
                        DropdownMenuItem<String>(
                          value: u.id,
                          child: Text(u.name),
                        ),
                    ],
                    onChanged: canEdit && !_saving
                        ? (v) => setState(() => _selectedBaseUnitId = v)
                        : null,
                  ),
                  const SizedBox(height: TashilSpacing.md),

                  // 3. Pricing (EGP -> integer piastres) & read-only costPrice.
                  TashilTextField(
                    key: const Key('product_form_price_field'),
                    controller: _sellingPriceController,
                    label: 'سعر البيع الافتراضي (جنيه) *',
                    enabled:
                        canEdit && !_saving && (!_isEdit || canChangePrice),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  if (_isEdit && !canChangePrice) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      'تعديل السعر يتطلب صلاحية تغيير الأسعار.',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (hasBranch) ...[
                    const SizedBox(height: TashilSpacing.sm),
                    TashilTextField(
                      key: const Key('product_form_branch_price_field'),
                      controller: _branchBasePriceController,
                      label: 'سعر الفرع الحالي (جنيه — اختياري)',
                      enabled: canEdit && !_saving && canChangePrice,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ],
                  if (_isEdit) ...[
                    const SizedBox(height: TashilSpacing.sm),
                    Card(
                      key: const Key('product_form_cost_card'),
                      child: ListTile(
                        leading: const Icon(Icons.calculate_outlined),
                        title: const Text('متوسط التكلفة (للقراءة فقط)'),
                        subtitle: const Text(
                          'يُحسب تلقائياً على الخادم من فواتير الاستلام',
                        ),
                        trailing: MoneyText(
                          _readOnlyCostPrice,
                          style: textTheme.titleSmall,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: TashilSpacing.sm),
                  TashilTextField(
                    key: const Key('product_form_min_stock_field'),
                    controller: _minStockController,
                    label: 'الحد الأدنى للمخزون (تنبيه)',
                    enabled: canEdit && !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.md),

                  // 4. Packaging units (`products.units[]`).
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'وحدات العبوة (${_units.length})',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      TextButton.icon(
                        key: const Key('product_form_add_unit_button'),
                        onPressed: canEdit && !_saving ? _openUnitDialog : null,
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة وحدة'),
                      ),
                    ],
                  ),
                  if (_units.isEmpty)
                    Text(
                      'اختياري: أضف عبوات مثل "باكت 6" أو "كرتونة 12" '
                      'بمعاملها.',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  else
                    for (var i = 0; i < _units.length; i++)
                      Card(
                        key: Key('product_form_unit_tile_$i'),
                        child: ListTile(
                          title: Text(_units[i].name),
                          subtitle: Text(_unitSummarySubtitle(_units[i])),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'تعديل الوحدة',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: canEdit && !_saving
                                    ? () => _openUnitDialog(editIndex: i)
                                    : null,
                              ),
                              IconButton(
                                tooltip: 'حذف الوحدة',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: canEdit && !_saving
                                    ? () => _removeUnitAt(i)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                  const SizedBox(height: TashilSpacing.md),

                  // 5. Barcodes (`productBarcodes/{barcode}`).
                  Text(
                    'أكواد الباركود (${_barcodes.length})',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: TashilSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TashilTextField(
                          key: const Key('product_form_barcode_field'),
                          controller: _newBarcodeController,
                          label: 'أضف باركود (أو امسح بالقارئ)',
                          enabled: canEdit && !_saving,
                        ),
                      ),
                      const SizedBox(width: TashilSpacing.xs),
                      IconButton.filledTonal(
                        key: const Key('product_form_generate_barcode_button'),
                        tooltip: 'توليد باركود داخلي',
                        onPressed: canEdit && !_saving
                            ? _generateInternalBarcode
                            : null,
                        icon: const Icon(Icons.auto_awesome_outlined),
                      ),
                      const SizedBox(width: TashilSpacing.xs),
                      IconButton.filledTonal(
                        key: const Key('product_form_scan_barcode_button'),
                        tooltip: 'مسح الباركود',
                        onPressed: canEdit && !_saving
                            ? _scanIntoBarcodeField
                            : null,
                        icon: const Icon(Icons.qr_code_scanner),
                      ),
                      const SizedBox(width: TashilSpacing.xs),
                      IconButton.filledTonal(
                        key: const Key('product_form_add_barcode_button'),
                        tooltip: 'إضافة الباركود',
                        onPressed: canEdit && !_saving
                            ? _addBarcodeFromInput
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  if (_units.isNotEmpty) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    DropdownButtonFormField<int?>(
                      key: const Key('product_form_barcode_unit_dropdown'),
                      initialValue: _newBarcodeUnitIndex,
                      decoration: const InputDecoration(
                        labelText: 'وحدة الباركود الجديد',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          child: Text('الوحدة الأساسية'),
                        ),
                        for (var i = 0; i < _units.length; i++)
                          DropdownMenuItem<int?>(
                            value: i,
                            child: Text(_units[i].name),
                          ),
                      ],
                      onChanged: canEdit && !_saving
                          ? (v) => setState(() => _newBarcodeUnitIndex = v)
                          : null,
                    ),
                  ],
                  if (_barcodeError != null) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      _barcodeError!,
                      key: const Key('product_form_barcode_error'),
                      style: textTheme.bodySmall?.copyWith(color: scheme.error),
                    ),
                  ],
                  const SizedBox(height: TashilSpacing.xs),
                  for (var i = 0; i < _barcodes.length; i++)
                    Card(
                      key: Key(
                        'product_form_barcode_tile_${_barcodes[i].barcode}',
                      ),
                      child: ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: const EdgeInsetsDirectional.only(
                          start: TashilSpacing.md,
                          end: TashilSpacing.xs,
                        ),
                        title: Text(
                          Bidi.ltr(_barcodes[i].barcode),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          _barcodes[i].unitIndex == null
                              ? 'الوحدة الأساسية'
                              : _units[_barcodes[i].unitIndex!].name,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: Key(
                                'product_form_print_barcode_'
                                '${_barcodes[i].barcode}',
                              ),
                              visualDensity: VisualDensity.compact,
                              tooltip:
                                  _isEdit &&
                                      _barcodes[i].existingRevision != null
                                  ? 'طباعة ليبل باركود'
                                  : 'احفظ الصنف أولاً لطباعة الليبل',
                              icon: const Icon(Icons.print_outlined),
                              onPressed:
                                  !_saving &&
                                      _isEdit &&
                                      _barcodes[i].existingRevision != null
                                  ? () => _printBarcodeLabel(_barcodes[i])
                                  : null,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'إزالة الباركود',
                              icon: const Icon(Icons.close),
                              onPressed: canEdit && !_saving
                                  ? () => setState(() => _barcodes.removeAt(i))
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: TashilSpacing.md),

                  // 6. Status & inventory flags (NO delete — deactivate only).
                  SwitchListTile(
                    key: const Key('product_form_active_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('الصنف نشط'),
                    subtitle: const Text(
                      'لا يمكن حذف الأصناف — عطّل الصنف لإخفائه من البيع.',
                    ),
                    value: _isActive,
                    onChanged: canEdit && !_saving
                        ? (v) => setState(() => _isActive = v)
                        : null,
                  ),
                  SwitchListTile(
                    key: const Key('product_form_track_stock_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تتبع المخزون'),
                    value: _trackStock,
                    onChanged: canEdit && !_saving
                        ? (v) => setState(() => _trackStock = v)
                        : null,
                  ),
                  SwitchListTile(
                    key: const Key('product_form_allow_negative_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('السماح بالبيع مع مخزون سالب'),
                    value: _allowNegativeStock,
                    onChanged: canEdit && !_saving
                        ? (v) => setState(() => _allowNegativeStock = v)
                        : null,
                  ),
                  SwitchListTile(
                    key: const Key('product_form_weighed_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('صنف موزون (باركود ميزان)'),
                    value: _isWeighed,
                    onChanged: canEdit && !_saving
                        ? (v) => setState(() => _isWeighed = v)
                        : null,
                  ),
                  const SizedBox(height: TashilSpacing.lg),

                  FilledButton.icon(
                    key: const Key('product_form_save_button'),
                    onPressed: canSubmit
                        ? () => _save(availableUnits: units)
                        : null,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_isEdit ? 'حفظ التعديلات' : 'حفظ الصنف'),
                  ),
                ],
              ),
      ),
    );
  }
}

class _UnitEditorDialog extends StatefulWidget {
  const new({
    required this.isEditProduct,
    required this.canChangePrice,
    required this.hasBranch,
    this.existing,
  });

  final _EditableUnit? existing;
  final bool isEditProduct;
  final bool canChangePrice;
  final bool hasBranch;

  @override
  State<_UnitEditorDialog> createState() => _UnitEditorDialogState();
}

class _UnitEditorDialogState extends State<_UnitEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _factorCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _branchPriceCtrl;
  late bool _defaultSale;
  late bool _defaultPurchase;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _factorCtrl = TextEditingController(
      text: e == null ? '' : formatQuantityMilli(e.factorMilli),
    );
    _priceCtrl = TextEditingController(
      text: e?.sellingPrice == null
          ? ''
          : formatPiastresForInput(e!.sellingPrice!),
    );
    _branchPriceCtrl = TextEditingController(
      text: e?.branchSellingPrice == null
          ? ''
          : formatPiastresForInput(e!.branchSellingPrice!),
    );
    _defaultSale = e?.isDefaultSale ?? false;
    _defaultPurchase = e?.isDefaultPurchase ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _factorCtrl.dispose();
    _priceCtrl.dispose();
    _branchPriceCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final factor = parseQuantityToMilli(_factorCtrl.text);
    if (name.isEmpty) {
      setState(() => _error = 'اسم الوحدة مطلوب.');
      return;
    }
    if (factor == null || factor <= 0) {
      setState(() => _error = 'أدخل معاملاً صحيحاً أكبر من صفر.');
      return;
    }
    int? unitPrice;
    if (_priceCtrl.text.trim().isNotEmpty) {
      unitPrice = parseEgpToPiastres(_priceCtrl.text);
      if (unitPrice == null) {
        setState(() => _error = 'سعر الوحدة غير صالح.');
        return;
      }
    }
    int? branchPrice;
    if (widget.hasBranch && _branchPriceCtrl.text.trim().isNotEmpty) {
      branchPrice = parseEgpToPiastres(_branchPriceCtrl.text);
      if (branchPrice == null) {
        setState(() => _error = 'سعر الفرع للوحدة غير صالح.');
        return;
      }
    }
    Navigator.of(context).pop(
      _EditableUnit(
        id: widget.existing?.id,
        name: name,
        factorMilli: factor,
        sellingPrice: unitPrice,
        branchSellingPrice: branchPrice,
        isDefaultSale: _defaultSale,
        isDefaultPurchase: _defaultPurchase,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null ? 'إضافة وحدة عبوة' : 'تعديل وحدة عبوة',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TashilTextField(
              key: const Key('product_unit_name_field'),
              controller: _nameCtrl,
              label: 'اسم الوحدة (مثال: كرتونة 12)',
            ),
            const SizedBox(height: TashilSpacing.sm),
            TashilTextField(
              key: const Key('product_unit_factor_field'),
              controller: _factorCtrl,
              label: 'المعامل (عدد الوحدات الأساسية)',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            TashilTextField(
              key: const Key('product_unit_price_field'),
              controller: _priceCtrl,
              label: 'سعر الوحدة بالجنيه (اختياري)',
              enabled: !widget.isEditProduct || widget.canChangePrice,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            if (widget.hasBranch) ...[
              const SizedBox(height: TashilSpacing.sm),
              TashilTextField(
                key: const Key('product_unit_branch_price_field'),
                controller: _branchPriceCtrl,
                label: 'سعر الفرع للوحدة بالجنيه (اختياري)',
                enabled: widget.canChangePrice,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            ],
            const SizedBox(height: TashilSpacing.xs),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('وحدة بيع افتراضية'),
              value: _defaultSale,
              onChanged: (v) => setState(() => _defaultSale = v ?? false),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('وحدة شراء افتراضية'),
              value: _defaultPurchase,
              onChanged: (v) => setState(() => _defaultPurchase = v ?? false),
            ),
            if (_error != null) ...[
              const SizedBox(height: TashilSpacing.xs),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const Key('product_unit_dialog_save'),
          onPressed: _submit,
          child: const Text('حفظ الوحدة'),
        ),
      ],
    );
  }
}

class _OfflineNoticeBanner extends StatelessWidget {
  const new({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined, color: scheme.onSecondaryContainer),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
