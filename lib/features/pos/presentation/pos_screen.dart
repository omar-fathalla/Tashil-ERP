import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/design/layout.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/dialogs.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';
import 'package:tashil_erp/features/catalog/domain/catalog_models.dart';
import 'package:tashil_erp/features/catalog/presentation/catalog_provider.dart';
import 'package:tashil_erp/features/parties/presentation/party_picker_sheet.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/offers_screen.dart';
import 'package:tashil_erp/features/pos/presentation/pos_held_carts_sheet.dart';
import 'package:tashil_erp/features/pos/presentation/pos_invoice_discount_sheet.dart';
import 'package:tashil_erp/features/pos/presentation/pos_line_editor_sheet.dart';
import 'package:tashil_erp/features/pos/presentation/pos_payment_screen.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_search_provider.dart';
import 'package:tashil_erp/features/scanning/barcode_scanner_listener.dart';
import 'package:tashil_erp/features/scanning/camera_barcode_scanner_screen.dart';
import 'package:tashil_erp/features/scanning/camera_scanner_provider.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

/// Compact-window tab switch on [PosScreen] (`< 840dp`, SUNMI V3 360dp).
enum PosCompactTab {
  catalog('الأصناف'),
  cart('السلة');

  new(this.labelAr);

  final String labelAr;
}

