import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart'
    show isDevFlavorProvider;
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/presentation/duplicate_barcode_conflict_dialog.dart';
import 'package:tashil_erp/features/products/presentation/product_form_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_form_screen.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart'
    show formatPurchaseReturnSyncErrorAr;
import 'package:tashil_erp/features/sync/domain/sync_inspector_models.dart';
import 'package:tashil_erp/features/sync/presentation/sync_inspector_provider.dart';

enum _OutboxFilter { all, pending, synced, deadLetter }

/// Dev-only Sync Inspector screen (`docs/plan/steps/06-sync-field-test.md`,
/// `TAS2-110`).
///
/// Displays:
/// - `sync_outbox` row counts and items grouped/filtered by status
///   (`pending`, `in_flight`, `synced`, `poison`, `failed`).
/// - Per-collection `sync_cursors` (`updatedAt`, `docId`, and
///   `last_full_snapshot_at:<collection>`).
/// - `last_push_at`, `last_pull_at`, `clock_skew`, `next_seq`, `ulid_last_ms`.
/// - Manual Retry Push + Pull Now buttons.
/// - Dead-letter count (local `poison` / `failed` + optional Firestore
///   `syncDeadLetters` server count).
class SyncInspectorScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SyncInspectorScreen> createState() =>
      _SyncInspectorScreenState();
}

