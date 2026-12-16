import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_invoice_discount_sheet.dart';
import 'package:tashil_erp/features/pos/presentation/pos_line_editor_sheet.dart';

import 'harness.dart';

void main() {
  group('POS cart UI goldens (SUNMI V3, TAS2-22)', () {
    tashilBrightnessGoldenTests(
      description: 'PosLineEditorSheet & PosInvoiceDiscountSheet RTL 360dp',
      fileNamePrefix: 'pos_cart_sheets',
      builder: (_) {
        const cheeseLine = PosCartLine(
          productId: '01J0000000PR0DVCT000000002',
          productName: 'جبنة رومي قديم',
          unitName: 'كجم',
          unitFactorMilli: 1000,
          quantityMilli: 1500,
          catalogUnitPrice: 24000,
          unitPrice: 24000,
          vatRateBp: 0,
          allowsFractional: true,
          isWeighed: true,
          availableStockMilli: 10000,
          minStockMilli: 2000,
        );

        const milkLine = PosCartLine(
          productId: '01J0000000PR0DVCT000000001',
          productName: 'لبن جهينة 1 لتر',
          unitName: 'قطعة',
          unitFactorMilli: 1000,
          quantityMilli: 2000,
          catalogUnitPrice: 4500,
          unitPrice: 4500,
          vatRateBp: 1400,
          availableStockMilli: 20000,
          minStockMilli: 5000,
        );

        const unitChoices = <PosUnitChoice>[
          PosUnitChoice(
            name: 'كجم',
            factorMilli: 1000,
            catalogPricePiastres: 24000,
          ),
        ];

        const cart = PosCartState(
          lines: <PosCartLine>[milkLine, cheeseLine],
          invoiceDiscount: 2000,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Weighed line editor (cashier locked)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: PosLineEditorSheet(
                    line: cheeseLine,
                    unitChoices: unitChoices,
                    pricesIncludeVat: true,
                    canOverridePrice: false,
                    canDiscount: false,
                    onRequestPriceOverride: () async => null,
                    onRequestDiscountOverride: (_) async => null,
                  ),
                ),
              ),
            ),
            tashilScenario(
              name: 'Invoice discount sheet (manager)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: const Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: PosInvoiceDiscountSheet(
                    cart: cart,
                    canDiscount: true,
                    maxDiscountBp: 10000,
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
