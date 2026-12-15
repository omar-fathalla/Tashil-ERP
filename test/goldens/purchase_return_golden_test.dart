import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_return_receipt.dart';
import 'package:tashil_erp/features/receiving/presentation/purchase_return_screen.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_provider.dart';

import 'harness.dart';

const _samplePurchase = CommittedPurchase(
  id: '01J0000000PVR0000000000001',
  purchaseNo: 'PUR-D1-00005',
  branchId: '01J0000000BRANCH0000000001',
  deviceId: '01J0000000DEV1CE0000000001',
  deviceSeq: 5,
  deviceTimeMs: 1765792800000,
  businessDay: '20251215',
  createdBy: '01J0000000MEMBER0000000001',
  supplierId: '01J0000000SVPP11ER00000001',
  supplierName: 'شركة الألبان المتحدة',
  paymentMethod: PurchasePaymentMethod.credit,
  subTotal: 24000,
  discount: 0,
  tax: 3360,
  total: 27360,
  lines: <PurchaseLineSnapshot>[
    PurchaseLineSnapshot(
      lineNo: 1,
      productId: '01J0000000PR0DVCT000000001',
      productName: 'لبن جهينة كامل الدسم 1 لتر',
      productUnitId: '01J0000000PVN1T00000000001',
      unitName: 'كرتونة 12',
      unitFactorMilli: 12000,
      quantityMilli: 2000,
      baseQuantityMilli: 24000,
      purchaseUnitCost: 12000,
      unitCost: 1000,
      lineDiscount: 0,
      vatRateBp: 1400,
      lineGross: 24000,
      lineNet: 24000,
      lineTax: 3360,
      lineTotal: 27360,
    ),
  ],
  syncStatus: 'synced',
);

const _sampleReturn = CommittedPurchaseReturn(
  id: '01J0000000RET0000000000001',
  returnNo: 'PRN-00006',
  purchaseId: '01J0000000PVR0000000000001',
  purchaseNo: 'PUR-D1-00005',
  branchId: '01J0000000BRANCH0000000001',
  deviceId: '01J0000000DEV1CE0000000001',
  deviceSeq: 6,
  deviceTimeMs: 1765792800000,
  businessDay: '20251215',
  createdBy: '01J0000000MEMBER0000000001',
  supplierId: '01J0000000SVPP11ER00000001',
  supplierName: 'شركة الألبان المتحدة',
  paymentMethod: PurchasePaymentMethod.credit,
  pricesIncludeVat: false,
  reason: 'عبوات تالفة',
  subTotal: 12000,
  tax: 1680,
  total: 13680,
  lines: <PurchaseReturnLineSnapshot>[
    PurchaseReturnLineSnapshot(
      lineNo: 1,
      productId: '01J0000000PR0DVCT000000001',
      productName: 'لبن جهينة كامل الدسم 1 لتر',
      productUnitId: '01J0000000PVN1T00000000001',
      unitName: 'كرتونة 12',
      unitFactorMilli: 12000,
      quantityMilli: 1000,
      baseQuantityMilli: 12000,
      unitCost: 1000,
      vatRateBp: 1400,
      lineNet: 12000,
      lineTax: 1680,
      lineTotal: 13680,
      trackStock: true,
    ),
  ],
  syncStatus: 'pending',
);

void main() {
  group('PurchaseReturnScreen & thermal slip goldens (SUNMI V3, TAS2-43)', () {
    tashilBrightnessGoldenTests(
      description: 'PurchaseReturnScreen & 58mm slip RTL 360dp',
      fileNamePrefix: 'purchase_return_screen',
      builder: (_) {
        final slip = buildPurchaseReturnReceipt(
          _sampleReturn,
          storeName: 'سوبر ماركت تسهيل',
          storeSubtitle: 'الفرع الرئيسي',
          operatorName: 'أحمد المالك',
        );
        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'PurchaseReturnScreen credit supplier',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [canReturnReceivingProvider.overrideWithValue(true)],
                child: const PurchaseReturnScreen(
                  purchase: _samplePurchase,
                  initialAlreadyReturnedBaseByLine: <int, int>{},
                  initialSupplierBalancePiastres: -27360,
                ),
              ),
            ),
            tashilScenario(
              name: '58mm Supplier Return Slip',
              padding: const EdgeInsets.all(8),
              height: GoldenDevice.sunmiV3.size.height,
              child: SingleChildScrollView(
                child: Center(child: slip.toWidget()),
              ),
            ),
          ],
        );
      },
    );
  });
}