class _SyncInspectorScreenState extends ConsumerState<SyncInspectorScreen> {
  _OutboxFilter _filter = _OutboxFilter.all;
  bool _running = false;
  int? _serverDeadLetterCount;
  bool _loadingDeadLetters = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(isDevFlavorProvider)) {
        unawaited(_refreshServerDeadLetters());
      }
    });
  }

  Future<void> _refreshServerDeadLetters() async {
    final companyId = ref.read(deviceActivationProvider).identity?.companyId;
    if (companyId == null || companyId.isEmpty) {
      if (mounted) {
        setState(() {
          _serverDeadLetterCount = null;
          _loadingDeadLetters = false;
        });
      }
      return;
    }

    setState(() => _loadingDeadLetters = true);
    final count = await ref
        .read(syncInspectorRepositoryProvider)
        .fetchServerDeadLetterCount(companyId: companyId);
    if (!mounted) return;
    setState(() {
      _serverDeadLetterCount = count;
      _loadingDeadLetters = false;
    });
  }

  Future<void> _handleRetryPush() async {
    if (_running || !ref.read(isDevFlavorProvider)) return;
    setState(() => _running = true);
    try {
      final summary = await ref
          .read(syncInspectorControllerProvider)
          .retryPush();
      if (!mounted) return;
      final message = summary.authBlocked
          ? 'توقّف الرفع: الجلسة أو الجهاز غير مخوّل.'
          : summary.retriedCount > 0 && summary.syncedCount == 0
          ? 'تعذّر الاتصال مؤقتاً — تم تأجيل إعادة المحاولة.'
          : 'نتيجة الرفع: تم تأكيد ${summary.syncedCount} · '
                'متوقفة ${summary.poisonCount} · فشل ${summary.failedCount}.';
      showTashilSnackBar(context, message);
      unawaited(_refreshServerDeadLetters());
    } on Object {
      if (mounted) {
        showTashilSnackBar(context, 'تعذّر تشغيل إعادة محاولة الرفع.');
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _handlePullNow() async {
    if (_running || !ref.read(isDevFlavorProvider)) return;
    setState(() => _running = true);
    try {
      final summary = await ref.read(syncInspectorControllerProvider).pullNow();
      if (!mounted) return;
      if (summary == null) {
        showTashilSnackBar(
          context,
          'الجهاز غير مفعّل — فعّل الجهاز أولاً لسحب البيانات.',
        );
      } else {
        showTashilSnackBar(
          context,
          'اكتمل السحب: تم تطبيق ${summary.totalApplied} سجل · '
          'حذف منطقي ${summary.totalTombstones}.',
        );
      }
      unawaited(_refreshServerDeadLetters());
    } on Object {
      if (mounted) {
        showTashilSnackBar(context, 'تعذّر سحب التحديثات من الخادم.');
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _handleResolveBarcodeConflict(
    SyncInspectorOutboxItem item,
    BarcodeConflictInfo conflict,
  ) async {
    final pendingConflicts =
        ref.read(pendingProductConflictsProvider).value ??
        const <PendingProductConflict>[];
    String? pendingName;
    for (final c in pendingConflicts) {
      if (c.pendingProductId == item.docId) {
        pendingName = c.pendingProductName;
        break;
      }
    }

    final action = await showDuplicateBarcodeConflictDialog(
      context,
      conflict: conflict,
      pendingProductName: pendingName,
    );
    if (!mounted || action != DuplicateBarcodeConflictAction.editExisting) {
      return;
    }

    if (!ref.read(canEditProductsProvider)) {
      showTashilSnackBar(context, 'ليس لديك صلاحية تعديل الأصناف.');
      return;
    }

    if (!ref.read(isOnlineProvider)) {
      showTashilSnackBar(context, 'أعد الاتصال بالإنترنت لتعديل الصنف المسجل.');
      return;
    }

    final saved = await Navigator.of(context).push<SavedProductResult>(
      MaterialPageRoute<SavedProductResult>(
        builder: (_) => ProductFormScreen(
          productId: conflict.existingProductId,
          resolvingPendingProductId: item.docId,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    showTashilSnackBar(context, 'تم تحديث الصنف المسجل وحل تعارض الباركود.');
  }

  @override
  Widget build(BuildContext context) {
    final isDevFlavor = ref.watch(isDevFlavorProvider);
    if (!isDevFlavor) {
      return Scaffold(
        appBar: AppBar(title: const Text('فاحص المزامنة')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'هذه الأداة متاحة في نسخة التطوير (Dev) فقط.',
              key: Key('sync_inspector_prod_blocked'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final snapshotAsync = ref.watch(syncInspectorSnapshotProvider);
    final identity = ref.watch(deviceActivationProvider).identity;

    return Scaffold(
      appBar: AppBar(
        title: const Text('فاحص المزامنة (Dev)'),
        actions: [
          IconButton(
            key: const Key('sync_inspector_refresh_button'),
            tooltip: 'تحديث عدّاد Dead-Letter',
            icon: const Icon(Icons.refresh),
            onPressed: _loadingDeadLetters ? null : _refreshServerDeadLetters,
          ),
        ],
      ),
      body: snapshotAsync.when(
        loading: () => const Center(child: DelayedLoadingIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text('تعذّر قراءة حالة المزامنة: $error'),
          ),
        ),
        data: (snapshot) {
          final filteredRows = _applyFilter(snapshot.outboxRows);
          return ListView(
            padding: const EdgeInsets.all(TashilSpacing.page),
            children: [
              if (_running) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: TashilSpacing.md),
              ],
              _SummaryStatusCard(
                snapshot: snapshot,
                serverDeadLetterCount: _serverDeadLetterCount,
                loadingDeadLetters: _loadingDeadLetters,
                hasCompany: identity != null,
                running: _running,
                onRetryPush: _handleRetryPush,
                onPullNow: _handlePullNow,
              ),
              const SizedBox(height: TashilSpacing.lg),
              _OutboxSection(
                counts: snapshot.outboxCounts,
                rows: filteredRows,
                filter: _filter,
                onFilterChanged: (next) => setState(() => _filter = next),
                onResolveBarcodeConflict: _handleResolveBarcodeConflict,
              ),
              const SizedBox(height: TashilSpacing.lg),
              _CursorsSection(cursors: snapshot.cursors),
            ],
          );
        },
      ),
    );
  }

  List<SyncInspectorOutboxItem> _applyFilter(
    List<SyncInspectorOutboxItem> rows,
  ) {
    return switch (_filter) {
      _OutboxFilter.all => rows,
      _OutboxFilter.pending =>
        rows
            .where((r) => r.status == 'pending' || r.status == 'in_flight')
            .toList(),
      _OutboxFilter.synced => rows.where((r) => r.status == 'synced').toList(),
      _OutboxFilter.deadLetter =>
        rows
            .where((r) => r.status == 'poison' || r.status == 'failed')
            .toList(),
    };
  }
}

class _SummaryStatusCard extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.serverDeadLetterCount,
    required this.loadingDeadLetters,
    required this.hasCompany,
    required this.running,
    required this.onRetryPush,
    required this.onPullNow,
  });

  final SyncInspectorSnapshot snapshot;
  final int? serverDeadLetterCount;
  final bool loadingDeadLetters;
  final bool hasCompany;
  final bool running;
  final VoidCallback onRetryPush;
  final VoidCallback onPullNow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final counts = snapshot.outboxCounts;
    final serverDlText = loadingDeadLetters
        ? 'جاري الفحص…'
        : serverDeadLetterCount != null
        ? '$serverDeadLetterCount'
        : hasCompany
        ? 'غير متاح (أوفلاين / غير مصرح)'
        : 'الجهاز غير مفعّل';

    return Card(
      key: const Key('sync_inspector_summary_card'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ملخص المزامنة', style: textTheme.titleMedium),
            const SizedBox(height: TashilSpacing.md),
            _KeyValueLine(
              label: 'آخر رفع (Push)',
              value: formatSyncEpochMs(snapshot.lastPushAtMs),
            ),
            const SizedBox(height: TashilSpacing.xs),
            _KeyValueLine(
              label: 'آخر سحب (Pull)',
              value: formatSyncEpochMs(snapshot.lastPullAtMs),
            ),
            const SizedBox(height: TashilSpacing.xs),
            _KeyValueLine(
              label: 'Dead-Letter محلي (poison / failed)',
              value: '${counts.poison} / ${counts.failed}',
              highlightError: counts.attentionCount > 0,
            ),
            const SizedBox(height: TashilSpacing.xs),
            _KeyValueLine(
              label: 'Dead-Letter على الخادم',
              value: serverDlText,
              highlightError: (serverDeadLetterCount ?? 0) > 0,
            ),
            const SizedBox(height: TashilSpacing.xs),
            _KeyValueLine(
              label: 'التسلسل التالي (next_seq)',
              value: snapshot.nextSeq == null ? '—' : '${snapshot.nextSeq}',
            ),
            if (snapshot.clockSkew) ...[
              const SizedBox(height: TashilSpacing.sm),
              Material(
                key: const Key('sync_inspector_clock_skew_banner'),
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(TashilRadius.small),
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Row(
                    children: [
                      Icon(Icons.schedule, color: scheme.onErrorContainer),
                      const SizedBox(width: TashilSpacing.sm),
                      Expanded(
                        child: Text(
                          'تحذير: ساعة الجهاز غير مضبوطة '
                          'مع الخادم (clock_skew).',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: TashilSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('sync_inspector_retry_button'),
                    onPressed: running ? null : onRetryPush,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: const Text('إعادة الرفع'),
                  ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('sync_inspector_pull_button'),
                    onPressed: running ? null : onPullNow,
                    icon: const Icon(Icons.cloud_download_outlined),
                    label: const Text('سحب الآن'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OutboxSection extends StatelessWidget {
  const new({
    required this.counts,
    required this.rows,
    required this.filter,
    required this.onFilterChanged,
    required this.onResolveBarcodeConflict,
  });

  final SyncOutboxStatusCounts counts;
  final List<SyncInspectorOutboxItem> rows;
  final _OutboxFilter filter;
  final ValueChanged<_OutboxFilter> onFilterChanged;
  final Future<void> Function(
    SyncInspectorOutboxItem item,
    BarcodeConflictInfo conflict,
  )
  onResolveBarcodeConflict;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'صندوق الإرسال — sync_outbox (${counts.total})',
          style: textTheme.titleMedium,
        ),
        const SizedBox(height: TashilSpacing.sm),
        Wrap(
          spacing: TashilSpacing.sm,
          runSpacing: TashilSpacing.xs,
          children: [
            Text(
              'معلق: ${counts.pending}',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            Text(
              'قيد الإرسال: ${counts.inFlight}',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            Text(
              'تمت: ${counts.synced}',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            Text(
              'متوقف: ${counts.poison}',
              style: textTheme.bodySmall?.copyWith(
                color: counts.poison > 0
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            ),
            Text(
              'فشل: ${counts.failed}',
              style: textTheme.bodySmall?.copyWith(
                color: counts.failed > 0
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: TashilSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ButtonGroup<_OutboxFilter>(
            key: const Key('sync_inspector_outbox_filter'),
            variant: ButtonGroupVariant.connected,
            size: ButtonGroupSize.xs,
            selected: {filter},
            onSelectionChanged: (next) => onFilterChanged(next.first),
            items: [
              ButtonGroupItem<_OutboxFilter>(
                value: _OutboxFilter.all,
                label: 'الكل (${counts.total})',
              ),
              ButtonGroupItem<_OutboxFilter>(
                value: _OutboxFilter.pending,
                label: 'معلق (${counts.pending + counts.inFlight})',
              ),
              ButtonGroupItem<_OutboxFilter>(
                value: _OutboxFilter.synced,
                label: 'تمت (${counts.synced})',
              ),
              ButtonGroupItem<_OutboxFilter>(
                value: _OutboxFilter.deadLetter,
                label: 'موقوف (${counts.attentionCount})',
              ),
            ],
          ),
        ),
        const SizedBox(height: TashilSpacing.sm),
        if (rows.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.lg),
              child: Text(
                'لا توجد عمليات في هذه الحالة.',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          for (final item in rows) ...[
            Builder(
              builder: (context) {
                final barcodeConflict =
                    item.collection == 'products' && item.status == 'poison'
                    ? BarcodeConflictInfo.tryDecodeOutboxReason(item.lastError)
                    : null;
                final isPurchaseReturnError =
                    item.collection == 'purchaseReturns' &&
                    (item.status == 'failed' || item.status == 'poison');
                final errorSummary = barcodeConflict != null
                    ? 'تعارض باركود ${Bidi.ltr(barcodeConflict.barcode)} مع '
                          '"${barcodeConflict.existingProductName}"'
                    : isPurchaseReturnError
                    ? formatPurchaseReturnSyncErrorAr(item.lastError)
                    : (item.lastError != null && item.lastError!.isNotEmpty
                          ? 'خطأ: ${item.lastError}'
                          : null);
                return Card(
                  key: Key('sync_outbox_row_${item.seq}'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: TashilSpacing.xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          title: Text(
                            '#${item.seq} · '
                            '${Bidi.ltr('${item.collection}/${item.docId}')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              'الحالة: ${statusLabelAr(item.status)}',
                              'المحاولات: ${item.attempts}',
                              ?errorSummary,
                            ].join(' · '),
                            style: textTheme.bodySmall?.copyWith(
                              color:
                                  item.status == 'poison' ||
                                      item.status == 'failed'
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (barcodeConflict != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              TashilSpacing.md,
                              0,
                              TashilSpacing.md,
                              TashilSpacing.sm,
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: FilledButton.tonalIcon(
                                key: Key('sync_outbox_resolve_${item.seq}'),
                                onPressed: () => unawaited(
                                  onResolveBarcodeConflict(
                                    item,
                                    barcodeConflict,
                                  ),
                                ),
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text(
                                  'حل التعارض',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: TashilSpacing.xs),
          ],
      ],
    );
  }
}

class _CursorsSection extends StatelessWidget {
  const new({required this.cursors});

  final List<SyncInspectorCursorItem> cursors;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'مؤشرات السحب — sync_cursors (${cursors.length})',
          style: textTheme.titleMedium,
        ),
        const SizedBox(height: TashilSpacing.sm),
        if (cursors.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.lg),
              child: Text(
                'لا توجد مؤشرات سحب بعد.',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          for (final cursor in cursors) ...[
            Card(
              key: Key('sync_cursor_row_${cursor.collection}'),
              child: ListTile(
                title: Text(Bidi.ltr(cursor.collection)),
                subtitle: Text(
                  _formatCursorSubtitle(cursor),
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.xs),
          ],
      ],
    );
  }

  static String _formatCursorSubtitle(SyncInspectorCursorItem cursor) {
    final fullSnap = cursor.lastFullSnapshotAtMs;
    return [
      'المؤشر: ${formatSyncEpochMs(cursor.updatedAtMs)}',
      if (cursor.docId.isNotEmpty) 'docId: ${Bidi.ltr(cursor.docId)}',
      if (fullSnap != null) 'لقطة كاملة: ${formatSyncEpochMs(fullSnap)}',
    ].join(' · ');
  }
}

class _KeyValueLine extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    this.highlightError = false,
  });

  final String label;
  final String value;
  final bool highlightError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: textTheme.bodyMedium?.copyWith(
              color: highlightError ? scheme.error : scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Formats an epoch-ms UTC timestamp for the Sync Inspector in Western digits.
String formatSyncEpochMs(int? epochMs) {
  if (epochMs == null || epochMs <= 0) return 'لم يتم بعد';
  final dt = DateTime.fromMillisecondsSinceEpoch(
    epochMs,
    isUtc: true,
  ).toLocal();
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final ss = dt.second.toString().padLeft(2, '0');
  return Bidi.ltr('$y-$m-$d $hh:$mm:$ss');
}

/// Arabic display label for a `sync_outbox.status` value.
String statusLabelAr(String status) {
  return switch (status) {
    'pending' => 'معلق',
    'in_flight' => 'قيد الإرسال',
    'synced' => 'تمت المزامنة',
    'poison' => 'متوقف (تعارض)',
    'failed' => 'فشل دائم',
    _ => status,
  };
}
