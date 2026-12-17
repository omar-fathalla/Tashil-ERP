import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';
import 'package:tashil_erp/features/reports/domain/best_sellers_models.dart';
import 'package:tashil_erp/features/reports/presentation/best_sellers_provider.dart';
import 'package:tashil_erp/features/reports/presentation/best_sellers_screen.dart';

import 'harness.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _catDrinks = '01J0000000CAT0000000000001';
const String _catSnacks = '01J0000000CAT0000000000002';
final DateTime _asOfUtc = DateTime.utc(2026, 12, 16, 10);

class _StaticActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

void main() {
  group('BestSellersScreen goldens (SUNMI V3, TAS2-28)', () {
    tashilBrightnessGoldenTests(
      description: 'BestSellersScreen RTL 360dp (owner vs plain viewer)',
      fileNamePrefix: 'best_sellers_screen',
      builder: (_) {
        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _asOfUtc.millisecondsSinceEpoch,
        );

        const sampleReport = BestSellersReportData(
          branchId: _branchId,
          fromBusinessDay: '20261117',
          toBusinessDay: '20261216',
          totalNetSales: 415000,
          totalTax: 50965,
          totalNetRevenueExVat: 364035,
          totalCost: 230000,
          totalGrossProfit: 134035,
          byCategory: <CategoryProfitRow>[
            CategoryProfitRow(
              categoryId: _catDrinks,
              categoryName: 'مشروبات',
              productCount: 2,
              netQuantityMilli: 140000,
              netSalesTotal: 280000,
              netRevenueExVat: 245614,
              costTotal: 155000,
              grossProfit: 90614,
            ),
            CategoryProfitRow(
              categoryId: _catSnacks,
              categoryName: 'مقرمشات',
              productCount: 1,
              netQuantityMilli: 90000,
              netSalesTotal: 135000,
              netRevenueExVat: 118421,
              costTotal: 75000,
              grossProfit: 43421,
            ),
          ],
          items: <BestSellerProductRow>[
            BestSellerProductRow(
              productId: '01J0000000PROD000000000001',
              productName: 'كولا 1 لتر',
              sku: 'DRK-001',
              categoryId: _catDrinks,
              categoryName: 'مشروبات',
              unitName: 'قطعة',
              unitDecimals: 0,
              soldQuantityMilli: 105000,
              returnedQuantityMilli: 5000,
              netQuantityMilli: 100000,
              salesLineCount: 42,
              netSalesTotal: 200000,
              taxTotal: 24561,
              netRevenueExVat: 175439,
              costTotal: 115000,
              grossProfit: 60439,
            ),
            BestSellerProductRow(
              productId: '01J0000000PROD000000000002',
              productName: 'شيبسي عائلي',
              sku: 'SNK-002',
              categoryId: _catSnacks,
              categoryName: 'مقرمشات',
              unitName: 'قطعة',
              unitDecimals: 0,
              soldQuantityMilli: 90000,
              returnedQuantityMilli: 0,
              netQuantityMilli: 90000,
              salesLineCount: 38,
              netSalesTotal: 135000,
              taxTotal: 16579,
              netRevenueExVat: 118421,
              costTotal: 75000,
              grossProfit: 43421,
            ),
            BestSellerProductRow(
              productId: '01J0000000PROD000000000003',
              productName: 'عصير مانجو',
              sku: 'DRK-003',
              categoryId: _catDrinks,
              categoryName: 'مشروبات',
              unitName: 'قطعة',
              unitDecimals: 0,
              soldQuantityMilli: 40000,
              returnedQuantityMilli: 0,
              netQuantityMilli: 40000,
              salesLineCount: 19,
              netSalesTotal: 80000,
              taxTotal: 9825,
              netRevenueExVat: 70175,
              costTotal: 40000,
              grossProfit: 30175,
            ),
          ],
        );

        const queryKey = (
          branchId: _branchId,
          fromBusinessDay: '20261117',
          toBusinessDay: '20261216',
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'BestSellersScreen — Owner (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  deviceActivationProvider.overrideWith(
                    () => _StaticActivation(
                      DeviceActivationState.fromIdentity(identity),
                    ),
                  ),
                  canViewBestSellersProvider.overrideWithValue(true),
                  activeCompanyBranchesProvider.overrideWith(
                    (_) => Stream.value(const <BranchOption>[]),
                  ),
                  canViewBestSellersProfitProvider.overrideWithValue(true),
                  bestSellersReportProvider(queryKey)
                      .overrideWith((_) => Stream.value(sampleReport)),
                ],
                child: BestSellersScreen(asOfDateOverride: _asOfUtc),
              ),
            ),
            tashilScenario(
              name: 'BestSellersScreen — Sales Only',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  deviceActivationProvider.overrideWith(
                    () => _StaticActivation(
                      DeviceActivationState.fromIdentity(identity),
                    ),
                  ),
                  canViewBestSellersProvider.overrideWithValue(true),
                  activeCompanyBranchesProvider.overrideWith(
                    (_) => Stream.value(const <BranchOption>[]),
                  ),
                  canViewBestSellersProfitProvider.overrideWithValue(false),
                  bestSellersReportProvider(queryKey)
                      .overrideWith((_) => Stream.value(sampleReport)),
                ],
                child: BestSellersScreen(asOfDateOverride: _asOfUtc),
              ),
            ),
          ],
        );
      },
    );
  });
}
