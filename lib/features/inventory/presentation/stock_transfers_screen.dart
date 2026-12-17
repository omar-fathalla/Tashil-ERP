import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';

enum _TransferDirectionTab {
  incoming('الواردة'),
  outgoing('الصادرة');

  new(this.labelAr);

  final String labelAr;
}

/// Inter-branch & multi-warehouse stock transfers screen optimized for
/// SUNMI V3 (`360×780` dp portrait, RTL, `TAS2-41`).
///
/// - **الواردة (Incoming):** lists transfers addressed to this branch;
///   in-transit transfers can be confirmed with full or short-receipt
///   quantities, creating an immutable `transferReceipts` doc + `TRANSFER_IN`
///   stock movements.
/// - **الصادرة (Outgoing):** lists transfers sent from this branch with live
///   status (`في الطريق`, `تم الاستلام`, `استلام ناقص`) and lets authorized
///   staff dispatch new transfers (`TRANSFER_OUT`).
class StockTransfersScreen extends ConsumerStatefulWidget {
  const new({super.key, this.branchId, this.deviceId, this.actorMemberId});

  final String? branchId;
  final String? deviceId;
  final String? actorMemberId;

  @override
  ConsumerState<StockTransfersScreen> createState() =>
      _StockTransfersScreenState();
}

