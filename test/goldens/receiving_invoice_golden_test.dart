import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_line_editor_sheet.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_review_dialog.dart';

import 'harness.dart';

void main() {
  group('Receiving UI goldens (SUNMI V3, TAS2-19)', () {
    tashilBrightnessGoldenTests(
      description: 'ReceivingReviewDialog & ReceivingLineEditorSheet RTL 360dp',
      fileNamePrefix: 'receiving_invoice_dialogs',
      builder: (_) {
        const reviewSummary = ReceivingReviewSummary(
          supplierName: 'شركة الألبان المتحدة',
          supplierInvoiceNo: 'SUP-2026-44',
          paymentMethod: PurchasePaymentMethod.credit,
          lineCount: 2,
          totalBaseQuantityMilli: 36000,
          subTotal: 42000,
          discount: 2000,
          tax: 5600,
          total: 45600,
          pricesIncludeVat: false,
        );

        const unitChoices = <ReceivingUnitChoice>[
          ReceivingUnitChoice(name: 'قطعة', factorMilli: 1000),
          ReceivingUnitChoice(
            productUnitId: '01J0000000PR0DVN1T00000001',
            name: 'كرتونة 12',
            factorMilli: 12000,
          ),
        ];

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Totals review dialog (before post)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const Scaffold(
                body: Center(
                  child: ReceivingReviewDialog(summary: reviewSummary),
                ),
              ),
            ),
            tashilScenario(
              name: 'Carton line editor + WAC preview',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ReceivingLineEditorSheet(
                    productName: 'لبن جهينة كامل الدسم 1 لتر',
                    baseUnitName: 'قطعة',
                    currentStockMilli: 12000,
                    currentCostPrice: 1000,
                    unitChoices: unitChoices,
                    initialUnitId: '01J0000000PR0DVN1T00000001',
                    initialQuantityMilli: 1000,
                    initialPurchaseUnitCost: 19200,
                    isEditingExisting: true,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  });
}
