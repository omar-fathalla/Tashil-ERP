import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/eta/eta_qr_helper.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

/// Builds a 58mm thermal [ReceiptDocument] from an already-committed
/// [CommittedSale] (`AGENTS.md` Rule #10: Commit, then print; `TAS2-23`,
/// `TAS2-24`).
///
/// Uses only the immutable snapshots persisted on [sale] plus read-only store
/// profile metadata so later catalog or price changes never alter reprinted
/// receipts (`AGENTS.md` Rule #11).
///
/// When [isCopy] is `true`, sets `bannerText` to `'نسخة'` (or
/// `'نسخة — فاتورة ملغاة'` for voided invoices) so reprinted receipts are
/// clearly watermarked on 58mm thermal paper (`TAS2-24` AC #2).
ReceiptDocument buildSaleReceiptDocument({
  required CommittedSale sale,
  CompanyProfileView? company,
  String? cashierName,
  bool isCopy = false,
  String? etaStatus,
  String? etaUuid,
  String? etaQrUrl,
}) {
  final storeName = company?.tradeName.trim().isNotEmpty == true
      ? company!.tradeName.trim()
      : 'تسهيل ERP';

  final branchLineParts = <String>[
    if (company?.branchName != null && company!.branchName!.trim().isNotEmpty)
      company.branchName!.trim(),
    if (company?.branchPhone != null && company!.branchPhone!.trim().isNotEmpty)
      company.branchPhone!.trim(),
  ];

  final regLineParts = <String>[
    if (company?.taxRegistrationNo != null &&
        company!.taxRegistrationNo!.trim().isNotEmpty)
      'الرقم الضريبي ${company.taxRegistrationNo!.trim()}',
    if (company?.commercialRegisterNo != null &&
        company!.commercialRegisterNo!.trim().isNotEmpty)
      'س.ت ${company.commercialRegisterNo!.trim()}',
  ];

  final subtitleParts = <String>[
    if (company?.receiptHeader != null &&
        company!.receiptHeader!.trim().isNotEmpty)
      company.receiptHeader!.trim(),
    if (branchLineParts.isNotEmpty) branchLineParts.join(' · '),
    if (company?.addressFormatted != null &&
        company!.addressFormatted!.trim().isNotEmpty)
      company.addressFormatted!.trim(),
    if (regLineParts.isNotEmpty) regLineParts.join(' · '),
    if (sale.customerId != null && sale.customerId != kCashCustomerId)
      'العميل: ${sale.customerName}',
  ];

  final String? bannerText;
  if (isCopy && sale.isVoided) {
    bannerText = 'نسخة — فاتورة ملغاة';
  } else if (isCopy) {
    bannerText = 'نسخة';
  } else if (sale.isVoided) {
    bannerText = 'فاتورة ملغاة';
  } else {
    bannerText = null;
  }

  final receiptLines = <ReceiptLine>[
    for (final line in sale.items)
      ReceiptLine(
        name: line.unitName.trim().isEmpty
            ? line.productName
            : '${line.productName} (${line.unitName})',
        quantityMilli: line.quantityMilli,
        unitPricePiastres: line.unitPrice,
        lineTotalPiastres: line.lineTotal,
        subtitle:
            line.offerName != null &&
                line.offerName!.trim().isNotEmpty &&
                line.offerDiscount > 0
            ? 'عرض: ${line.offerName!.trim()} '
                  '(-${Money.amount(line.offerDiscount)})'
            : null,
      ),
  ];

  final paymentLines = <String>[
    for (final p in sale.payments) _formatPaymentLine(p),
  ];

  final etaAccepted = etaStatus == null || isPrintableEtaStatus(etaStatus);
  final trimmedEtaUuid = etaAccepted ? etaUuid?.trim() : null;
  final trimmedEtaQrUrl = etaAccepted ? etaQrUrl?.trim() : null;
  final hasEtaQr = trimmedEtaQrUrl != null && trimmedEtaQrUrl.isNotEmpty;

  final footerParts = <String>[
    if (paymentLines.isNotEmpty) 'الدفع: ${paymentLines.join(' + ')}',
    if (trimmedEtaUuid != null && trimmedEtaUuid.isNotEmpty)
      'ETA UUID: $trimmedEtaUuid',
    if (company?.receiptFooter != null &&
        company!.receiptFooter!.trim().isNotEmpty)
      company.receiptFooter!.trim()
    else if (sale.pricesIncludeVat)
      'شكراً لزيارتكم — الأسعار شاملة ضريبة القيمة المضافة'
    else
      'شكراً لزيارتكم',
  ];

  return ReceiptDocument(
    storeName: storeName,
    storeSubtitle: subtitleParts.isEmpty ? null : subtitleParts.join('\n'),
    bannerText: bannerText,
    invoiceNo: sale.invoiceNo,
    dateTime: formatCairoTimestamp(sale.deviceTimeMs),
    cashierName: cashierName?.trim().isEmpty == true
        ? null
        : cashierName?.trim(),
    lines: receiptLines,
    subtotalPiastres: sale.subTotal,
    discountPiastres: sale.discount,
    vatPiastres: sale.tax > 0 ? sale.tax : null,
    vatLabel: sale.pricesIncludeVat ? 'يشمل ضريبة ق.م' : 'ضريبة ق.م',
    totalPiastres: sale.total,
    paidPiastres: sale.paidTotal,
    changePiastres: sale.changeDue,
    qrData: hasEtaQr
        ? trimmedEtaQrUrl
        : 'tashil://inv/${sale.invoiceNo}'
              '?id=${sale.id}&total=${sale.total}&vat=${sale.tax}',
    qrCaption: hasEtaQr
        ? 'الإيصال الإلكتروني (ETA)'
        : 'امسح للتحقق من الفاتورة',
    footer: footerParts.join('\n'),
  );
}

