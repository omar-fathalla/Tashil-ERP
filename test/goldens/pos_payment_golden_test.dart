import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_payment_screen.dart';

import 'harness.dart';

void main() {
  group('POS payment UI goldens (SUNMI V3, TAS2-23)', () {
    tashilBrightnessGoldenTests(
      description: 'PosPaymentScreen & PosSaleCompletedView RTL 360dp',
      fileNamePrefix: 'pos_payment_screen',
      builder: (_) {
        const cart = PosCartState(
          lines: <PosCartLine>[
            PosCartLine(
              productId: '01J0000000PR0DVCT000000001',
              productName: 'لبن جهينة 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 2000,
              catalogUnitPrice: 4500,
              unitPrice: 4500,
              vatRateBp: 1400,
            ),
            PosCartLine(
              productId: '01J0000000PR0DVCT000000002',
              productName: 'جبنة رومي قديم',
              unitName: 'كجم',
              unitFactorMilli: 1000,
              quantityMilli: 250,
              catalogUnitPrice: 24000,
              unitPrice: 24000,
              vatRateBp: 0,
            ),
          ],
        );

        const committedSale = CommittedSale(
          id: '01J0000000SALE000000000001',
          invoiceNo: 'D1-20261216-0001',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          deviceSeq: 1,
          deviceTimeMs: 1765879200000,
          businessDay: '20261216',
          createdBy: '01J0000000MEMBER0000000002',
          customerId: kCashCustomerId,
          customerName: kCashCustomerName,
          pricesIncludeVat: true,
          subTotal: 15000,
          discount: 0,
          invoiceDiscount: 0,
          tax: 1105,
          total: 15000,
          paidTotal: 20000,
          changeDue: 5000,
          items: <SaleLineSnapshot>[],
          payments: <SalePaymentSnapshot>[
            SalePaymentSnapshot(
              lineNo: 1,
              method: SalePaymentMethod.cash,
              amount: 20000,
            ),
          ],
          syncStatus: 'pending',
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Payment entry (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const ProviderScope(child: PosPaymentScreen(cart: cart)),
            ),
            tashilScenario(
              name: 'Sale completed & printed (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: Scaffold(
                appBar: AppBar(
                  title: const Text('تم البيع'),
                  automaticallyImplyLeading: false,
                ),
                body: PosSaleCompletedView(
                  sale: committedSale,
                  printStatus: PosSalePrintStatus.printed,
                  onReprint: () {},
                  onNewSale: () {},
                ),
              ),
            ),
          ],
        );
      },
    );
  });
}
