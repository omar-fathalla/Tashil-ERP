import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_payment_screen.dart'
    show PosSalePrintStatus;
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/sale_return_screen.dart';

import 'harness.dart';

void main() {
  group('POS partial sale return UI goldens (SUNMI V3, TAS2-34)', () {
    tashilBrightnessGoldenTests(
      description: 'SaleReturnScreen & SaleReturnCompletedView RTL 360dp',
      fileNamePrefix: 'sale_return_screen',
      builder: (_) {
        const sampleSale = CommittedSale(
          id: '01J0000000SALE000000000001',
          invoiceNo: 'POS1-20261216-0042',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          deviceSeq: 42,
          deviceTimeMs: 1797415200000,
          businessDay: '20261216',
          createdBy: '01J0000000MEMBER0000000002',
          customerId: kCashCustomerId,
          customerName: kCashCustomerName,
          pricesIncludeVat: true,
          subTotal: 16500,
          discount: 0,
          invoiceDiscount: 0,
          tax: 2026,
          total: 16500,
          paidTotal: 20000,
          changeDue: 3500,
          items: <SaleLineSnapshot>[
            SaleLineSnapshot(
              lineNo: 1,
              productId: '01J0000000PR0DVCT000000001',
              productName: 'لبن جهينة 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 3000,
              baseQuantityMilli: 3000,
              unitPrice: 4500,
              unitCost: 3500,
              costPrice: 3500,
              priceOverridden: false,
              lineDiscount: 0,
              vatRateBp: 1400,
              lineGross: 13500,
              lineNet: 13500,
              lineTax: 1658,
              lineTotal: 13500,
              trackStock: true,
            ),
            SaleLineSnapshot(
              lineNo: 2,
              productId: '01J0000000PR0DVCT000000002',
              productName: 'عصير مانجو 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 1000,
              baseQuantityMilli: 1000,
              unitPrice: 3000,
              unitCost: 2000,
              costPrice: 2000,
              priceOverridden: false,
              lineDiscount: 0,
              vatRateBp: 1400,
              lineGross: 3000,
              lineNet: 3000,
              lineTax: 368,
              lineTotal: 3000,
              trackStock: true,
            ),
          ],
          payments: <SalePaymentSnapshot>[
            SalePaymentSnapshot(
              lineNo: 1,
              method: SalePaymentMethod.cash,
              amount: 20000,
            ),
          ],
          syncStatus: 'synced',
        );

        const sampleReturn = CommittedSaleReturn(
          id: '01J0000000RET0000000000001',
          returnNo: 'POS1-20261216-R-0043',
          saleId: '01J0000000SALE000000000001',
          invoiceNo: 'POS1-20261216-0042',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          deviceSeq: 43,
          deviceTimeMs: 1797416000000,
          businessDay: '20261216',
          createdBy: '01J0000000MEMBER0000000001',
          kind: SaleReturnKind.partialReturn,
          restock: true,
          customerId: kCashCustomerId,
          customerName: kCashCustomerName,
          pricesIncludeVat: true,
          reason: 'منتج تالف',
          refundMethod: SalePaymentMethod.cash,
          refunds: <SaleRefundSnapshot>[
            SaleRefundSnapshot(
              lineNo: 1,
              method: SalePaymentMethod.cash,
              amount: 4500,
            ),
          ],
          subTotal: 4500,
          tax: 553,
          total: 4500,
          items: <SaleReturnLineSnapshot>[
            SaleReturnLineSnapshot(
              lineNo: 1,
              saleLineNo: 1,
              productId: '01J0000000PR0DVCT000000001',
              productName: 'لبن جهينة 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 1000,
              baseQuantityMilli: 1000,
              unitPrice: 4500,
              unitCost: 3500,
              costPrice: 3500,
              vatRateBp: 1400,
              lineNet: 4500,
              lineTax: 553,
              lineTotal: 4500,
              trackStock: true,
              restock: true,
            ),
          ],
          syncStatus: 'pending',
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Partial return form (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [canRefundSaleProvider.overrideWithValue(true)],
                child: const SaleReturnScreen(
                  sale: sampleSale,
                  initialPriorByLine: <int, SaleLineReturnProgress>{
                    1: SaleLineReturnProgress(
                      baseQuantityMilli: 1000,
                      netPiastres: 4500,
                      taxPiastres: 553,
                    ),
                  },
                ),
              ),
            ),
            tashilScenario(
              name: 'Return completed & printed (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: Scaffold(
                appBar: AppBar(
                  title: const Text('تم المرتجع'),
                  automaticallyImplyLeading: false,
                ),
                body: SaleReturnCompletedView(
                  saleReturn: sampleReturn,
                  printStatus: PosSalePrintStatus.printed,
                  onReprint: () {},
                  onDone: () {},
                ),
              ),
            ),
          ],
        );
      },
    );
  });
}