String _formatPaymentLine(SalePaymentSnapshot payment) {
  final ref = payment.reference?.trim() ?? '';
  final methodPart = ref.isEmpty
      ? payment.method.labelAr
      : '${payment.method.labelAr} ($ref)';
  return '$methodPart ${Money.amount(payment.amount)}';
}

/// Builds a 58mm thermal [ReceiptDocument] for an already-committed partial or
/// full sales return (`saleReturns/{id}`, `TAS2-34` AC #4).
ReceiptDocument buildSaleReturnReceiptDocument({
  required CommittedSaleReturn saleReturn,
  CompanyProfileView? company,
  String? cashierName,
  bool isCopy = false,
  String? etaStatus,
  String? etaUuid,
  String? etaQrUrl,
}) {
  final storeName = company?.tradeName.trim().isNotEmpty == true
      ? company!.tradeName.trim()
      : 'تسهيل ERP';

  final branchLineParts = <String>[
    if (company?.branchName != null && company!.branchName!.trim().isNotEmpty)
      company.branchName!.trim(),
    if (company?.branchPhone != null && company!.branchPhone!.trim().isNotEmpty)
      company.branchPhone!.trim(),
  ];

  final regLineParts = <String>[
    if (company?.taxRegistrationNo != null &&
        company!.taxRegistrationNo!.trim().isNotEmpty)
      'الرقم الضريبي ${company.taxRegistrationNo!.trim()}',
    if (company?.commercialRegisterNo != null &&
        company!.commercialRegisterNo!.trim().isNotEmpty)
      'س.ت ${company.commercialRegisterNo!.trim()}',
  ];

  final subtitleParts = <String>[
    if (branchLineParts.isNotEmpty) branchLineParts.join(' · '),
    if (regLineParts.isNotEmpty) regLineParts.join(' · '),
    'فاتورة أصلية: ${saleReturn.invoiceNo}',
    if (saleReturn.customerId != null &&
        saleReturn.customerId != kCashCustomerId)
      'العميل: ${saleReturn.customerName}',
  ];

  final isVoid = saleReturn.kind == SaleReturnKind.voidSale;
  final bannerText = isCopy
      ? (isVoid ? 'نسخة — إلغاء فاتورة' : 'نسخة — إيصال مرتجع')
      : (isVoid ? 'إلغاء فاتورة' : 'إيصال مرتجع');

  final receiptLines = <ReceiptLine>[
    for (final line in saleReturn.items)
      ReceiptLine(
        name: line.unitName.trim().isEmpty
            ? line.productName
            : '${line.productName} (${line.unitName})',
        quantityMilli: line.quantityMilli,
        unitPricePiastres: line.unitPrice,
        lineTotalPiastres: line.lineTotal,
      ),
  ];

  final refundLines = <String>[
    for (final r in saleReturn.refunds)
      if (r.reference?.trim().isNotEmpty == true)
        '${r.method.labelAr} (${r.reference!.trim()}) ${Money.amount(r.amount)}'
      else
        '${r.method.labelAr} ${Money.amount(r.amount)}',
  ];

  final etaAccepted = etaStatus == null || isPrintableEtaStatus(etaStatus);
  final trimmedEtaUuid = etaAccepted ? etaUuid?.trim() : null;
  final trimmedEtaQrUrl = etaAccepted ? etaQrUrl?.trim() : null;
  final hasEtaQr = trimmedEtaQrUrl != null && trimmedEtaQrUrl.isNotEmpty;

  final footerParts = <String>[
    if (refundLines.isNotEmpty) 'رد المبلغ: ${refundLines.join(' + ')}',
    'السبب: ${saleReturn.reason}',
    if (trimmedEtaUuid != null && trimmedEtaUuid.isNotEmpty)
      'ETA UUID: $trimmedEtaUuid',
    if (saleReturn.restock)
      'تم إرجاع الكميات للمخزون'
    else
      'بدون إرجاع للمخزون',
  ];

  return ReceiptDocument(
    storeName: storeName,
    storeSubtitle: subtitleParts.isEmpty ? null : subtitleParts.join('\n'),
    bannerText: bannerText,
    invoiceNo: saleReturn.returnNo,
    dateTime: formatCairoTimestamp(saleReturn.deviceTimeMs),
    cashierName: cashierName?.trim().isEmpty == true
        ? null
        : cashierName?.trim(),
    lines: receiptLines,
    subtotalPiastres: saleReturn.subTotal,
    vatPiastres: saleReturn.tax > 0 ? saleReturn.tax : null,
    vatLabel: saleReturn.pricesIncludeVat ? 'يشمل ضريبة ق.م' : 'ضريبة ق.م',
    totalPiastres: saleReturn.total,
    paidPiastres: saleReturn.total,
    changePiastres: 0,
    qrData: hasEtaQr
        ? trimmedEtaQrUrl
        : 'tashil://ret/${saleReturn.returnNo}'
              '?sale=${saleReturn.invoiceNo}&total=${saleReturn.total}',
    qrCaption: hasEtaQr ? 'مرتجع إلكتروني (ETA)' : 'إيصال مرتجع مبيعات',
    footer: footerParts.join('\n'),
  );
}
