import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

/// Builds a 58mm thermal [ReceiptDocument] from an already-committed
/// [CommittedSale] (`AGENTS.md` Rule #10: Commit, then print; `TAS2-23`,
/// `TAS2-24`).
///
/// Uses only the immutable snapshots persisted on [sale] so later catalog or
/// price changes never alter reprinted receipts (`AGENTS.md` Rule #11).
ReceiptDocument buildSaleReceiptDocument({
  required CommittedSale sale,
  CompanyProfileView? company,
  String? cashierName,
  bool isCopy = false,
}) {
  final storeName = company?.tradeName.trim().isNotEmpty == true
      ? company!.tradeName.trim()
      : 'تسهيل ERP';

  final subtitleParts = <String>[
    if (isCopy) '*** نسخة إيصال ***',
    if (company?.branchName != null && company!.branchName!.trim().isNotEmpty)
      company.branchName!.trim(),
    if (company?.taxRegistrationNo != null &&
        company!.taxRegistrationNo!.trim().isNotEmpty)
      'الرقم الضريبي ${company.taxRegistrationNo!.trim()}',
    if (sale.customerId != null && sale.customerId != kCashCustomerId)
      'العميل: ${sale.customerName}',
  ];

  final receiptLines = <ReceiptLine>[
    for (final line in sale.items)
      ReceiptLine(
        name: line.unitName.trim().isEmpty
            ? line.productName
            : '${line.productName} (${line.unitName})',
        quantityMilli: line.quantityMilli,
        unitPricePiastres: line.unitPrice,
        lineTotalPiastres: line.lineTotal,
      ),
  ];

  final paymentLines = <String>[
    for (final p in sale.payments) _formatPaymentLine(p),
  ];

  final footerParts = <String>[
    if (paymentLines.isNotEmpty) 'الدفع: ${paymentLines.join(' + ')}',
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
    invoiceNo: sale.invoiceNo,
    dateTime: formatCairoTimestamp(sale.deviceTimeMs),
    cashierName: cashierName?.trim().isEmpty == true
        ? null
        : cashierName?.trim(),
    lines: receiptLines,
    subtotalPiastres: sale.subTotal,
    discountPiastres: sale.discount,
    vatPiastres: sale.tax > 0 ? sale.tax : null,
    totalPiastres: sale.total,
    paidPiastres: sale.paidTotal,
    changePiastres: sale.changeDue,
    qrData:
        'tashil://inv/${sale.invoiceNo}'
        '?id=${sale.id}&total=${sale.total}&vat=${sale.tax}',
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
