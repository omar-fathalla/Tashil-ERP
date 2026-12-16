import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_receipt_builder.dart';
import 'package:tashil_erp/features/pos/presentation/offers_screen.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

import 'harness.dart';

const _nowMs = 1797415200000;
const _dayMs = 86400000;

const _sampleOffers = <ScheduledOffer>[
  ScheduledOffer(
    id: '01J00000000FFER00000000001',
    name: 'اشتري 2 والتالت ببلاش',
    kind: OfferKind.buyXGetY,
    targetType: OfferTargetType.product,
    targetId: '01J0000000PR0D000000000001',
    targetName: 'لبن جهينة 1 لتر',
    buyQtyMilli: 2000,
    freeQtyMilli: 1000,
    startsAtMs: _nowMs - _dayMs,
    endsAtMs: _nowMs + (6 * _dayMs),
  ),
  ScheduledOffer(
    id: '01J00000000FFER00000000002',
    name: 'خصم 15% على الألبان',
    kind: OfferKind.percent,
    targetType: OfferTargetType.category,
    targetId: '01J0000000CAT0000000000001',
    targetName: 'ألبان وأجبان',
    discountBp: 1500,
    startsAtMs: _nowMs + (2 * _dayMs),
    endsAtMs: _nowMs + (10 * _dayMs),
  ),
  ScheduledOffer(
    id: '01J00000000FFER00000000003',
    name: 'خصم 5 جنيه على الجبنة',
    kind: OfferKind.fixedAmount,
    targetType: OfferTargetType.product,
    targetId: '01J0000000PR0D000000000002',
    targetName: 'جبنة بيضاء 500 جم',
    discountAmountPiastres: 500,
    startsAtMs: _nowMs - (10 * _dayMs),
    endsAtMs: _nowMs - _dayMs,
  ),
];

const _sampleOfferSale = CommittedSale(
  id: '01J0000000SALE000000000001',
  invoiceNo: 'POS1-20261216-0007',
  branchId: '01J0000000BRANCH0000000001',
  deviceId: '01J0000000DEV1CE0000000001',
  deviceSeq: 7,
  deviceTimeMs: _nowMs,
  businessDay: '20261216',
  createdBy: '01J0000000MEMBER0000000002',
  customerName: 'عميل نقدي',
  pricesIncludeVat: true,
  subTotal: 15000,
  discount: 5000,
  invoiceDiscount: 0,
  tax: 1228,
  total: 10000,
  paidTotal: 10000,
  changeDue: 0,
  items: [
    SaleLineSnapshot(
      lineNo: 1,
      productId: '01J0000000PR0D000000000001',
      productName: 'لبن جهينة 1 لتر',
      unitName: 'قطعة',
      unitFactorMilli: 1000,
      quantityMilli: 3000,
      baseQuantityMilli: 3000,
      unitPrice: 5000,
      unitCost: 3500,
      costPrice: 3500,
      priceOverridden: false,
      lineDiscount: 5000,
      offerId: '01J00000000FFER00000000001',
      offerName: 'اشتري 2 والتالت ببلاش',
      offerDiscount: 5000,
      vatRateBp: 1400,
      lineGross: 15000,
      lineNet: 8772,
      lineTax: 1228,
      lineTotal: 10000,
      trackStock: true,
    ),
  ],
  payments: [
    SalePaymentSnapshot(
      lineNo: 1,
      method: SalePaymentMethod.cash,
      amount: 10000,
    ),
  ],
  syncStatus: 'pending',
);

const _sampleCompany = CompanyProfileView(
  code: 'TASHIL',
  legalName: 'شركة تسهيل للتجارة',
  tradeName: 'ماركت تسهيل',
  currency: 'EGP',
  timezone: 'Africa/Cairo',
  branchName: 'فرع المعادي',
  pricesIncludeVat: true,
  defaultVatRateBp: 1400,
);

void main() {
  group('Scheduled Offers & Offer Receipt goldens (TAS2-38)', () {
    tashilBrightnessGoldenTests(
      description: 'OffersScreen & 58mm Offer Receipt RTL 360dp',
      fileNamePrefix: 'scheduled_offers',
      builder: (_) {
        final doc = buildSaleReceiptDocument(
          sale: _sampleOfferSale,
          company: _sampleCompany,
          cashierName: 'كريم الكاشير',
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'OffersScreen (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  clockProvider.overrideWithValue(
                    () => DateTime.fromMillisecondsSinceEpoch(
                      _nowMs,
                      isUtc: true,
                    ),
                  ),
                  canManageOffersProvider.overrideWithValue(true),
                ],
                child: const OffersScreen(initialOffers: _sampleOffers),
              ),
            ),
            tashilScenario(
              name: '58mm Offer Receipt thermal slip',
              padding: const EdgeInsets.all(8),
              width: 400,
              child: ReceiptPreview(
                storeName: doc.storeName,
                storeSubtitle: doc.storeSubtitle,
                invoiceNo: doc.invoiceNo,
                dateTime: doc.dateTime,
                cashierName: doc.cashierName,
                lines: doc.lines,
                subtotalPiastres: doc.subtotalPiastres,
                discountPiastres: doc.discountPiastres,
                vatPiastres: doc.vatPiastres,
                vatLabel: doc.vatLabel,
                totalPiastres: doc.totalPiastres,
                paidPiastres: doc.paidPiastres,
                changePiastres: doc.changePiastres,
                qrData: doc.qrData,
                footer: doc.footer,
              ),
            ),
          ],
        );
      },
    );
  });
}
