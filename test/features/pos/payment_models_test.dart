import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/payment_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_receipt_builder.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

void main() {
  group('PosPaymentKeypadBuffer', () {
    test('builds integer piastres without double precision loss', () {
      var raw = '';
      for (final key in const <KeypadKey>[
        DigitKey('1'),
        DigitKey('2'),
        DigitKey('5'),
        DigitKey('.'),
        DigitKey('5'),
        DigitKey('0'),
        DigitKey('9'), // ignored beyond 2 decimals
      ]) {
        raw = PosPaymentKeypadBuffer.applyKey(raw, key);
      }
      expect(raw, '125.50');
      expect(PosPaymentKeypadBuffer.toPiastres(raw), 12550);

      raw = PosPaymentKeypadBuffer.applyKey(raw, const BackspaceKey());
      expect(raw, '125.5');
      expect(PosPaymentKeypadBuffer.toPiastres(raw), 12550);
    });

    test('replaces pre-filled amount on first digit and handles decimal', () {
      expect(
        PosPaymentKeypadBuffer.applyKey(
          '90',
          const DigitKey('2'),
          replaceOnDigit: true,
        ),
        '2',
      );
      expect(
        PosPaymentKeypadBuffer.applyKey(
          '90',
          const DigitKey('.'),
          replaceOnDigit: true,
        ),
        '0.',
      );
      expect(PosPaymentKeypadBuffer.applyKey('0', const DigitKey('5')), '5');
      expect(PosPaymentKeypadBuffer.applyKey('', const DigitKey('00')), '0');
      expect(PosPaymentKeypadBuffer.fromPiastres(10000), '100');
      expect(PosPaymentKeypadBuffer.fromPiastres(12505), '125.05');
      expect(PosPaymentKeypadBuffer.fromPiastres(0), '');
    });
  });

  group('formatPaymentReference', () {
    test('formats cash, card, and wallet (InstaPay / Vodafone Cash)', () {
      expect(
        formatPaymentReference(
          method: SalePaymentMethod.cash,
          reference: 'ignored',
        ),
        isNull,
      );
      expect(
        formatPaymentReference(
          method: SalePaymentMethod.card,
          reference: '  4321  ',
        ),
        '4321',
      );
      expect(
        formatPaymentReference(
          method: SalePaymentMethod.card,
          reference: '   ',
        ),
        isNull,
      );
      expect(
        formatPaymentReference(
          method: SalePaymentMethod.wallet,
          walletProvider: PosWalletProvider.instapay,
        ),
        'InstaPay',
      );
      expect(
        formatPaymentReference(
          method: SalePaymentMethod.wallet,
          walletProvider: PosWalletProvider.vodafoneCash,
          reference: '9912',
        ),
        'فودافون كاش · 9912',
      );
    });
  });

  group('PosPaymentState', () {
    test('defaults to exact cash payment and calculates quick-note change', () {
      final initial = PosPaymentState.initial(totalPiastres: 13550);
      expect(initial.activeMethod, SalePaymentMethod.cash);
      expect(initial.activeAmountPiastres, 13550);
      expect(initial.paidTotalPiastres, 13550);
      expect(initial.changeDuePiastres, 0);
      expect(initial.shortfallPiastres, 0);
      expect(initial.canSubmit, isTrue);

      // Cashier taps 200 EGP note -> 64.50 EGP change due.
      final with200 = initial.applyQuickAmount(20000);
      expect(with200.paidTotalPiastres, 20000);
      expect(with200.changeDuePiastres, 6450);
      expect(with200.shortfallPiastres, 0);
      expect(with200.canSubmit, isTrue);

      // Cashier taps 100 EGP note -> 35.50 EGP shortfall, cannot submit yet.
      final with100 = initial.applyQuickAmount(10000);
      expect(with100.paidTotalPiastres, 10000);
      expect(with100.shortfallPiastres, 3550);
      expect(with100.changeDuePiastres, 0);
      expect(with100.canSubmit, isFalse);
      expect(with100.canAddSplitTender, isTrue);
    });

    test('supports split card + cash payment with cash change', () {
      final initial = PosPaymentState.initial(totalPiastres: 12000);
      final cardPartial = initial
          .selectMethod(SalePaymentMethod.card)
          .setReference('7788')
          .applyQuickAmount(5000);
      expect(cardPartial.canAddSplitTender, isTrue);

      final afterSplit = cardPartial.addCurrentTenderAndContinue();
      expect(afterSplit.committedTenders, hasLength(1));
      expect(afterSplit.committedTenders.first.method, SalePaymentMethod.card);
      expect(afterSplit.committedTenders.first.amountPiastres, 5000);
      expect(afterSplit.committedTenders.first.formattedReference, '7788');
      // Auto-switches to cash prefilled with exact remaining 70.00 EGP.
      expect(afterSplit.activeMethod, SalePaymentMethod.cash);
      expect(afterSplit.activeAmountPiastres, 7000);
      expect(afterSplit.canSubmit, isTrue);

      // Customer hands 100 EGP cash note -> 30.00 EGP change due.
      final withCash100 = afterSplit.applyQuickAmount(10000);
      expect(withCash100.paidTotalPiastres, 15000);
      expect(withCash100.changeDuePiastres, 3000);
      expect(withCash100.changeExceedsCash, isFalse);
      expect(withCash100.canSubmit, isTrue);

      final inputs = withCash100.toSalePaymentInputs();
      expect(inputs, hasLength(2));
      expect(inputs[0].method, SalePaymentMethod.card);
      expect(inputs[0].amount, 5000);
      expect(inputs[0].reference, '7788');
      expect(inputs[1].method, SalePaymentMethod.cash);
      expect(inputs[1].amount, 10000);
      expect(inputs[1].reference, isNull);

      // Removing committed split tender restores full remaining balance.
      final removed = withCash100.removeCommittedTenderAt(0);
      expect(removed.committedTenders, isEmpty);
      expect(removed.remainingBeforeActivePiastres, 12000);
    });

    test('blocks non-cash overpayment (change_exceeds_cash)', () {
      var state = PosPaymentState.initial(totalPiastres: 9000)
          .selectMethod(SalePaymentMethod.wallet)
          .selectWalletProvider(PosWalletProvider.instapay);
      // Manually type 100 EGP on wallet for a 90 EGP invoice.
      state = state
          .applyKeypadKey(const DigitKey('1'))
          .applyKeypadKey(const DigitKey('0'))
          .applyKeypadKey(const DigitKey('0'));
      expect(state.paidTotalPiastres, 10000);
      expect(state.changeDuePiastres, 1000);
      expect(state.cashPaidTotalPiastres, 0);
      expect(state.changeExceedsCash, isTrue);
      expect(state.validationErrorAr, isNotNull);
      expect(state.canSubmit, isFalse);

      // Switching back to cash resolves the error.
      final asCash = state.selectMethod(SalePaymentMethod.cash);
      expect(asCash.changeExceedsCash, isFalse);
      expect(asCash.canSubmit, isTrue);

      // Switching from overpaid cash to card clamps to exact remaining 90 EGP.
      final clampedCard = asCash.selectMethod(SalePaymentMethod.card);
      expect(clampedCard.activeAmountPiastres, 9000);
      expect(clampedCard.changeExceedsCash, isFalse);
      expect(clampedCard.canSubmit, isTrue);
    });

    test('handles zero-total (100% discounted) invoice cleanly', () {
      final zero = PosPaymentState.initial(totalPiastres: 0);
      expect(zero.canSubmit, isTrue);
      final inputs = zero.toSalePaymentInputs();
      expect(inputs, hasLength(1));
      expect(inputs.first.method, SalePaymentMethod.cash);
      expect(inputs.first.amount, 0);
    });
  });

  group('buildSaleReceiptDocument', () {
    test('maps committed sale snapshots, payments, copy watermark, and QR', () {
      const sale = CommittedSale(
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
            productName: 'لبن جهينة',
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
            method: SalePaymentMethod.wallet,
            amount: 5000,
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

      const company = CompanyProfileView(
        code: 'TASHIL',
        legalName: 'شركة تسهيل للتجارة',
        tradeName: 'ماركت تسهيل',
        taxRegistrationNo: '123-456-789',
        branchName: 'فرع المعادي',
        pricesIncludeVat: true,
        defaultVatRateBp: 1400,
        currency: 'EGP',
        timezone: 'Africa/Cairo',
        receiptFooter: 'شكراً لتسوقكم معنا',
      );

      final original = buildSaleReceiptDocument(
        sale: sale,
        company: company,
        cashierName: 'كريم الكاشير',
      );
      expect(original.storeName, 'ماركت تسهيل');
      expect(original.storeSubtitle, contains('فرع المعادي'));
      expect(original.storeSubtitle, contains('123-456-789'));
      expect(original.bannerText, isNull);
      expect(original.invoiceNo, 'D1-20261216-0001');
      expect(original.cashierName, 'كريم الكاشير');
      expect(original.lines, hasLength(1));
      expect(original.lines.first.name, 'لبن جهينة (قطعة)');
      expect(original.subtotalPiastres, 15000);
      expect(original.discountPiastres, 1000);
      expect(original.vatPiastres, 1719);
      expect(original.vatLabel, 'يشمل ضريبة ق.م');
      expect(original.totalPiastres, 14000);
      expect(original.paidPiastres, 20000);
      expect(original.changePiastres, 6000);
      expect(original.footer, contains('InstaPay'));
      expect(original.footer, contains('شكراً لتسوقكم معنا'));
      expect(original.qrData, contains('D1-20261216-0001'));

      final copy = buildSaleReceiptDocument(
        sale: sale,
        company: company,
        cashierName: 'كريم الكاشير',
        isCopy: true,
      );
      expect(copy.bannerText, 'نسخة');
    });
  });
}
