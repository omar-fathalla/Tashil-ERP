import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/money/money_math.dart';

/// Structured payload for a printable 58mm thermal receipt (`384 px`).
///
/// Reuses [ReceiptLine] and builds a [ReceiptPreview] so on-screen previews and
/// thermal bitmaps stay pixel-identical.
class ReceiptDocument {
  const new({
    required this.storeName,
    required this.invoiceNo,
    required this.dateTime,
    required this.lines,
    required this.subtotalPiastres,
    required this.totalPiastres,
    this.discountPiastres = 0,
    this.vatPiastres,
    this.vatLabel = 'يشمل ضريبة ق.م',
    this.paidPiastres,
    this.changePiastres,
    this.bannerText,
    this.storeSubtitle,
    this.cashierName,
    this.qrData,
    this.qrCaption = 'امسح للتحقق من الفاتورة',
    this.footer = 'شكراً لزيارتكم — الأسعار شاملة ضريبة القيمة المضافة',
    this.showLogo = true,
  });

  /// Builds a concise 3-item Arabic receipt for quick smoke checks.
  factory shortSample() {
    const lines = [
      ReceiptLine(
        name: 'سُكَّر أبيض ناعم 1 كجم — عرض خاص',
        quantityMilli: 2000,
        unitPricePiastres: 4550,
        lineTotalPiastres: 9100,
      ),
      ReceiptLine(
        name: 'شاي ليبتون 100 فتلة',
        quantityMilli: 1000,
        unitPricePiastres: 6500,
        lineTotalPiastres: 6500,
      ),
      ReceiptLine(
        name: 'جُبْنَة دومتي أبيض 500 جم (كيلو/عبوة)',
        quantityMilli: 1500,
        unitPricePiastres: 3875,
        lineTotalPiastres: 5813,
      ),
    ];
    return const ReceiptDocument(
      storeName: 'سوبر ماركت تسهيل',
      storeSubtitle: 'فرع مدينة نصر · السجل التجاري 123456',
      invoiceNo: 'SUNMI01-20261215-0042',
      dateTime: '2026-12-15  14:32',
      cashierName: 'سارة محمود',
      lines: lines,
      subtotalPiastres: 21413,
      discountPiastres: 500,
      vatPiastres: 2568,
      totalPiastres: 20913,
      paidPiastres: 25000,
      changePiastres: 4087,
      qrData: 'tashil://inv/SUNMI01-20261215-0042?total=20913',
    );
  }

  /// Builds a multi-line Arabic receipt (default 15 items) with tashkeel,
  /// long wrapping item names, mixed Arabic/Latin SKUs, and a verification QR.
  factory longSample({int itemCount = 15}) {
    const catalog = [
      ('أرز مصري فاخر المطبخ 5 كجم — إنتاج جديد', 1000, 16500),
      ('زيت عباد الشمس كريستال 2.2 لتر عبوة التوفير', 2000, 18950),
      ('مكرونة إيطاليانو بيني ريجاتي 400 جم', 3000, 2150),
      ('جبنة رومي قديم وزن طازج (كجم)', 1250, 28000),
      ('نسكافيه جولد برطمان زجاج 200 جم مستورد', 1000, 32500),
      ('لبن جهينة كامل الدسم 1 لتر — عرض العائلة', 4000, 4400),
      ('بسكويت أوريو شوكولاتة علبة 12 باكو SKU-OR12', 1000, 8200),
      ('مياه معدنية نستله بيور لايف كرتونة 20 زجاجة', 2000, 9500),
      ('مناديل فاين كلاسيك سحب 550 منديل ثلاثي الطبقات', 2000, 4650),
      ('تونة صن شاين قطع في زيت نباتي 185 جم سهلة الفتح', 3000, 6200),
      ('سمن بلدي نقي برطمان 700 جم — إنتاج مزارع الدلتا', 1000, 24500),
      ('عسل نحل طبيعي امتنان زهرة البرسيم 450 جم', 1000, 14800),
      ('صلصة طماطم هاينز برطمان زجاج 360 جم × 2', 2000, 3900),
      ('دقيق الضحى الفاخر لجميع المخبوزات 1 كجم', 3000, 3450),
      ('مسحوق غسيل أوتوماتيك أريال 2.5 كجم باللافندر', 1000, 21500),
    ];

    final generatedLines = <ReceiptLine>[];
    var subtotal = 0;
    for (var i = 0; i < itemCount; i++) {
      final (name, qtyMilli, unitPrice) = catalog[i % catalog.length];
      final suffix = i >= catalog.length ? ' #${i + 1}' : '';
      final lineTotal = roundMulDiv(unitPrice, qtyMilli, 1000);
      subtotal += lineTotal;
      generatedLines.add(
        ReceiptLine(
          name: '$name$suffix',
          quantityMilli: qtyMilli,
          unitPricePiastres: unitPrice,
          lineTotalPiastres: lineTotal,
        ),
      );
    }

    const discount = 1500;
    final total = subtotal - discount;
    // 14% VAT-inclusive share per Egyptian retail pricing: total * 14 / 114
    final vatShare = roundMulDiv(total, 14, 114);
    final paid = ((total + 4999) ~/ 5000) * 5000;

    return ReceiptDocument(
      storeName: 'سوبر ماركت تسهيل',
      storeSubtitle: 'فرع المعادي · البطاقة الضريبية 456-789-123',
      invoiceNo: 'SUNMI01-20261215-0108',
      dateTime: '2026-12-15  18:45',
      cashierName: 'أحمد علي',
      lines: generatedLines,
      subtotalPiastres: subtotal,
      discountPiastres: discount,
      vatPiastres: vatShare,
      totalPiastres: total,
      paidPiastres: paid,
      changePiastres: paid - total,
      qrData: 'tashil://inv/SUNMI01-20261215-0108?total=$total&vat=$vatShare',
    );
  }

  final String storeName;
  final String? storeSubtitle;
  final String invoiceNo;
  final String dateTime;
  final String? cashierName;
  final List<ReceiptLine> lines;
  final int subtotalPiastres;
  final int discountPiastres;
  final int? vatPiastres;
  final String vatLabel;
  final int totalPiastres;
  final int? paidPiastres;
  final int? changePiastres;
  final String? bannerText;
  final String? qrData;
  final String qrCaption;
  final String footer;
  final bool showLogo;

  /// Builds the exact [ReceiptPreview] widget rendered at 384 px width.
  Widget toWidget({Widget? logo}) => ReceiptPreview(
    storeName: storeName,
    storeSubtitle: storeSubtitle,
    invoiceNo: invoiceNo,
    dateTime: dateTime,
    cashierName: cashierName,
    lines: lines,
    subtotalPiastres: subtotalPiastres,
    discountPiastres: discountPiastres,
    vatPiastres: vatPiastres,
    vatLabel: vatLabel,
    totalPiastres: totalPiastres,
    paidPiastres: paidPiastres,
    changePiastres: changePiastres,
    bannerText: bannerText,
    qrData: qrData,
    qrCaption: qrCaption,
    footer: footer,
    showLogo: showLogo,
    logo: logo,
  );
}
