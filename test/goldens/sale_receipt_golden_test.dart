import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_receipt_builder.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

import 'harness.dart';

void main() {
  group('58mm POS sale receipt goldens (TAS2-24)', () {
    tashilBrightnessGoldenTests(
      description: 'Original vs Copy (نسخة) 58mm thermal sale receipt',
      fileNamePrefix: 'sale_receipt_58mm',
      builder: (_) {
        const company = CompanyProfileView(
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'سوبر ماركت تسهيل',
          taxRegistrationNo: '456-789-123',
          commercialRegisterNo: '98765',
          branchName: 'فرع المعادي',
          branchPhone: '0223581234',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          currency: 'EGP',
          timezone: 'Africa/Cairo',
          receiptFooter: 'شكراً لزيارتكم — الأسعار شاملة الضريبة',
        );

        const sale = CommittedSale(
          id: '01J0000000SALE000000000001',
          invoiceNo: 'POS1-20261216-0042',
          branchId: '01J0000000BRANCH0000000001',
          deviceId: '01J0000000DEV1CE0000000001',
          deviceSeq: 42,
          deviceTimeMs: 1765879200000,
          businessDay: '20261216',
          createdBy: '01J0000000MEMBER0000000002',
          customerId: kCashCustomerId,
          customerName: kCashCustomerName,
          pricesIncludeVat: true,
          subTotal: 21000,
          discount: 1000,
          invoiceDiscount: 1000,
          tax: 2456,
          total: 20000,
          paidTotal: 25000,
          changeDue: 5000,
          items: <SaleLineSnapshot>[
            SaleLineSnapshot(
              lineNo: 1,
              productId: '01J0000000PR0DVCT000000001',
              productName: 'لبن جهينة 1 لتر',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 2000,
              baseQuantityMilli: 2000,
              unitPrice: 4500,
              unitCost: 3500,
              costPrice: 3500,
              priceOverridden: false,
              lineDiscount: 0,
              vatRateBp: 1400,
              lineGross: 9000,
              lineNet: 9000,
              lineTax: 1105,
              lineTotal: 9000,
              trackStock: true,
            ),
            SaleLineSnapshot(
              lineNo: 2,
              productId: '01J0000000PR0DVCT000000002',
              productName: 'جبنة رومي قديم',
              unitName: 'كجم',
              unitFactorMilli: 1000,
              quantityMilli: 500,
              baseQuantityMilli: 500,
              unitPrice: 24000,
              unitCost: 19000,
              costPrice: 19000,
              priceOverridden: false,
              lineDiscount: 1000,
              vatRateBp: 1400,
              lineGross: 12000,
              lineNet: 11000,
              lineTax: 1351,
              lineTotal: 11000,
              trackStock: true,
            ),
          ],
          payments: <SalePaymentSnapshot>[
            SalePaymentSnapshot(
              lineNo: 1,
              method: SalePaymentMethod.wallet,
              amount: 10000,
              reference: 'InstaPay',
            ),
            SalePaymentSnapshot(
              lineNo: 2,
              method: SalePaymentMethod.cash,
              amount: 15000,
            ),
          ],
          syncStatus: 'pending',
        );

        final originalDoc = buildSaleReceiptDocument(
          sale: sale,
          company: company,
          cashierName: 'سارة محمود',
        );
        final copyDoc = buildSaleReceiptDocument(
          sale: sale,
          company: company,
          cashierName: 'سارة محمود',
          isCopy: true,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Original 58mm receipt',
              width: 400,
              padding: const EdgeInsets.all(8),
              child: originalDoc.toWidget(),
            ),
            tashilScenario(
              name: 'Copy reprint 58mm receipt (نسخة)',
              width: 400,
              padding: const EdgeInsets.all(8),
              child: copyDoc.toWidget(),
            ),
          ],
        );
      },
    );
  });
}
