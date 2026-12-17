import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';

import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/auth/presentation/device_activation_screen.dart';
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';
import 'package:tashil_erp/features/auth/presentation/pin_login_screen.dart';
import 'package:tashil_erp/features/auth/presentation/roles_permissions_screen.dart';
import 'package:tashil_erp/features/catalog/presentation/catalog_provider.dart';
import 'package:tashil_erp/features/catalog/presentation/categories_units_screen.dart';
import 'package:tashil_erp/features/credit/presentation/account_statement_screen.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/credit/presentation/vouchers_screen.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_operations_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_alerts_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_balance_screen.dart';
import 'package:tashil_erp/features/parties/presentation/parties_screen.dart';
import 'package:tashil_erp/features/playground/playground_screen.dart';
import 'package:tashil_erp/features/pos/presentation/offers_screen.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/pos_screen.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';
import 'package:tashil_erp/features/printing/presentation/printing_spike_screen.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_invoice_screen.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_provider.dart';
import 'package:tashil_erp/features/reports/presentation/best_sellers_provider.dart';
import 'package:tashil_erp/features/reports/presentation/best_sellers_screen.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_screen.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_screen.dart';
import 'package:tashil_erp/features/settings/presentation/settings_screen.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';
import 'package:tashil_erp/features/sync/presentation/sync_inspector_screen.dart';

/// Placeholder dashboard until the POS and goods-receipt screens land (step 3).
class HomeScreen extends ConsumerWidget {
  const new({super.key});

