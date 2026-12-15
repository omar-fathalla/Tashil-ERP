/// Thrown when an operation would take a product's stock below zero.
///
/// Quantities are integer thousandths of the base unit (`*Milli`,
/// `core-schema §1.1`).
class InsufficientStockException implements Exception {
  const new(this.productName, this.availableMilli, this.requestedMilli);

  final String productName;
  final int availableMilli;
  final int requestedMilli;

  static String _formatMilli(int milli) {
    final negative = milli < 0;
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final frac = abs % 1000;
    final prefix = negative ? '-' : '';
    if (frac == 0) return '$prefix$whole';
    final fracStr = frac
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '$prefix$whole.$fracStr';
  }

  @override
  String toString() =>
      'الرصيد غير كافٍ لـ "$productName": '
      'المتاح ${_formatMilli(availableMilli)}، '
      'المطلوب ${_formatMilli(requestedMilli)}';
}

class InvalidOperationException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => message;
}
