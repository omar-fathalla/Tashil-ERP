import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';

import 'harness.dart';

void main() {
  group('POS sales history UI goldens (SUNMI V3, TAS2-25)', () {
    tashilBrightnessGoldenTests(
      description: 'SalesHistoryScreen & SaleDetailsPanel RTL 360dp',
      fileNamePrefix: 'sales_history_screen',
      builder: (_) {
        const activeSale = CommittedSale(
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
          subTotal: 15000,
          discount: 1000,
          invoiceDiscount: 1000,
          tax: 1719,
          total: 14000,
          paidTotal: 20000,
          changeDue: 6000,
          items: <SaleLineSnapshot>[
            SaleLineSnapshot(
              lineNo: 1,
              productId: '01J0000000PR0DVCT000000001',
              productName: 'لبن جهينة 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 2000,
              baseQuantityMilli: 2000,
              unitPrice: 7500,
              unitCost: 6000,
              costPrice: 6000,
              priceOverridden: false,
              lineDiscount: 1000,
              vatRateBp: 1400,
              lineGross: 15000,
              lineNet: 14000,
              lineTax: 1719,
              lineTotal: 14000,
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

        const voidedSale = CommittedSale(
          id: '01J0000000SALE000000000002',
          invoiceNo: 'POS1-20261216-0041',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          deviceSeq: 41,
          deviceTimeMs: 1797411600000,
          businessDay: '20261216',
          createdBy: '01J0000000MEMBER0000000002',
          customerId: kCashCustomerId,
          customerName: kCashCustomerName,
          pricesIncludeVat: true,
          subTotal: 4500,
          discount: 0,
          invoiceDiscount: 0,
          tax: 553,
          total: 4500,
          paidTotal: 4500,
          changeDue: 0,
          items: <SaleLineSnapshot>[
            SaleLineSnapshot(
              lineNo: 1,
              productId: '01J0000000PR0DVCT000000001',
              productName: 'لبن جهينة 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 1000,
              baseQuantityMilli: 1000,
              unitPrice: 4500,
              unitCost: 3500,
              costPrice: 3500,
              priceOverridden: false,
              lineDiscount: 0,
              vatRateBp: 1400,
              lineGross: 4500,
              lineNet: 4500,
              lineTax: 553,
              lineTotal: 4500,
              trackStock: true,
            ),
          ],
          payments: <SalePaymentSnapshot>[
            SalePaymentSnapshot(
              lineNo: 1,
              method: SalePaymentMethod.wallet,
              amount: 4500,
              reference: 'InstaPay',
            ),
          ],
          syncStatus: 'pending',
          voidId: '01J0000000V01D000000000001',
          voidReason: 'خطأ إدخال',
          voidedAtMs: 1797412000000,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Sales history list (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  canSellPosProvider.overrideWithValue(true),
                  canCancelSaleProvider.overrideWithValue(true),
                  canRefundSaleProvider.overrideWithValue(true),
                  filteredSalesHistoryProvider.overrideWith(
                    (_) => Stream<List<CommittedSale>>.value(
                      const <CommittedSale>[activeSale, voidedSale],
                    ),
                  ),
                  filteredPartialReturnsProvider.overrideWith(
                    (_) => Stream<List<CommittedSaleReturn>>.value(
                      const <CommittedSaleReturn>[],
                    ),
                  ),
                ],
                child: const SalesHistoryScreen(),
              ),
            ),
            tashilScenario(
              name: 'Sale details panel (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  canCancelSaleProvider.overrideWithValue(true),
                  canRefundSaleProvider.overrideWithValue(true),
                  saleReturnsForSaleProvider(activeSale.id).overrideWith(
                    (_) => Stream<List<CommittedSaleReturn>>.value(
                      const <CommittedSaleReturn>[],
                    ),
                  ),
                  etaReceiptStatusProvider(activeSale.invoiceNo).overrideWith(
                    (_) => Stream<EtaReceiptStatusRow?>.value(null),
                  ),
                ],
                child: const Scaffold(body: SaleDetailsPanel(sale: activeSale)),
              ),
            ),
          ],
        );
      },
    );
  });
}