  void _openDeviceActivation(BuildContext context, WidgetRef ref) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (screenContext) => DeviceActivationScreen(
          onAuthorizeDeactivate: () async {
            final deviceId = ref
                .read(deviceActivationProvider)
                .identity
                ?.deviceId;
            final decision = await authorizeSensitiveAction(
              screenContext,
              ref,
              permission: AppPermission.adminDevices,
              action: 'device.deactivate',
              actionLabelAr: 'فصل الجهاز محلياً',
              entityType: 'device',
              entityId: deviceId,
            );
            return decision.isAllowed;
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lowStock = ref.watch(lowStockProvider);
    final pending = ref.watch(pendingSyncCountProvider);
    final syncStatus = ref.watch(syncStatusSnapshotProvider);
    final activation = ref.watch(deviceActivationProvider);
    final session = ref.watch(memberSessionProvider);
    final enabledModules = ref.watch(enabledModulesProvider);
    final canEditCatalog = ref.watch(canEditCatalogProvider);
    final hasProductsModule = enabledModules.contains(AppModule.products);
    final hasInventoryModule = enabledModules.contains(AppModule.inventory);
    final hasPartiesModule = enabledModules.contains(AppModule.parties);
    final canSellPos = ref.watch(canSellPosProvider);
    final canManageOffers = ref.watch(canManageOffersProvider);
    final canCollectCredit = ref.watch(canCollectCreditProvider);
    final canViewCreditStatements = ref.watch(canViewCreditStatementsProvider);
    final canViewExpenses = ref.watch(canViewExpensesProvider);
    final canViewSalesReports = ref.watch(canViewSalesReportsProvider);
    final canViewBestSellers = ref.watch(canViewBestSellersProvider);
    final canViewStockReport = ref.watch(canViewStockReportProvider);
    final canCreateReceiving = ref.watch(canCreateReceivingProvider);
    final isDevFlavor = ref.watch(isDevFlavorProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('تسهيل ERP'),
        actions: [
          IconButton(
            key: const Key('home_switch_user_button'),
            tooltip: session.isSignedIn
                ? 'تبديل المستخدم'
                : 'تسجيل دخول بالـ PIN',
            icon: Icon(
              session.isSignedIn
                  ? Icons.switch_account_outlined
                  : Icons.pin_outlined,
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PinLoginScreen(isSwitching: session.isSignedIn),
              ),
            ),
          ),
          IconButton(
            tooltip: 'تفعيل الجهاز',
            icon: Icon(
              activation.isActivated
                  ? Icons.verified_outlined
                  : Icons.qr_code_2_outlined,
            ),
            onPressed: () => _openDeviceActivation(context, ref),
          ),
          IconButton(
            key: const Key('home_settings_button'),
            tooltip: 'الإعدادات',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
          // Dev-only Crashlytics trigger (disabled in prod builds).
          if (kDebugMode)
            IconButton(
              tooltip: 'اختبار Crashlytics (Dev)',
              icon: const Icon(Icons.bug_report_outlined),
              onPressed: () =>
                  ref.read(telemetryServiceProvider).triggerTestCrash(),
            ),
          // Component playground is a developer tool, hidden in release.
          if (kDebugMode)
            IconButton(
              tooltip: 'مكونات Material 3',
              icon: const Icon(Icons.widgets_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlaygroundScreen(),
                ),
              ),
            ),
          // Dev-only Sync Inspector screen (Step 06 / TAS2-110).
          if (isDevFlavor)
            IconButton(
              key: const Key('home_sync_inspector_button'),
              tooltip: 'فاحص المزامنة (Dev)',
              icon: const Icon(Icons.sync_alt_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SyncInspectorScreen(),
                ),
              ),
            ),
          // Thermal printing spike test screen (04b / TAS2-4), dev flavor only
          // (available in debug, profile, and release dev builds for AOT).
          if (isDevFlavor)
            IconButton(
              key: const Key('home_printing_spike_button'),
              tooltip: 'اختبار الطباعة الحرارية (Dev)',
              icon: const Icon(Icons.print_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PrintingSpikeScreen(),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          if (canSellPos) ...[
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                key: const Key('home_pos_tile'),
                leading: Icon(
                  Icons.point_of_sale,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
                title: Text(
                  'نقطة البيع (POS)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
                subtitle: Text(
                  'شاشة البيع السريع والسلة والباركود',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
                trailing: MirroredIcon(
                  Icons.chevron_right,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const PosScreen()),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            Card(
              child: ListTile(
                key: const Key('home_sales_history_tile'),
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('سجل الفواتير'),
                subtitle: const Text('فواتير اليوم وإعادة الطباعة والإلغاء'),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SalesHistoryScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            _HomeShiftTile(),
            if (canManageOffers) ...[
              const SizedBox(height: TashilSpacing.sm),
              Card(
                child: ListTile(
                  key: const Key('home_offers_tile'),
                  leading: const Icon(Icons.local_offer_outlined),
                  title: const Text('العروض والخصومات'),
                  subtitle: const Text('عروض النسبة والمبلغ والكمية المجدولة'),
                  trailing: const MirroredIcon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const OffersScreen(),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: TashilSpacing.md),
          ],
          if (canCollectCredit) ...[
            Card(
              child: ListTile(
                key: const Key('home_vouchers_tile'),
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('السندات والتحصيل'),
                subtitle: const Text(
                  'تحصيل من العملاء وسداد للموردين وطباعة الإيصال',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const VouchersScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
          ],
          if (canViewCreditStatements) ...[
            Card(
              child: ListTile(
                key: const Key('home_credit_statements_tile'),
                leading: const Icon(Icons.request_quote_outlined),
                title: const Text('كشف الحساب وأعمار الديون'),
                subtitle: const Text(
                  'كشوف حسابات العملاء والموردين وأعمار المديونيات والمستحقات',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AccountStatementScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
          ],
          if (canViewExpenses) ...[
            Card(
              child: ListTile(
                key: const Key('home_expenses_tile'),
                leading: const Icon(Icons.payments_outlined),
                title: const Text('المصروفات'),
                subtitle: const Text(
                  'تسجيل مصروفات الدرج والخزنة ومتابعة السجل اليومي',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ExpensesScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
          ],
          if (canViewSalesReports) ...[
            Card(
              child: ListTile(
                key: const Key('home_daily_sales_report_tile'),
                leading: const Icon(Icons.bar_chart_outlined),
                title: const Text('تقرير مبيعات اليوم'),
                subtitle: const Text(
                  'ملخص الفواتير وطرق الدفع والكاشير والربح التقريبي',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DailySalesReportScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
          ],
          if (canViewBestSellers) ...[
            Card(
              child: ListTile(
                key: const Key('home_best_sellers_tile'),
                leading: const Icon(Icons.trending_up_outlined),
                title: const Text('الأكثر مبيعًا'),
                subtitle: const Text(
                  'أعلى 20 صنف بالكمية والقيمة والربح حسب التصنيف',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const BestSellersScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
          ],
          if (canViewStockReport) ...[
            Card(
              child: ListTile(
                key: const Key('home_stock_report_tile'),
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('تقرير المخزون والنواقص'),
                subtitle: const Text(
                  'قيمة المخزون بالتكلفة والبيع والنواقص والأصناف الراكدة',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const StockReportScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
          ],
          Card(
            child: ListTile(
              leading: Icon(
                session.isSignedIn
                    ? Icons.badge_outlined
                    : Icons.person_outline,
              ),
              title: Text(
                session.isSignedIn
                    ? '${session.activeMember!.displayName} '
                          '(${session.activeMember!.roleLabelAr})'
                    : 'لم يتم تسجيل دخول كاشير',
              ),
              subtitle: Text(
                session.isSignedIn
                    ? 'اضغط لتبديل المستخدم بسرعة بالـ PIN'
                    : 'اضغط لتسجيل الدخول بالـ PIN أو إعداد المدير',
              ),
              trailing: const MirroredIcon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      PinLoginScreen(isSwitching: session.isSignedIn),
                ),
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          Card(
            child: ListTile(
              key: const Key('home_roles_permissions_tile'),
              leading: const Icon(Icons.shield_outlined),
              title: const Text('الأدوار والصلاحيات وسجل العمليات'),
              subtitle: const Text(
                'إدارة صلاحيات الكاشير والمدير ومراجعة العمليات الحساسة',
              ),
              trailing: const MirroredIcon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const RolesPermissionsScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          Card(
            child: ListTile(
              leading: Icon(
                activation.isActivated
                    ? Icons.point_of_sale_outlined
                    : Icons.cloud_off_outlined,
              ),
              title: Text(
                activation.isActivated
                    ? 'جهاز مفعّل '
                          '(${Bidi.ltr(activation.identity!.invoicePrefix)})'
                    : activation.isRevoked
                    ? 'تم إلغاء تفعيل الجهاز'
                    : 'وضع أوفلاين (الجهاز غير مفعّل)',
              ),
              subtitle: Text(
                activation.isActivated
                    ? activation.identity!.branchName ??
                          activation.identity!.label
                    : 'اضغط لربط الجهاز بالمحل والمزامنة',
              ),
              trailing: const MirroredIcon(Icons.chevron_right),
              onTap: () => _openDeviceActivation(context, ref),
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          Card(
            child: ListTile(
              key: const Key('home_sync_status_tile'),
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('عمليات في انتظار المزامنة'),
              subtitle: Text(
                syncStatus.when(
                  data: _formatSyncStatusSubtitle,
                  loading: () => 'جاري التحقق من حالة المزامنة…',
                  error: (_, _) => 'تعذّر قراءة حالة المزامنة',
                ),
              ),
              trailing: Text(
                pending.when(
                  data: (n) => '$n',
                  loading: () => '…',
                  error: (_, _) => '!',
                ),
              ),
            ),
          ),
          if (hasProductsModule) ...[
            const SizedBox(height: TashilSpacing.md),
            Card(
              child: ListTile(
                key: const Key('home_product_search_tile'),
                leading: const Icon(Icons.search),
                title: const Text('الأصناف والبحث السريع'),
                subtitle: const Text(
                  'بحث فوري بالاسم العربي أو الباركود (يعمل أوفلاين)',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ProductSearchScreen(),
                  ),
                ),
              ),
            ),
          ],
          if (hasInventoryModule) ...[
            const SizedBox(height: TashilSpacing.md),
            Card(
              child: ListTile(
                key: const Key('home_inventory_stock_tile'),
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('أرصدة المخزون وحركاته'),
                subtitle: const Text(
                  'رصيد كل صنف وقيمته بالتكلفة وسجل الحركات',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const StockBalanceScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            Card(
              child: ListTile(
                key: const Key('home_inventory_alerts_tile'),
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('تنبيهات المخزون والحد الأدنى'),
                subtitle: Text(
                  lowStock.when(
                    data: (items) => items.isEmpty
                        ? 'كل الأصناف فوق الحد الأدنى · متابعة المخزون السالب'
                        : '${items.length} أصناف تحت الحد الأدنى · عرض واستلام',
                    loading: () => 'جارٍ فحص حدود المخزون...',
                    error: (_, _) => 'عرض الأصناف المنخفضة وتنبيهات السحابة',
                  ),
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const StockAlertsScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            Card(
              child: ListTile(
                key: const Key('home_inventory_operations_tile'),
                leading: const Icon(Icons.fact_check_outlined),
                title: const Text('الجرد والتسويات والتالف'),
                subtitle: const Text(
                  'جرد بالباركود، تسجيل التالف، رصيد أول المدة وتقرير التسويات',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const InventoryOperationsScreen(),
                  ),
                ),
              ),
            ),
          ],
          if (canCreateReceiving) ...[
            const SizedBox(height: TashilSpacing.md),
            Card(
              child: ListTile(
                key: const Key('home_receiving_tile'),
                leading: const Icon(Icons.local_shipping_outlined),
                title: const Text('استلام البضاعة'),
                subtitle: const Text(
                  'فاتورة استلام من المورد بالباركود أو البحث مع متوسط التكلفة',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ReceivingInvoiceScreen(),
                  ),
                ),
              ),
            ),
          ],
          if (hasPartiesModule) ...[
            const SizedBox(height: TashilSpacing.md),
            Card(
              child: ListTile(
                key: const Key('home_parties_tile'),
                leading: const Icon(Icons.people_outline),
                title: const Text('العملاء والموردون'),
                subtitle: const Text(
                  'دليل العملاء والموردين والأرصدة (إضافة عميل تعمل أوفلاين)',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PartiesScreen(),
                  ),
                ),
              ),
            ),
          ],
          if (canEditCatalog) ...[
            const SizedBox(height: TashilSpacing.md),
            Card(
              child: ListTile(
                key: const Key('home_categories_units_tile'),
                leading: const Icon(Icons.category_outlined),
                title: const Text('التصنيفات والوحدات'),
                subtitle: const Text(
                  'إدارة تصنيفات الأصناف ووحدات البيع والقياس',
                ),
                trailing: const MirroredIcon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CategoriesUnitsScreen(),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'أصناف وصلت للحد الأدنى',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          ...lowStock.when(
            data: (items) => items.isEmpty
                ? [const ListTile(title: Text('لا يوجد'))]
                : [
                    for (final p in items)
                      ListTile(
                        key: Key('home_low_stock_item_${p.productId}'),
                        title: Text(p.name),
                        subtitle: Text(
                          'الحد الأدنى: ${_formatQtyMilli(p.minStockMilli)}',
                        ),
                        trailing: StockBadge(
                          quantityMilli: p.availableMilli,
                          minStockMilli: p.minStockMilli,
                          unit: p.unitName,
                        ),
                        onTap: hasInventoryModule
                            ? () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const StockAlertsScreen(),
                                ),
                              )
                            : null,
                      ),
                  ],
            loading: () => [
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: DelayedLoadingIndicator()),
              ),
            ],
            error: (e, _) => [Text('$e')],
          ),
        ],
      ),
    );
  }

  /// Formats the last sync timestamp plus any stuck (`poison`/`failed`) or
  /// clock-skew alerts in Arabic with Western digits (`TAS2-32`).
  static String _formatSyncStatusSubtitle(SyncStatusSnapshot snapshot) {
    final parts = <String>[_formatLastSyncTimestamp(snapshot.lastSyncAtMs)];
    if (snapshot.poisonCount > 0) {
      parts.add('متوقفة: ${snapshot.poisonCount}');
    }
    if (snapshot.failedCount > 0) {
      parts.add('فشل: ${snapshot.failedCount}');
    }
    if (snapshot.clockSkew) {
      parts.add('ساعة الجهاز غير مضبوطة');
    }
    return parts.join(' · ');
  }

  static String _formatLastSyncTimestamp(int? lastSyncAtMs) {
    if (lastSyncAtMs == null) return 'لم تتم المزامنة بعد';
    final dt = DateTime.fromMillisecondsSinceEpoch(
      lastSyncAtMs,
      isUtc: true,
    ).toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return 'آخر مزامنة: ${Bidi.ltr('$y-$m-$d $hh:$mm')}';
  }

  /// Formats an integer thousandths-of-unit quantity (`*Milli`) without floats.
  static String _formatQtyMilli(int milli) {
    final negative = milli < 0;
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final frac = abs % 1000;
    final prefix = negative ? '-' : '';
    if (frac == 0) return '$prefix$whole';
    final fracStr = frac
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '$prefix$whole.$fracStr';
  }
}

class _HomeShiftTile extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeShift = ref.watch(activeShiftProvider).value;
    final hasOpen = activeShift != null;
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: ListTile(
        key: const Key('home_shift_tile'),
        leading: Icon(
          Icons.point_of_sale_outlined,
          color: hasOpen ? scheme.primary : scheme.error,
        ),
        title: const Text('الوردية والدرج'),
        subtitle: Text(
          hasOpen
              ? 'وردية مفتوحة · ${activeShift.cashierName}'
              : 'لا توجد وردية مفتوحة — افتح وردية للبدء في البيع',
        ),
        trailing: const MirroredIcon(Icons.chevron_right),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const ShiftScreen())),
      ),
    );
  }
}