/// Primary POS selling & cart screen optimized for one-handed speed on SUNMI
/// V3 (`360×780` dp / `720×1600` px portrait, RTL) and two-pane desktop/tablet
/// windows (`>= 840dp`) (`TAS2-22`, `docs/plan/steps/11-pos-shifts.md`).
///
/// Features:
/// - Global external Bluetooth/USB keyboard-wedge barcode scan via
///   [BarcodeScannerListener] and rear-camera ML Kit scan via
///   [CameraBarcodeScannerScreen], including EAN-13 scale barcodes.
/// - Instant offline Arabic/English/SKU/barcode search + category filter chips
///   + pinned quick-pick favorites grid.
/// - Duplicate item scans/taps automatically increment line quantity.
/// - Tap any cart line to edit decimal/integer quantity, switch packaging unit,
///   adjust unit price or line discount (strictly permission-gated with Manager
///   PIN Override for cashiers), or delete the line.
/// - Invoice-level discount (amount or %) distributed proportionally per
///   `core-schema §1.4` and permission-gated.
/// - Customer selector defaulting to Cash Customer (`عميل نقدي`), local-only
///   held carts, and always-visible grand total in the pinned bottom
///   [CheckoutBar].
class PosScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.onCheckout,
    this.initialTab = PosCompactTab.catalog,
  });

  /// Invoked when the cashier taps `دفع` on a non-empty cart (`TAS2-23` wires
  /// the payment screen here).
  final Future<void> Function(BuildContext context, PosCartState cart)?
  onCheckout;

  /// Initial tab shown on compact viewports (`< 840dp`).
  final PosCompactTab initialTab;

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _searchController = TextEditingController();
  late PosCompactTab _compactTab;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _compactTab = widget.initialTab;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? get _activeBranchId =>
      ref.read(deviceActivationProvider).identity?.branchId;

  Future<void> _handleScanEvent(ScanEvent event) async {
    if (!mounted) return;
    final repo = ref.read(productSearchRepositoryProvider);
    final result = await ref
        .read(posCartProvider.notifier)
        .addFromScanEvent(event, searchRepo: repo, branchId: _activeBranchId);
    if (!mounted) return;

    if (!result.found) {
      showTashilSnackBar(context, result.errorMessageAr ?? 'الصنف غير موجود.');
      return;
    }

    final added = result.addResult!;
    unawaited(HapticFeedback.selectionClick());
    final qtyText = Money.qty(added.line.quantityMilli);
    final suffix = added.stockWarning ? ' (الرصيد غير كافٍ)' : '';
    showTashilSnackBar(
      context,
      added.incrementedExisting
          ? 'تمت زيادة ${added.line.productName} ($qtyText)$suffix'
          : 'أُضيف ${added.line.productName} ($qtyText)$suffix',
    );
  }

  Future<void> _openCameraScanner() async {
    final event = await CameraBarcodeScannerScreen.scanOnce(
      context,
      title: 'مسح باركود للبيع',
    );
    if (!mounted || event == null) return;
    await _handleScanEvent(event);
  }

  Future<void> _submitSearchQuery(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final scaleConfig = ref.read(scaleBarcodeConfigProvider);
    final nowMs = ref.read(clockProvider)().toUtc().millisecondsSinceEpoch;
    final candidateEvent = ScanEvent.fromRaw(
      rawValue: trimmed,
      format: ScanFormat.other,
      source: ScanSource.keyboardWedge,
      scannedAtMs: nowMs,
      scaleConfig: scaleConfig,
    );
    final repo = ref.read(productSearchRepositoryProvider);
    final result = await ref
        .read(posCartProvider.notifier)
        .addFromScanEvent(
          candidateEvent,
          searchRepo: repo,
          branchId: _activeBranchId,
        );
    if (!mounted) return;

    if (result.found) {
      _searchController.clear();
      ref.read(posSearchQueryProvider.notifier).clear();
      final added = result.addResult!;
      unawaited(HapticFeedback.selectionClick());
      showTashilSnackBar(
        context,
        added.incrementedExisting
            ? 'تمت زيادة ${added.line.productName} '
                  '(${Money.qty(added.line.quantityMilli)})'
            : 'أُضيف ${added.line.productName}',
      );
    }
  }

  Future<void> _tapProductHit(ProductSearchHit hit) async {
    if (_isBusy) return;
    final repo = ref.read(productSearchRepositoryProvider);
    final added = await ref
        .read(posCartProvider.notifier)
        .addProductSelection(hit, searchRepo: repo, branchId: _activeBranchId);
    if (!mounted) return;
    unawaited(HapticFeedback.selectionClick());
    if (added.stockWarning) {
      showTashilSnackBar(
        context,
        'تنبيه: كمية ${added.line.productName} تتجاوز الرصيد المتاح.',
      );
    }
  }

  Future<void> _toggleFavorite(String productId) async {
    final pinned = await ref
        .read(posLocalStoreProvider)
        .toggleFavorite(productId);
    if (!mounted) return;
    showTashilSnackBar(
      context,
      pinned ? 'أُضيف الصنف للمفضلة.' : 'أُزيل الصنف من المفضلة.',
    );
  }

  Future<void> _pickCustomer() async {
    final current = ref.read(posCartProvider).customer;
    final picked = await PartyPickerSheet.pickCustomer(
      context,
      selectedId: current.id,
    );
    if (!mounted || picked == null) return;
    ref
        .read(posCartProvider.notifier)
        .setCustomer(PosCartCustomer.fromCustomerView(picked));
  }

  Future<PosOverrideApproval?> _requestOverride({
    required String permission,
    required String action,
    required String actionLabelAr,
    int? requestedDiscountBp,
    String? entityId,
  }) async {
    final decision = await authorizeSensitiveAction(
      context,
      ref,
      permission: permission,
      action: action,
      actionLabelAr: actionLabelAr,
      requestedDiscountBp: requestedDiscountBp,
      entityType: 'sale_cart',
      entityId: entityId,
    );
    if (!decision.isAllowed) return null;
    final approver = decision.approvedBy ?? decision.actor;
    if (approver == null) return null;
    return PosOverrideApproval(
      approverId: approver.id,
      approverName: approver.displayName,
    );
  }

  Future<void> _openLineEditor(PosCartLine line) async {
    final repo = ref.read(productSearchRepositoryProvider);
    final details = await repo.getProductDetails(
      line.productId,
      branchId: _activeBranchId,
    );
    if (!mounted) return;

    final unitChoices = <PosUnitChoice>[
      if (details != null) ...[
        PosUnitChoice(
          name: details.summary.baseUnitName,
          factorMilli: 1000,
          catalogPricePiastres: details.summary.resolvedPrice,
        ),
        for (final u in details.units)
          PosUnitChoice(
            productUnitId: u.id,
            name: u.name,
            factorMilli: u.factorMilli,
            catalogPricePiastres: u.resolvedPrice,
          ),
      ] else
        PosUnitChoice(
          productUnitId: line.productUnitId,
          name: line.unitName,
          factorMilli: line.unitFactorMilli,
          catalogPricePiastres: line.catalogUnitPrice,
        ),
    ];

    final canOverridePrice = ref.read(canOverridePricePosProvider);
    final canDiscount = ref.read(canDiscountPosProvider);
    final member = ref.read(memberSessionProvider).activeMember;
    final role = ref.read(activeMemberRoleProvider).value;
    final maxDiscountBp =
        (member?.roleId == SystemRoleId.owner || role?.isOwner == true)
        ? 10000
        : (role?.maxDiscountBp ?? 0);
    final cart = ref.read(posCartProvider);
    final activeOffers =
        ref.read(activeOffersProvider).value ?? const <ScheduledOffer>[];
    final nowMs = ref.read(clockProvider)().toUtc().millisecondsSinceEpoch;

    final result = await showModalBottomSheet<PosLineEditorResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PosLineEditorSheet(
        line: line,
        unitChoices: unitChoices,
        pricesIncludeVat: cart.pricesIncludeVat,
        canOverridePrice: canOverridePrice,
        canDiscount: canDiscount,
        maxDiscountBp: maxDiscountBp,
        activeOffers: activeOffers,
        nowMs: nowMs,
        branchId: _activeBranchId,
        onRequestPriceOverride: () => _requestOverride(
          permission: AppPermission.posPriceOverride,
          action: 'sale.price_override',
          actionLabelAr: 'تعديل سعر ${line.productName}',
          entityId: line.productId,
        ),
        onRequestDiscountOverride: (bp) => _requestOverride(
          permission: AppPermission.posDiscount,
          action: 'sale.discount',
          actionLabelAr: 'خصم على ${line.productName}',
          requestedDiscountBp: bp,
          entityId: line.productId,
        ),
      ),
    );

    if (!mounted || result == null) return;
    final controller = ref.read(posCartProvider.notifier);
    if (result.deleted) {
      controller.removeLine(line.lineKey);
      showTashilSnackBar(context, 'تم حذف ${line.productName} من السلة.');
      return;
    }

    controller.updateLine(
      lineKey: line.lineKey,
      productUnitId: result.productUnitId,
      clearProductUnitId: result.productUnitId == null,
      unitName: result.unitName,
      unitFactorMilli: result.unitFactorMilli,
      quantityMilli: result.quantityMilli,
      catalogUnitPrice: result.catalogUnitPrice,
      unitPrice: result.unitPrice,
      lineDiscount: result.lineDiscount,
      approvedBy: result.approvedBy,
      approvedByName: result.approvedByName,
    );
  }

  Future<void> _openInvoiceDiscountSheet() async {
    final cart = ref.read(posCartProvider);
    if (cart.isEmpty) {
      showTashilSnackBar(context, 'أضف أصنافاً للسلة قبل تطبيق خصم الفاتورة.');
      return;
    }

    final canDiscount = ref.read(canDiscountPosProvider);
    final member = ref.read(memberSessionProvider).activeMember;
    final role = ref.read(activeMemberRoleProvider).value;
    final maxDiscountBp =
        (member?.roleId == SystemRoleId.owner || role?.isOwner == true)
        ? 10000
        : (role?.maxDiscountBp ?? 0);

    final result = await showModalBottomSheet<PosInvoiceDiscountResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PosInvoiceDiscountSheet(
        cart: cart,
        canDiscount: canDiscount,
        maxDiscountBp: maxDiscountBp,
        onAuthorizeDiscount: (bp) => _requestOverride(
          permission: AppPermission.posDiscount,
          action: 'sale.discount',
          actionLabelAr: 'خصم على إجمالي الفاتورة',
          requestedDiscountBp: bp,
        ),
      ),
    );

    if (!mounted || result == null) return;
    ref
        .read(posCartProvider.notifier)
        .setInvoiceDiscount(
          result.invoiceDiscountPiastres,
          approvedBy: result.approvedBy,
          approvedByName: result.approvedByName,
        );
  }

  Future<void> _holdCurrentCart() async {
    final cart = ref.read(posCartProvider);
    if (cart.isEmpty) return;

    final nowMs = ref.read(clockProvider)().toUtc().millisecondsSinceEpoch;
    final heldId = UlidFactory().next(nowMs);
    final held = ref
        .read(posCartProvider.notifier)
        .buildHeldCart(
          id: heldId,
          branchId: _activeBranchId ?? '',
          createdAtMs: nowMs,
        );

    await ref.read(posLocalStoreProvider).saveHeldCart(held);
    ref.read(posCartProvider.notifier).clearCart();
    if (!mounted) return;
    showTashilSnackBar(context, 'تم تعليق الفاتورة محلياً.');
  }

  Future<void> _openHeldCartsSheet() async {
    final heldCarts =
        ref.read(posHeldCartsProvider).value ?? const <PosHeldCart>[];
    final selection = await showModalBottomSheet<PosHeldCartSelection>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PosHeldCartsSheet(heldCarts: heldCarts),
    );
    if (!mounted || selection == null) return;

    final store = ref.read(posLocalStoreProvider);
    if (selection.action == PosHeldCartAction.delete) {
      await store.deleteHeldCart(selection.cart.id);
      if (mounted) {
        showTashilSnackBar(context, 'تم حذف الفاتورة المعلقة.');
      }
      return;
    }

    // Restore: if active cart is non-empty, park it first so no cashier work is
    // silently overwritten.
    final activeCart = ref.read(posCartProvider);
    if (activeCart.isNotEmpty) {
      final nowMs = ref.read(clockProvider)().toUtc().millisecondsSinceEpoch;
      final parked = ref
          .read(posCartProvider.notifier)
          .buildHeldCart(
            id: UlidFactory().next(nowMs),
            branchId: _activeBranchId ?? '',
            createdAtMs: nowMs,
          );
      await store.saveHeldCart(parked);
    }

    ref.read(posCartProvider.notifier).restoreHeldCart(selection.cart);
    await store.deleteHeldCart(selection.cart.id);
    if (!mounted) return;
    setState(() => _compactTab = PosCompactTab.cart);
    showTashilSnackBar(context, 'تم استرجاع الفاتورة المعلقة.');
  }

  Future<void> _confirmClearCart() async {
    final cart = ref.read(posCartProvider);
    if (cart.isEmpty) return;

    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('مسح السلة الحالية؟'),
        content: Text(
          'سيتم إزالة ${cart.lineCount} أصناف والعودة للعميل النقدي.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    ref.read(posCartProvider.notifier).clearCart();
    showTashilSnackBar(context, 'تم مسح السلة.');
  }

  Future<void> _handleCheckout() async {
    final cart = ref.read(posCartProvider);
    if (cart.isEmpty || _isBusy) return;
    setState(() => _isBusy = true);
    try {
      if (widget.onCheckout != null) {
        await widget.onCheckout!(context, cart);
      } else {
        var shiftId = ref.read(activeShiftIdProvider);
        if (shiftId == null) {
          final opened = await ShiftScreen.showOpenShiftSheet(context);
          if (!mounted || opened == null) return;
          shiftId = opened.id;
        }
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
        final completed = await Navigator.of(context).push<CommittedSale>(
          MaterialPageRoute<CommittedSale>(
            builder: (_) => PosPaymentScreen(cart: cart, shiftId: shiftId),
          ),
        );
        if (mounted && completed != null) {
          setState(() => _compactTab = PosCompactTab.catalog);
        }
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keep scheduled offers stream active while on POS so automatic cart
    // discounts update live (`TAS2-38`).
    ref.watch(activeOffersProvider);
    final cart = ref.watch(posCartProvider);
    final totals = cart.totals;
    final canSell = ref.watch(canSellPosProvider);
    final activeShiftId = ref.watch(activeShiftIdProvider);
    final heldCarts =
        ref.watch(posHeldCartsProvider).value ?? const <PosHeldCart>[];
    final breakpoint = TashilBreakpoint.of(context);
    final isWide = breakpoint >= TashilBreakpoint.expanded;

    return BarcodeScannerListener(
      onScan: (event) => unawaited(_handleScanEvent(event)),
      child: Scaffold(
        key: const Key('pos_screen'),
        appBar: AppBar(
          title: const Text('نقطة البيع'),
          actions: [
            IconButton(
              key: const Key('pos_camera_scan_button'),
              tooltip: 'مسح باركود بالكاميرا',
              icon: const Icon(Icons.qr_code_scanner_outlined),
              onPressed: _openCameraScanner,
            ),
            IconButton(
              key: const Key('pos_sales_history_button'),
              tooltip: 'سجل الفواتير',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SalesHistoryScreen(),
                ),
              ),
            ),
            IconButton(
              key: const Key('pos_held_carts_button'),
              tooltip: 'الفواتير المعلقة',
              onPressed: _openHeldCartsSheet,
              icon: Badge.count(
                count: heldCarts.length,
                isLabelVisible: heldCarts.isNotEmpty,
                child: const Icon(Icons.pause_circle_outline),
              ),
            ),
            PopupMenuButton<String>(
              key: const Key('pos_overflow_menu_button'),
              tooltip: 'خيارات السلة',
              onSelected: (value) {
                switch (value) {
                  case 'shift':
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ShiftScreen(),
                      ),
                    );
                  case 'offers':
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const OffersScreen(),
                      ),
                    );
                  case 'discount':
                    unawaited(_openInvoiceDiscountSheet());
                  case 'hold':
                    unawaited(_holdCurrentCart());
                  case 'clear':
                    unawaited(_confirmClearCart());
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem<String>(
                  value: 'shift',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.point_of_sale_outlined),
                    title: Text('الوردية والدرج'),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'offers',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.local_offer_outlined),
                    title: Text('العروض والخصومات'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'discount',
                  enabled: cart.isNotEmpty,
                  child: const ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.percent_outlined),
                    title: Text('خصم الفاتورة'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'hold',
                  enabled: cart.isNotEmpty,
                  child: const ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.pause_outlined),
                    title: Text('تعليق السلة'),
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'clear',
                  enabled: cart.isNotEmpty,
                  child: const ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_sweep_outlined),
                    title: Text('مسح السلة'),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (activeShiftId == null)
              _PosNoShiftBanner(
                onOpenShift: () =>
                    unawaited(ShiftScreen.showOpenShiftSheet(context)),
              ),
            Expanded(
              child: isWide
                  ? Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: _buildCatalogPane(context, cart),
                        ),
                        const VerticalDivider(width: 1),
                        SizedBox(
                          width: breakpoint.fixedPaneWidth ?? 360,
                          child: Column(
                            children: [
                              _buildContextStrip(context, cart),
                              const Divider(height: 1),
                              Expanded(
                                child: _buildCartPane(context, cart, totals),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildContextStrip(context, cart),
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            TashilSpacing.page,
                            TashilSpacing.xs,
                            TashilSpacing.page,
                            TashilSpacing.sm,
                          ),
                          child: ButtonGroup<PosCompactTab>(
                            key: const Key('pos_compact_tab_group'),
                            variant: ButtonGroupVariant.connected,
                            size: ButtonGroupSize.xs,
                            selected: {_compactTab},
                            onSelectionChanged: (sel) {
                              if (sel.isEmpty) return;
                              setState(() => _compactTab = sel.first);
                            },
                            items: [
                              const ButtonGroupItem(
                                value: PosCompactTab.catalog,
                                label: 'الأصناف',
                                icon: Icons.grid_view_outlined,
                              ),
                              ButtonGroupItem(
                                value: PosCompactTab.cart,
                                label: cart.isEmpty
                                    ? 'السلة'
                                    : 'السلة (${cart.lineCount})',
                                icon: Icons.shopping_cart_outlined,
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: _compactTab == PosCompactTab.catalog
                              ? _buildCatalogPane(context, cart)
                              : _buildCartPane(context, cart, totals),
                        ),
                      ],
                    ),
            ),
          ],
        ),
        bottomNavigationBar: _PosPersistentCheckoutBar(
          cart: cart,
          totals: totals,
          canSell: canSell,
          isBusy: _isBusy,
          onPay: (cart.isNotEmpty && canSell && !_isBusy)
              ? _handleCheckout
              : null,
          onTapSummary: isWide
              ? null
              : () => setState(() => _compactTab = PosCompactTab.cart),
        ),
      ),
    );
  }

  Widget _buildContextStrip(BuildContext context, PosCartState cart) {
    final scheme = Theme.of(context).colorScheme;
    final hasDiscount = cart.clampedInvoiceDiscount > 0;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        TashilSpacing.page,
        TashilSpacing.xs,
        TashilSpacing.page,
        TashilSpacing.xs,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: TashilSpacing.sm,
          children: [
            ActionChip(
              key: const Key('pos_customer_chip'),
              avatar: Icon(
                cart.customer.isCashCustomer
                    ? Icons.payments_outlined
                    : Icons.person_outline,
                size: 18,
              ),
              label: Text(cart.customer.name),
              onPressed: _pickCustomer,
            ),
            ActionChip(
              key: const Key('pos_invoice_discount_chip'),
              avatar: Icon(
                Icons.percent_outlined,
                size: 18,
                color: hasDiscount ? scheme.primary : null,
              ),
              label: Text(
                hasDiscount
                    ? 'خصم ${Money.amount(cart.clampedInvoiceDiscount)}'
                    : 'خصم فاتورة',
              ),
              onPressed: _openInvoiceDiscountSheet,
            ),
            if (cart.isNotEmpty)
              ActionChip(
                key: const Key('pos_hold_cart_chip'),
                avatar: const Icon(Icons.pause_outlined, size: 18),
                label: const Text('تعليق'),
                onPressed: _holdCurrentCart,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCatalogPane(BuildContext context, PosCartState cart) {
    final categoriesAsync = ref.watch(activeCategoriesStreamProvider);
    final selectedFilter = ref.watch(posCatalogFilterProvider);
    final productsAsync = ref.watch(posCatalogProductsProvider);
    final favoriteIds =
        ref.watch(posFavoriteProductIdsProvider).value ?? const <String>[];
    final favoriteSet = favoriteIds.toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            TashilSpacing.page,
            0,
            TashilSpacing.page,
            TashilSpacing.sm,
          ),
          child: TextField(
            key: const Key('pos_search_field'),
            controller: _searchController,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: 'ابحث بالاسم أو الباركود',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      key: const Key('pos_search_clear_button'),
                      tooltip: 'مسح البحث',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _searchController.clear();
                        ref.read(posSearchQueryProvider.notifier).clear();
                        setState(() {});
                      },
                    )
                  : null,
            ),
            onChanged: (value) {
              ref.read(posSearchQueryProvider.notifier).update(value);
              setState(() {});
            },
            onSubmitted: (value) => unawaited(_submitSearchQuery(value)),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: TashilSpacing.page,
            ),
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: TashilSpacing.sm,
                ),
                child: FilterChip(
                  key: const Key('pos_filter_all'),
                  selected: selectedFilter == null,
                  label: const Text('الكل'),
                  onSelected: (_) =>
                      ref.read(posCatalogFilterProvider.notifier).select(null),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: TashilSpacing.sm,
                ),
                child: FilterChip(
                  key: const Key('pos_filter_favorites'),
                  selected: selectedFilter == kPosFavoritesCategoryId,
                  avatar: const Icon(Icons.star_outline, size: 18),
                  label: const Text('المفضلة'),
                  onSelected: (_) => ref
                      .read(posCatalogFilterProvider.notifier)
                      .select(kPosFavoritesCategoryId),
                ),
              ),
              for (final cat
                  in categoriesAsync.value ?? const <CatalogCategory>[])
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: TashilSpacing.sm,
                  ),
                  child: FilterChip(
                    key: Key('pos_filter_category_${cat.id}'),
                    selected: selectedFilter == cat.id,
                    label: Text(cat.name),
                    onSelected: (_) => ref
                        .read(posCatalogFilterProvider.notifier)
                        .select(cat.id),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: TashilSpacing.xs),
        Expanded(
          child: productsAsync.when(
            loading: () => const Center(child: DelayedLoadingIndicator()),
            error: (err, _) => Center(
              child: EmptyState(
                icon: Icons.error_outline,
                title: 'تعذّر تحميل الأصناف',
                message: '$err',
              ),
            ),
            data: (products) {
              if (products.isEmpty) {
                final isFavView = selectedFilter == kPosFavoritesCategoryId;
                return Center(
                  child: EmptyState(
                    icon: isFavView
                        ? Icons.star_border
                        : Icons.inventory_2_outlined,
                    title: isFavView
                        ? 'لا توجد أصناف مفضلة بعد'
                        : 'لا توجد أصناف مطابقة',
                    message: isFavView
                        ? 'اضغط على النجمة في أي صنف لتثبيته هنا للبيع السريع.'
                        : 'جرّب البحث باسم آخر أو مسح الباركود.',
                  ),
                );
              }
              return LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount = constraints.maxWidth >= 720
                      ? 4
                      : constraints.maxWidth >= 500
                      ? 3
                      : 2;
                  return GridView.builder(
                    key: const Key('pos_product_grid'),
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      TashilSpacing.page,
                      TashilSpacing.xs,
                      TashilSpacing.page,
                      TashilSpacing.lg,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: TashilSpacing.sm,
                      crossAxisSpacing: TashilSpacing.sm,
                      mainAxisExtent: 128,
                    ),
                    itemCount: products.length,
                    itemBuilder: (context, index) {
                      final hit = products[index];
                      final qtyInCart = cart.quantityMilliForProduct(
                        hit.productId,
                      );
                      return _PosProductGridCard(
                        hit: hit,
                        quantityInCartMilli: qtyInCart,
                        isFavorite: favoriteSet.contains(hit.productId),
                        onTap: () => unawaited(_tapProductHit(hit)),
                        onToggleFavorite: () =>
                            unawaited(_toggleFavorite(hit.productId)),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCartPane(
    BuildContext context,
    PosCartState cart,
    InvoicePriceResult totals,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (cart.isEmpty) {
      return Center(
        child: EmptyState(
          icon: Icons.shopping_cart_outlined,
          title: 'السلة فارغة',
          message: 'امسح باركود أو اختر أصنافاً من الشبكة للبدء في البيع.',
          action: FilledButton.tonal(
            key: const Key('pos_empty_browse_button'),
            onPressed: () =>
                setState(() => _compactTab = PosCompactTab.catalog),
            child: const Text('تصفح الأصناف'),
          ),
        ),
      );
    }

    return ListView(
      key: const Key('pos_cart_list'),
      padding: const EdgeInsetsDirectional.only(bottom: TashilSpacing.lg),
      children: [
        for (var i = 0; i < cart.lines.length; i++) ...[
          if (i > 0)
            const Divider(
              height: 1,
              indent: TashilDividerInset.both,
              endIndent: TashilDividerInset.both,
            ),
          _PosCartLineRow(
            line: cart.lines[i],
            computedLine: totals.lines[i],
            onTap: () => unawaited(_openLineEditor(cart.lines[i])),
            onQuantityChanged: (nextMilli) => ref
                .read(posCartProvider.notifier)
                .setLineQuantity(cart.lines[i].lineKey, nextMilli),
            onRemove: () {
              final removedName = cart.lines[i].productName;
              ref
                  .read(posCartProvider.notifier)
                  .removeLine(cart.lines[i].lineKey);
              showTashilSnackBar(context, 'تم حذف $removedName من السلة.');
            },
          ),
        ],
        const Divider(height: TashilSpacing.md),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: TashilSpacing.page,
            vertical: TashilSpacing.xs,
          ),
          child: Card(
            elevation: 0,
            color: scheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Column(
                spacing: TashilSpacing.xs,
                children: [
                  _CartSummaryRow(
                    label: 'المجموع الفرعي',
                    piastres: totals.subTotal,
                  ),
                  if (cart.totalOfferDiscount > 0)
                    _CartSummaryRow(
                      label: 'خصم العروض التلقائية',
                      piastres: -cart.totalOfferDiscount,
                      valueColor: scheme.primary,
                    ),
                  if (totals.discount > 0)
                    _CartSummaryRow(
                      label: 'إجمالي الخصم',
                      piastres: -totals.discount,
                      valueColor: scheme.error,
                    ),
                  if (totals.tax > 0)
                    _CartSummaryRow(
                      label: cart.pricesIncludeVat
                          ? 'الضريبة (شاملة)'
                          : 'ضريبة القيمة المضافة',
                      piastres: totals.tax,
                    ),
                  if (cart.approvedByName != null) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        Expanded(
                          child: Text(
                            'اعتماد المدير: ${cart.approvedByName}',
                            style: text.labelMedium?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PosProductGridCard extends StatelessWidget {
  const new({
    required this.hit,
    required this.quantityInCartMilli,
    required this.isFavorite,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final ProductSearchHit hit;
  final int quantityInCartMilli;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final inCart = quantityInCartMilli > 0;

    return Card(
      key: Key('pos_product_card_${hit.productId}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: inCart ? scheme.primaryContainer : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TashilRadius.medium),
        side: BorderSide(
          color: inCart ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      hit.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(
                        color: inCart
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: IconButton(
                      key: Key('pos_fav_toggle_${hit.productId}'),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tooltip: isFavorite
                          ? 'إزالة من المفضلة'
                          : 'إضافة للمفضلة',
                      onPressed: onToggleFavorite,
                      icon: Icon(
                        isFavorite ? Icons.star : Icons.star_border,
                        size: 20,
                        color: isFavorite
                            ? scheme.tertiary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Wrap(
                spacing: TashilSpacing.xs,
                runSpacing: TashilSpacing.xs,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MoneyText(
                    hit.resolvedPrice,
                    style: text.titleSmall?.copyWith(
                      color: inCart
                          ? scheme.onPrimaryContainer
                          : scheme.primary,
                    ),
                  ),
                  if (inCart)
                    Container(
                      key: Key('pos_product_cart_qty_${hit.productId}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: TashilSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(TashilRadius.full),
                      ),
                      child: Text(
                        '×${Money.qty(quantityInCartMilli)}',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onPrimary,
                        ),
                      ),
                    )
                  else if (hit.trackStock && hit.availableStockMilli != null)
                    StockBadge(
                      quantityMilli: hit.availableStockMilli!,
                      minStockMilli: hit.minStockMilli,
                      unit: hit.displayUnitName,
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

class _PosCartLineRow extends StatelessWidget {
  const new({
    required this.line,
    required this.computedLine,
    required this.onTap,
    required this.onQuantityChanged,
    required this.onRemove,
  });

  final PosCartLine line;
  final LinePriceResult computedLine;
  final VoidCallback onTap;
  final ValueChanged<int> onQuantityChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final stepMilli = line.allowsFractional ? 500 : 1000;

    return Dismissible(
      key: ValueKey('pos_cart_dismiss_${line.lineKey}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        color: scheme.errorContainer,
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: TashilSpacing.xl),
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      child: InkWell(
        key: Key('pos_cart_line_${line.lineKey}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            TashilSpacing.page,
            TashilSpacing.sm,
            TashilSpacing.sm,
            TashilSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      line.productName,
                      style: text.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: TashilSpacing.sm,
                    ),
                    child: MoneyText(
                      computedLine.lineTotal,
                      style: text.titleMedium?.copyWith(color: scheme.primary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TashilSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: TashilSpacing.sm,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${Money.amount(line.unitPrice)} / ${line.unitName}',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (line.priceOverridden)
                          Text(
                            'سعر معدّل',
                            style: text.labelSmall?.copyWith(
                              color: scheme.tertiary,
                            ),
                          ),
                        if (line.hasOffer)
                          Container(
                            key: Key('pos_cart_line_offer_${line.lineKey}'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: TashilSpacing.xs,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(
                                TashilRadius.small,
                              ),
                            ),
                            child: Text(
                              'عرض: ${line.offerName ?? ''} '
                              '(-${Money.amount(line.offerDiscount)})',
                              style: text.labelSmall?.copyWith(
                                color: scheme.onSecondaryContainer,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        if (line.lineDiscount > 0)
                          Text(
                            'خصم ${Money.amount(line.lineDiscount)}',
                            style: text.labelSmall?.copyWith(
                              color: scheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                  QtyStepper(
                    key: Key('pos_cart_stepper_${line.lineKey}'),
                    quantityMilli: line.quantityMilli,
                    stepMilli: stepMilli,
                    minMilli: line.allowsFractional ? 1 : 1000,
                    onChanged: onQuantityChanged,
                  ),
                  IconButton(
                    key: Key('pos_cart_delete_${line.lineKey}'),
                    tooltip: 'حذف السطر',
                    icon: Icon(Icons.delete_outline, color: scheme.error),
                    onPressed: onRemove,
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

class _CartSummaryRow extends StatelessWidget {
  const new({required this.label, required this.piastres, this.valueColor});

  final String label;
  final int piastres;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: text.bodyMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        MoneyText(
          piastres,
          style: text.bodyMedium?.copyWith(color: valueColor),
        ),
      ],
    );
  }
}

class _PosPersistentCheckoutBar extends StatelessWidget {
  const new({
    required this.cart,
    required this.totals,
    required this.canSell,
    required this.isBusy,
    required this.onPay,
    this.onTapSummary,
  });

  final PosCartState cart;
  final InvoicePriceResult totals;
  final bool canSell;
  final bool isBusy;
  final VoidCallback? onPay;
  final VoidCallback? onTapSummary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Material(
      key: const Key('pos_checkout_bar'),
      color: scheme.surfaceContainer,
      elevation: 2,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(TashilRadius.small),
                  onTap: onTapSummary,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: TashilSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${cart.lineCount} صنف',
                            key: const Key('pos_checkout_item_count'),
                            style: text.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (totals.discount > 0)
                            Text(
                              'خصم ${Money.amount(totals.discount)}',
                              key: const Key('pos_checkout_discount_label'),
                              style: text.labelMedium?.copyWith(
                                color: scheme.error,
                              ),
                            ),
                        ],
                      ),
                      MoneyText(
                        totals.total,
                        key: const Key('pos_checkout_total_text'),
                        style: text.headlineSmall?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: TashilSpacing.md),
              FilledButton.icon(
                key: const Key('pos_pay_button'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(132, TashilSizes.posButtonHeight),
                ),
                onPressed: onPay,
                icon: isBusy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.payments_outlined),
                label: const Text('دفع'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosNoShiftBanner extends StatelessWidget {
  const new({required this.onOpenShift});

  final VoidCallback onOpenShift;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Container(
      key: const Key('pos_no_shift_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.page,
        vertical: TashilSpacing.xs,
      ),
      color: scheme.errorContainer,
      child: Row(
        spacing: TashilSpacing.sm,
        children: [
          Icon(
            Icons.warning_amber_outlined,
            size: 20,
            color: scheme.onErrorContainer,
          ),
          Expanded(
            child: Text(
              'لا توجد وردية مفتوحة للبيع.',
              style: text.labelLarge?.copyWith(color: scheme.onErrorContainer),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton(
            key: const Key('pos_open_shift_button'),
            onPressed: onOpenShift,
            child: const Text(
              'فتح وردية',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
