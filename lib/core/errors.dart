/// Thrown when an operation would take a product's stock below zero.
///
/// Quantities are integer thousandths of the base unit (`*Milli`,
/// `core-schema §1.1`).
class InsufficientStockException implements Exception {
  const new(this.productName, this.availableMilli, this.requestedMilli);

  final String productName;
  final int availableMilli;
  final int requestedMilli;

  @override
  String toString() =>
      'الرصيد غير كافٍ لـ "$productName": '
      'المتاح $availableMilli، المطلوب $requestedMilli';
}

class InvalidOperationException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => message;
}
