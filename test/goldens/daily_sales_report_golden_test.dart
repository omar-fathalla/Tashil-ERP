import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/design/widgets/daily_sales_report_preview.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_screen.dart';

import 'harness.dart';

const _nowMs = 1797415200000; // 2026-12-16T10:00:00Z -> 2026-12-16 Cairo
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';

const _sampleReport = DailySalesReportData(
  branchId: _branchId,
  fromBusinessDay: '20261216',
  toBusinessDay: '20261216',
  salesCount: 14,
  returnsCount: 2,
  voidsCount: 1,
  partialReturnsCount: 1,
  grossTotal: 158500,
  discountsTotal: 8500,
  salesTaxTotal: 18421,
  returnsTaxTotal: 1400,
  salesTotal: 150000,
  returnsTotal: 11400,
  voidsTotal: 5700,
  partialReturnsTotal: 5700,
  salesCostTotal: 92000,
  returnsCostTotal: 6000,
  salesByPayment: DailySalesPaymentBreakdown(
    cash: 85000,
    card: 40000,
    wallet: 15000,
    credit: 10000,
  ),
  refundsByPayment: DailySalesPaymentBreakdown(cash: 5700, card: 5700),
  expensesTotal: 8500,
  byCashier: <DailySalesCashierBreakdown>[
    DailySalesCashierBreakdown(
      memberId: '01J0000000MEMBER0000000001',
      memberName: 'كريم الكاشير',
      salesCount: 9,
      salesTotal: 95000,
      discountsTotal: 5000,
      returnsCount: 1,
      returnsTotal: 5700,
    ),
    DailySalesCashierBreakdown(
      memberId: '01J0000000MEMBER0000000002',
      memberName: 'سارة المدير',
      salesCount: 5,
      salesTotal: 55000,
      discountsTotal: 3500,
      returnsCount: 1,
      returnsTotal: 5700,
    ),
  ],
);

const _sampleServer = ServerDailySummarySnapshot(
  status: ServerDailySummaryStatus.loaded,
  daysCount: 1,
  salesCount: 14,
  returnsCount: 2,
  grossTotal: 158500,
  discountsTotal: 8500,
  taxTotal: 17021,
  salesTotal: 150000,
  returnsTotal: 11400,
  netSalesTotal: 138600,
  costTotal: 86000,
  grossProfit: 35579,
  expensesTotal: 8500,
  byPayment: DailySalesPaymentBreakdown(
    cash: 79300,
    card: 34300,
    wallet: 15000,
    credit: 10000,
  ),
);

class _GoldenActivationNotifier extends DeviceActivationNotifier {
  @override
  DeviceActivationState build() => DeviceActivationState.fromIdentity(
    DeviceIdentity(
      companyId: _companyId,
      branchId: _branchId,
      deviceId: _deviceId,
      invoicePrefix: 'D1',
      label: 'SUNMI V3',
      activatedAtMs: _nowMs,
    ),
  );
}

void main() {
  group('Daily Sales Report & 58mm slip goldens (TAS2-26)', () {
    tashilBrightnessGoldenTests(
      description: 'DailySalesReportScreen & 58mm Daily Report RTL 360dp',
      fileNamePrefix: 'daily_sales_report',
      builder: (_) {
        const rangeKey = (
          branchId: _branchId,
          fromBusinessDay: '20261216',
          toBusinessDay: '20261216',
        );
        const printDoc = DailySalesPrintDocument(
          report: _sampleReport,
          storeName: 'ماركت النيل',
          storeSubtitle: 'فرع المعادي — القاهرة',
          branchName: 'فرع المعادي',
          printedByName: 'سارة المدير',
          printedAtLabel: '2026-12-16 12:00',
          includeProfit: true,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'DailySalesReportScreen (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  enabledModulesProvider.overrideWithValue(const <String>{
                    AppModule.core,
                    AppModule.pos,
                    AppModule.reports,
                  }),
                  activeCompanyBranchesProvider.overrideWith(
                    (_) => Stream.value(const <BranchOption>[]),
                  ),
                  deviceActivationProvider.overrideWith(
                    _GoldenActivationNotifier.new,
                  ),
                  canViewSalesReportsProvider.overrideWithValue(true),
                  canViewProfitReportsProvider.overrideWithValue(true),
                  dailySalesReportProvider(rangeKey).overrideWith(
                    (ref) => Stream<DailySalesReportData>.value(_sampleReport),
                  ),
                  serverDailySummaryProvider(rangeKey)
                      .overrideWith((ref) async => _sampleServer),
                ],
                child: DailySalesReportScreen(
                  now: () =>
                      DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
                ),
              ),
            ),
            tashilScenario(
              name: '58mm Daily Sales Report thermal slip',
              padding: const EdgeInsets.all(8),
              width: 400,
              child: const DailySalesReportPreview(document: printDoc),
            ),
          ],
        );
      },
    );
  });
}