class _StockTransfersScreenState extends ConsumerState<StockTransfersScreen> {
  _TransferDirectionTab _tab = _TransferDirectionTab.incoming;
  bool _refreshingDirectory = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_refreshBranchesDirectory(force: false));
    });
  }

  Future<void> _refreshBranchesDirectory({required bool force}) async {
    if (_refreshingDirectory) return;
    if (!ref.read(isOnlineProvider)) return;
    _refreshingDirectory = true;
    try {
      await ref
          .read(pullWorkerProvider)
          .refreshCompanyBranchesDirectory(force: force);
      if (force) {
        final lifecycle = ref.read(syncLifecycleProvider);
        if (lifecycle.isActive) {
          await lifecycle.triggerPull();
        }
      }
    } on Object catch (_) {
      // Fail softly when offline or when Firebase is unavailable.
    } finally {
      _refreshingDirectory = false;
    }
  }

  static String _formatQtyMilli(int milli) {
    final neg = milli < 0;
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final frac = abs % 1000;
    final sign = neg ? '-' : '';
    if (frac == 0) return '$sign$whole';
    final fracStr = frac
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '$sign$whole.$fracStr';
  }

  Future<void> _openSendTransferSheet({
    required String currentBranchId,
    required String deviceId,
    required String actorMemberId,
    required String invoicePrefix,
    required List<BranchOption> destinations,
  }) async {
    final committed = await showModalBottomSheet<CommittedStockTransfer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SendTransferSheet(
        fromBranchId: currentBranchId,
        deviceId: deviceId,
        actorMemberId: actorMemberId,
        invoicePrefix: invoicePrefix,
        destinations: destinations,
      ),
    );
    if (!mounted || committed == null) return;
    setState(() => _tab = _TransferDirectionTab.outgoing);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم إرسال التحويل ${committed.transferNo} بنجاح.'),
      ),
    );
  }

  Future<void> _openReceiveTransferSheet({
    required StockTransferView transfer,
    required String receivingBranchId,
    required String deviceId,
    required String actorMemberId,
  }) async {
    final receipt = await showModalBottomSheet<CommittedTransferReceipt>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ReceiveTransferSheet(
        transfer: transfer,
        receivingBranchId: receivingBranchId,
        deviceId: deviceId,
        actorMemberId: actorMemberId,
      ),
    );
    if (!mounted || receipt == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          receipt.hasShortage
              ? 'تم تأكيد الاستلام مع تسجيل عجز في الكمية.'
              : 'تم تأكيد استلام التحويل وإضافة الرصيد للفرع.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canManage = ref.watch(canManageTransfersProvider);
    final activation = ref.watch(deviceActivationProvider);
    final activeMemberId = ref.watch(activeMemberIdProvider);
    final branchId =
        widget.branchId ??
        ref.watch(activeInventoryBranchIdProvider) ??
        activation.identity?.branchId ??
        '';
    final deviceId = widget.deviceId ?? activation.identity?.deviceId ?? '';
    final invoicePrefix = activation.identity?.invoicePrefix ?? 'TR';
    final actorMemberId = widget.actorMemberId ?? activeMemberId ?? '';

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (!canManage) {
      return Scaffold(
        appBar: AppBar(title: const Text('التحويل بين الفروع')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية التحويل بين الفروع والمخازن.',
              key: const Key('stock_transfers_forbidden'),
              style: text.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    if (branchId.trim().isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('التحويل بين الفروع')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'الجهاز غير مربوط بفرع حالياً — يرجى تفعيل الجهاز أولاً.',
              key: const Key('stock_transfers_unactivated'),
              style: text.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final branches =
        ref.watch(activeCompanyBranchesProvider).value ??
        const <BranchOption>[];
    final destinations = branches
        .where((b) => b.id != branchId)
        .toList(growable: false);
    final syncFailures =
        ref.watch(transferSyncFailuresProvider).value ??
        const <TransferSyncFailure>[];
    final transfersAsync = ref.watch(branchStockTransfersProvider(branchId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('التحويل بين الفروع'),
        actions: [
          IconButton(
            key: const Key('stock_transfers_refresh_btn'),
            tooltip: 'تحديث',
            onPressed: () => _refreshBranchesDirectory(force: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('stock_transfers_new_fab'),
        onPressed:
            destinations.isEmpty || deviceId.isEmpty || actorMemberId.isEmpty
            ? null
            : () => _openSendTransferSheet(
                currentBranchId: branchId,
                deviceId: deviceId,
                actorMemberId: actorMemberId,
                invoicePrefix: invoicePrefix,
                destinations: destinations,
              ),
        icon: const Icon(Icons.swap_horiz),
        label: const Text(
          'تحويل جديد',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.page,
              TashilSpacing.sm,
              TashilSpacing.page,
              TashilSpacing.xs,
            ),
            child: SegmentedButton<_TransferDirectionTab>(
              key: const Key('stock_transfers_tab_segment'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment<_TransferDirectionTab>(
                  value: _TransferDirectionTab.incoming,
                  label: Text(
                    'الواردة',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ButtonSegment<_TransferDirectionTab>(
                  value: _TransferDirectionTab.outgoing,
                  label: Text(
                    'الصادرة',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              selected: <_TransferDirectionTab>{_tab},
              onSelectionChanged: (sel) => setState(() => _tab = sel.first),
            ),
          ),
          if (syncFailures.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.page,
                vertical: TashilSpacing.xs,
              ),
              child: Card(
                key: const Key('stock_transfers_sync_error_banner'),
                margin: EdgeInsets.zero,
                color: scheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: TashilSpacing.sm,
                    children: [
                      Icon(Icons.error_outline, color: scheme.onErrorContainer),
                      Expanded(
                        child: Text(
                          syncFailures.first.messageAr,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (destinations.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.page,
                vertical: TashilSpacing.xs,
              ),
              child: Card(
                margin: EdgeInsets.zero,
                color: scheme.surfaceContainerHigh,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Text(
                    'لا توجد فروع أو مخازن أخرى نشطة حالياً للتحويل إليها.',
                    key: const Key('stock_transfers_no_destinations'),
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: transfersAsync.when(
              loading: () => const Center(child: LoadingIndicator()),
              error: (_, _) => Center(
                child: Text(
                  'تعذّر تحميل التحويلات المخزنية.',
                  style: text.bodyMedium?.copyWith(color: scheme.error),
                ),
              ),
              data: (allTransfers) {
                final visible = allTransfers
                    .where((t) {
                      return _tab == _TransferDirectionTab.incoming
                          ? t.toBranchId == branchId
                          : t.fromBranchId == branchId;
                    })
                    .toList(growable: false);

                if (visible.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () => _refreshBranchesDirectory(force: true),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.sizeOf(context).height * 0.45,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(TashilSpacing.lg),
                              child: Text(
                                _tab == _TransferDirectionTab.incoming
                                    ? 'لا توجد تحويلات واردة لهذا الفرع حالياً.'
                                    : 'لا توجد تحويلات صادرة من هذا الفرع بعد.',
                                key: const Key('stock_transfers_empty_state'),
                                style: text.bodyLarge?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () => _refreshBranchesDirectory(force: true),
                  child: ListView.separated(
                    key: const Key('stock_transfers_list'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(
                      TashilSpacing.page,
                      TashilSpacing.xs,
                      TashilSpacing.page,
                      TashilSizes.posButtonHeight + TashilSpacing.lg,
                    ),
                    itemCount: visible.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: TashilSpacing.sm),
                    itemBuilder: (context, index) {
                      final item = visible[index];
                      final canReceive =
                          _tab == _TransferDirectionTab.incoming &&
                          !item.isReceived &&
                          deviceId.isNotEmpty &&
                          actorMemberId.isNotEmpty;
                      return _TransferCard(
                        transfer: item,
                        formatQty: _formatQtyMilli,
                        onReceive: canReceive
                            ? () => _openReceiveTransferSheet(
                                transfer: item,
                                receivingBranchId: branchId,
                                deviceId: deviceId,
                                actorMemberId: actorMemberId,
                              )
                            : null,
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TransferCard extends StatelessWidget {
  const new({required this.transfer, required this.formatQty, this.onReceive});

  final StockTransferView transfer;
  final String Function(int milli) formatQty;
  final VoidCallback? onReceive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final (Color badgeBg, Color badgeFg) = switch (transfer.status) {
      StockTransferStatus.inTransit => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      StockTransferStatus.received => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      StockTransferStatus.receivedWithShortage => (
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
    };

    return Card(
      key: Key('transfer_card_${transfer.id}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.xs,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    Bidi.ltr(transfer.transferNo),
                    style: text.titleSmall,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TashilSpacing.sm,
                    vertical: TashilSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(TashilRadius.small),
                  ),
                  child: Text(
                    transfer.status.labelAr,
                    style: text.labelSmall?.copyWith(color: badgeFg),
                  ),
                ),
              ],
            ),
            Text(
              '${transfer.fromBranchName} ← ${transfer.toBranchName}',
              style: text.bodyMedium,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: TashilSpacing.sm,
              children: [
                Expanded(
                  child: Text(
                    'الأصناف: ${transfer.lines.length} · الكمية: '
                    '${formatQty(transfer.totalSentMilli)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  Money.format(transfer.totalCostPiastres),
                  style: text.labelMedium,
                ),
              ],
            ),
            if (transfer.hasSyncRejection)
              Text(
                (transfer.receiptSyncError ?? '').contains(
                      'transfer_already_received',
                    )
                    ? 'رفض الخادم الاستلام المكرر: '
                          'تم الاستلام مسبقاً من جهاز آخر.'
                    : 'تعذّرت مزامنة هذا التحويل مع الخادم.',
                key: Key('transfer_card_sync_error_${transfer.id}'),
                style: text.labelSmall?.copyWith(color: scheme.error),
              ),
            if (transfer.isReceived &&
                (transfer.totalDiscrepancyMilli ?? 0) > 0)
              Text(
                'المستلم: ${formatQty(transfer.totalReceivedMilli ?? 0)} · '
                'عجز: ${formatQty(transfer.totalDiscrepancyMilli ?? 0)}',
                style: text.labelSmall?.copyWith(color: scheme.error),
              ),
            if (onReceive != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  key: Key('transfer_receive_btn_${transfer.id}'),
                  onPressed: onReceive,
                  child: const Text(
                    'استلام',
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
  }
}

class _DraftTransferLine {
  new({
    required this.productId,
    required this.productName,
    required this.quantityMilli,
  });

  final String productId;
  final String productName;
  int quantityMilli;
}

class _SendTransferSheet extends ConsumerStatefulWidget {
  const new({
    required this.fromBranchId,
    required this.deviceId,
    required this.actorMemberId,
    required this.invoicePrefix,
    required this.destinations,
  });

  final String fromBranchId;
  final String deviceId;
  final String actorMemberId;
  final String invoicePrefix;
  final List<BranchOption> destinations;

  @override
  ConsumerState<_SendTransferSheet> createState() => _SendTransferSheetState();
}

class _SendTransferSheetState extends ConsumerState<_SendTransferSheet> {
  late String _selectedToBranchId;
  final List<_DraftTransferLine> _lines = <_DraftTransferLine>[];
  final _notesController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedToBranchId = widget.destinations.first.id;
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickProduct() async {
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
    final selected = picked;
    if (!mounted || selected == null) return;
    setState(() {
      final idx = _lines.indexWhere((l) => l.productId == selected.productId);
      if (idx >= 0) {
        _lines[idx].quantityMilli += 1000;
      } else {
        _lines.add(
          _DraftTransferLine(
            productId: selected.productId,
            productName: selected.name,
            quantityMilli: 1000,
          ),
        );
      }
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(stockTransferServiceProvider)
          .sendTransfer(
            fromBranchId: widget.fromBranchId,
            toBranchId: _selectedToBranchId,
            deviceId: widget.deviceId,
            createdBy: widget.actorMemberId,
            invoicePrefix: widget.invoicePrefix,
            notes: _notesController.text,
            lines: _lines
                .map(
                  (l) => StockTransferLineInput(
                    productId: l.productId,
                    quantityMilli: l.quantityMilli,
                  ),
                )
                .toList(growable: false),
          );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on StockTransferException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        TashilSpacing.page,
        TashilSpacing.md,
        TashilSpacing.page,
        TashilSpacing.md + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Text('إرسال تحويل جديد', style: text.titleMedium),
            DropdownButtonFormField<String>(
              key: const Key('transfer_dest_branch_dropdown'),
              initialValue: _selectedToBranchId,
              decoration: const InputDecoration(
                labelText: 'الفرع / المخزن المستلم',
              ),
              items: [
                for (final b in widget.destinations)
                  DropdownMenuItem<String>(value: b.id, child: Text(b.name)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _selectedToBranchId = v);
              },
            ),
            OutlinedButton.icon(
              key: const Key('transfer_add_product_btn'),
              onPressed: _pickProduct,
              icon: const Icon(Icons.add),
              label: const Text(
                'إضافة صنف',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (var i = 0; i < _lines.length; i++)
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _lines[i].productName,
                          style: text.bodyMedium,
                        ),
                      ),
                      IconButton(
                        onPressed: _lines[i].quantityMilli > 1000
                            ? () => setState(
                                () => _lines[i].quantityMilli -= 1000,
                              )
                            : () => setState(() => _lines.removeAt(i)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text(
                        '${_lines[i].quantityMilli ~/ 1000}',
                        style: text.titleSmall,
                      ),
                      IconButton(
                        onPressed: () =>
                            setState(() => _lines[i].quantityMilli += 1000),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                ),
              ),
            TashilTextField(
              controller: _notesController,
              label: 'ملاحظات (اختياري)',
              maxLines: 2,
            ),
            if (_error != null)
              Text(
                _error!,
                style: text.bodySmall?.copyWith(color: scheme.error),
              ),
            FilledButton(
              key: const Key('transfer_send_submit_btn'),
              onPressed: _submitting ? null : _submit,
              child: const Text(
                'إرسال التحويل',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiveTransferSheet extends ConsumerStatefulWidget {
  const new({
    required this.transfer,
    required this.receivingBranchId,
    required this.deviceId,
    required this.actorMemberId,
  });

  final StockTransferView transfer;
  final String receivingBranchId;
  final String deviceId;
  final String actorMemberId;

  @override
  ConsumerState<_ReceiveTransferSheet> createState() =>
      _ReceiveTransferSheetState();
}

class _ReceiveTransferSheetState extends ConsumerState<_ReceiveTransferSheet> {
  late final Map<String, TextEditingController> _qtyControllers;
  final _notesController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _qtyControllers = <String, TextEditingController>{
      for (final line in widget.transfer.lines)
        line.productId: TextEditingController(
          text: _formatDecimalInput(line.quantityMilli),
        ),
    };
  }

  static String _formatDecimalInput(int milli) {
    final whole = milli ~/ 1000;
    final frac = milli % 1000;
    if (frac == 0) return '$whole';
    final f = frac.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '$whole.$f';
  }

  @override
  void dispose() {
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    _notesController.dispose();
    super.dispose();
  }

  static int? _parseQtyMilli(String raw) {
    final cleaned = Money.normalizeInput(raw).trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    final match = RegExp(r'^(\d{0,9})(?:\.(\d{0,3}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final wholeStr = match.group(1)!;
    final fracStr = match.group(2) ?? '';
    if (wholeStr.isEmpty && fracStr.isEmpty) return null;
    final whole = wholeStr.isEmpty ? 0 : int.tryParse(wholeStr);
    if (whole == null) return null;
    final frac = fracStr.isEmpty ? 0 : int.parse(fracStr.padRight(3, '0'));
    return whole * 1000 + frac;
  }

  Future<void> _confirm() async {
    if (_submitting) return;
    final receivedMap = <String, int>{};
    for (final line in widget.transfer.lines) {
      final raw = _qtyControllers[line.productId]?.text.trim() ?? '';
      final parsed = _parseQtyMilli(raw);
      if (parsed == null || parsed < 0) {
        setState(() => _error = 'أدخل كمية مستلمة صحيحة لكل صنف.');
        return;
      }
      receivedMap[line.productId] = parsed;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final receipt = await ref
          .read(stockTransferServiceProvider)
          .receiveTransfer(
            transferId: widget.transfer.id,
            receivingBranchId: widget.receivingBranchId,
            deviceId: widget.deviceId,
            createdBy: widget.actorMemberId,
            receivedByProductId: receivedMap,
            notes: _notesController.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop(receipt);
    } on StockTransferException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        TashilSpacing.page,
        TashilSpacing.md,
        TashilSpacing.page,
        TashilSpacing.md + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Text(
              'استلام تحويل ${widget.transfer.transferNo}',
              style: text.titleMedium,
            ),
            Text(
              'من: ${widget.transfer.fromBranchName}',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            for (final line in widget.transfer.lines)
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TashilSpacing.xs,
                    children: [
                      Text(line.productName, style: text.bodyMedium),
                      Text(
                        'المرسل: ${_formatDecimalInput(line.quantityMilli)}',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      TashilTextField(
                        key: Key('receive_qty_field_${line.productId}'),
                        controller: _qtyControllers[line.productId],
                        label: 'الكمية المستلمة',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            TashilTextField(
              controller: _notesController,
              label: 'ملاحظات الاستلام (اختياري)',
              maxLines: 2,
            ),
            if (_error != null)
              Text(
                _error!,
                style: text.bodySmall?.copyWith(color: scheme.error),
              ),
            FilledButton(
              key: const Key('transfer_receive_confirm_btn'),
              onPressed: _submitting ? null : _confirm,
              child: const Text(
                'تأكيد الاستلام',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
