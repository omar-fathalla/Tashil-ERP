import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/receipt_preview.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/playground/sections/common.dart';

/// Project-specific composites built only from M3 parts + tokens.
class TashilSection extends StatefulWidget {
  const new({super.key});

  /// Line total in integer piastres using core-schema §1.4 half-away-from-zero
  /// rounding (never truncating division).
  @visibleForTesting
  static int demoLineTotal(int unitPricePiastres, int quantityMilli) =>
      roundMulDiv(unitPricePiastres, quantityMilli, 1000);

  @override
  State<TashilSection> createState() => _TashilSectionState();
}

class _TashilSectionState extends State<TashilSection> {
  final _cart = <String, (int, int)>{
    'سكر أبيض 1 كجم': (4550, 2000),
    'شاي ليبتون 100 فتلة': (6500, 1000),
    'جبنة دومتي 500 جم': (3875, 3000),
  };
  String _entry = '';
  int _fieldPiastres = 1250;

  int get _total => _cart.values.fold(
    0,
    (s, v) => s + TashilSection.demoLineTotal(v.$1, v.$2),
  );

  void _onKey(KeypadKey k) => setState(() {
    switch (k) {
      case BackspaceKey():
        if (_entry.isNotEmpty) {
          _entry = _entry.substring(0, _entry.length - 1);
        }
      case DigitKey(:final value):
        if (value == '.' && _entry.contains('.')) return;
        if (_entry.contains('.') && _entry.split('.').last.length >= 2) return;
        _entry += value;
    }
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SectionList([
      SpecSection(
        title: 'ProductTile',
        spec: 'components/lists',
        rule: 'صف الصنف في البحث والقوائم: صورة/حرف، اسم، سعر، رصيد، إضافة.',
        children: [
          Card.outlined(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ProductTile(
                  name: 'سكر أبيض 1 كجم',
                  pricePiastres: 4550,
                  stockMilli: 34000,
                  minStockMilli: 10000,
                  unit: 'قطعة',
                  onTap: () {},
                  onAdd: () {},
                ),
                const Divider(
                  indent: TashilDividerInset.afterThumbnail,
                  endIndent: TashilDividerInset.both,
                ),
                ProductTile(
                  name: 'زيت عباد الشمس 800 مل',
                  pricePiastres: 8500,
                  stockMilli: 4000,
                  minStockMilli: 6000,
                  unit: 'قطعة',
                  onAdd: () {},
                ),
                const Divider(
                  indent: TashilDividerInset.afterThumbnail,
                  endIndent: TashilDividerInset.both,
                ),
                ProductTile(
                  name: 'لحمة مفرومة',
                  pricePiastres: 42000,
                  stockMilli: 0,
                  minStockMilli: 2000,
                  unit: 'كجم',
                  onAdd: () {},
                ),
              ],
            ),
          ),
        ],
      ),
      const SpecSection(
        title: 'StockBadge · SyncStatusLabel',
        spec: 'styles/color/roles',
        rule:
            'أخضر = متوفر، برتقالي = تحت الحد الأدنى، أحمر = نفد. '
            'دي حالات للعرض بس، مش شرايح: الشريحة في M3 لازم تتداس.',
        children: [
          Demo([
            StockBadge(
              quantityMilli: 50000,
              minStockMilli: 10000,
              unit: 'قطعة',
            ),
            StockBadge(quantityMilli: 3000, minStockMilli: 10000, unit: 'قطعة'),
            StockBadge(quantityMilli: 0, minStockMilli: 10000, unit: 'قطعة'),
            StockBadge(quantityMilli: 1250, minStockMilli: 2000, unit: 'كجم'),
          ]),
          SizedBox(height: TashilSpacing.md),
          Demo([
            SyncStatusLabel(SyncState.synced),
            SyncStatusLabel(SyncState.pending),
            SyncStatusLabel(SyncState.failed),
          ]),
        ],
      ),
      SpecSection(
        title: 'MoneyField',
        spec: 'components/text-fields',
        rule:
            'حقل إدخال مبلغ بالقرش (integer piastres): يقبل خانتين عشريتين '
            'بحد أقصى، بدون تحويل لـ double، ويعرض القيمة بـ Money.amount.',
        children: [
          MoneyField(
            label: 'سعر البيع',
            initialPiastres: _fieldPiastres,
            clearable: true,
            supportingText: 'القيمة المخزنة: $_fieldPiastres قرش',
            onChanged: (p) => setState(() => _fieldPiastres = p),
          ),
          const SizedBox(height: TashilSpacing.sm),
          Row(
            children: [
              Text('المعروض: ', style: text.bodyMedium),
              MoneyText(_fieldPiastres, style: text.titleMedium),
            ],
          ),
        ],
      ),
      SpecSection(
        title: 'CartLine + CheckoutBar',
        spec: 'components/lists',
        rule: 'اسحب السطر للحذف. زرار الدفع 56dp وأكبر حاجة في الشاشة.',
        children: [
          Card.outlined(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (_cart.isEmpty)
                  const EmptyState(
                    icon: Icons.shopping_cart_outlined,
                    title: 'السلة فاضية',
                    message: 'امسح باركود أو ابحث عن صنف',
                  ),
                for (final (i, e) in _cart.entries.indexed) ...[
                  if (i > 0)
                    const Divider(
                      indent: TashilDividerInset.both,
                      endIndent: TashilDividerInset.both,
                    ),
                  CartLine(
                    name: e.key,
                    unitPricePiastres: e.value.$1,
                    quantityMilli: e.value.$2,
                    lineTotalPiastres: TashilSection.demoLineTotal(
                      e.value.$1,
                      e.value.$2,
                    ),
                    onQuantityChanged: (q) =>
                        setState(() => _cart[e.key] = (e.value.$1, q)),
                    onRemove: () => setState(() => _cart.remove(e.key)),
                  ),
                ],
                // Full width: the total is a different section.
                const Divider(),
                CheckoutBar(
                  totalPiastres: _total,
                  itemCount: _cart.length,
                  onPay: _cart.isEmpty ? null : () {},
                ),
              ],
            ),
          ),
        ],
      ),
      SpecSection(
        title: 'NumericKeypad',
        spec: 'components/buttons',
        rule:
            'لإدخال المبلغ المدفوع والكميات. الترتيب 7-8-9 فوق دايماً '
            'حتى في RTL، زي أي آلة حاسبة.',
        children: [
          Container(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(TashilRadius.large),
            ),
            child: Row(
              children: [
                Text('المدفوع', style: text.titleMedium),
                const Spacer(),
                Text(
                  '${_entry.isEmpty ? '0' : _entry} ${Money.currency}',
                  style: text.headlineMedium,
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
          ),
          const SizedBox(height: TashilSpacing.sm),
          NumericKeypad(onKey: _onKey),
        ],
      ),
      const SpecSection(
        title: 'ReceiptPreview، 58mm',
        spec: 'styles/typography',
        rule:
            'معاينة الإيصال بعرض الطابعة الحقيقي (384 نقطة)، أبيض وأسود '
            'دايماً. نفس الويدجت هيتحول Bitmap للطباعة.',
        children: [
          Center(
            child: ReceiptPreview(
              storeName: 'سوبر ماركت تسهيل',
              invoiceNo: 'SUNMI01-20261125-0042',
              dateTime: '2026-11-25  14:32',
              lines: [
                ReceiptLine(
                  name: 'سكر أبيض 1 كجم',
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
                  name: 'جبنة دومتي 500 جم',
                  quantityMilli: 3000,
                  unitPricePiastres: 3875,
                  lineTotalPiastres: 11625,
                ),
              ],
              subtotalPiastres: 27225,
              discountPiastres: 500,
              totalPiastres: 26725,
            ),
          ),
        ],
      ),
      SpecSection(
        title: 'EmptyState',
        spec: 'foundations',
        children: [
          Card.outlined(
            child: EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'مفيش أصناف لسه',
              message: 'ابدأ بإضافة أول صنف أو استورد من Excel',
              action: FilledButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.add),
                label: const Text('صنف جديد'),
              ),
            ),
          ),
        ],
      ),
    ]);
  }
}
