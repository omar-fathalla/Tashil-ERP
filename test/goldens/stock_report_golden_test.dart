import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';
import 'package:tashil_erp/features/reports/domain/stock_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_screen.dart';

import 'harness.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _catDrinks = '01J0000000CAT0000000000001';
const String _catSnacks = '01J0000000CAT0000000000002';
const int _asOfMs = 1797415200000;
const int _dayMs = Duration.millisecondsPerDay;

class _StaticActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

void main() {
  group('StockReportScreen goldens (SUNMI V3, TAS2-27)', () {
    tashilBrightnessGoldenTests(
      description: 'StockReportScreen RTL 360dp (owner vs plain viewer)',
      fileNamePrefix: 'stock_report_screen',
      builder: (_) {
        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _asOfMs,
        );

        const sampleReport = StockReportData(
          branchId: _branchId,
          asOfMs: _asOfMs,
          stagnantDays: kDefaultStagnantDays,
          totalProducts: 3,
          totalCostValue: 150000,
          totalSellingValue: 245000,
          lowStockCount: 1,
          outOfStockCount: 1,
          stagnantCount: 1,
          byCategory: <StockCategoryValuation>[
            StockCategoryValuation(
              categoryId: _catDrinks,
              categoryName: 'مشروبات',
              productCount: 2,
              totalQuantityMilli: 100000,
              costValue: 120000,
              sellingValue: 200000,
              lowStockCount: 0,
              outOfStockCount: 1,
              stagnantCount: 0,
            ),
            StockCategoryValuation(
              categoryId: _catSnacks,
              categoryName: 'مقرمشات',
              productCount: 1,
              totalQuantityMilli: 30000,
              costValue: 30000,
              sellingValue: 45000,
              lowStockCount: 1,
              outOfStockCount: 0,
              stagnantCount: 1,
            ),
          ],
          items: <StockReportItem>[
            StockReportItem(
              productId: '01J0000000PROD000000000001',
              productName: 'كولا 1 لتر',
              sku: 'DRK-001',
              categoryId: _catDrinks,
              categoryName: 'مشروبات',
              unitName: 'قطعة',
              unitDecimals: 0,
              quantityMilli: 100000,
              minStockMilli: 20000,
              costPrice: 1200,
              sellingPrice: 2000,
              costValue: 120000,
              sellingValue: 200000,
              productCreatedAtMs: _asOfMs - 90 * _dayMs,
              lastSoldAtMs: _asOfMs - 2 * _dayMs,
              isOutOfStock: false,
              isLowStock: false,
              isStagnant: false,
            ),
            StockReportItem(
              productId: '01J0000000PROD000000000002',
              productName: 'شيبسي عائلي',
              sku: 'SNK-002',
              categoryId: _catSnacks,
              categoryName: 'مقرمشات',
              unitName: 'قطعة',
              unitDecimals: 0,
              quantityMilli: 30000,
              minStockMilli: 50000,
              costPrice: 1000,
              sellingPrice: 1500,
              costValue: 30000,
              sellingValue: 45000,
              productCreatedAtMs: _asOfMs - 120 * _dayMs,
              lastSoldAtMs: _asOfMs - 45 * _dayMs,
              isOutOfStock: false,
              isLowStock: true,
              isStagnant: true,
            ),
            StockReportItem(
              productId: '01J0000000PROD000000000003',
              productName: 'مياه معدنية',
              sku: 'DRK-003',
              categoryId: _catDrinks,
              categoryName: 'مشروبات',
              unitName: 'قطعة',
              unitDecimals: 0,
              quantityMilli: 0,
              minStockMilli: 24000,
              costPrice: 300,
              sellingPrice: 500,
              costValue: 0,
              sellingValue: 0,
              productCreatedAtMs: _asOfMs - 60 * _dayMs,
              lastSoldAtMs: _asOfMs - 1 * _dayMs,
              isOutOfStock: true,
              isLowStock: false,
              isStagnant: false,
            ),
          ],
        );

        const queryKey = (branchId: _branchId, asOfMs: _asOfMs);

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'StockReportScreen — Owner (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  deviceActivationProvider.overrideWith(
                    () => _StaticActivation(
                      DeviceActivationState.fromIdentity(identity),
                    ),
                  ),
                  canViewStockReportProvider.overrideWithValue(true),
                  activeCompanyBranchesProvider.overrideWith(
                    (_) => Stream.value(const <BranchOption>[]),
                  ),
                  canViewStockCostProvider.overrideWithValue(true),
                  stockReportProvider(queryKey)
                      .overrideWith((_) => Stream.value(sampleReport)),
                ],
                child: const StockReportScreen(asOfMsOverride: _asOfMs),
              ),
            ),
            tashilScenario(
              name: 'StockReportScreen — Viewer (No Cost)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  deviceActivationProvider.overrideWith(
                    () => _StaticActivation(
                      DeviceActivationState.fromIdentity(identity),
                    ),
                  ),
                  canViewStockReportProvider.overrideWithValue(true),
                  activeCompanyBranchesProvider.overrideWith(
                    (_) => Stream.value(const <BranchOption>[]),
                  ),
                  canViewStockCostProvider.overrideWithValue(false),
                  stockReportProvider(queryKey)
                      .overrideWith((_) => Stream.value(sampleReport)),
                ],
                child: const StockReportScreen(asOfMsOverride: _asOfMs),
              ),
            ),
          ],
        );
      },
    );
  });
}
