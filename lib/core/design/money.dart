/// Display and parsing helpers for money stored as integer piastres
/// (1 EGP = 100) and quantities stored as integer thousandths (`quantityMilli`).
///
/// Rule: amounts are shown with Western digits and two decimals, followed by
/// the currency label, e.g. `1,250.50 ج.م`. Never format or parse through
/// `double`.
abstract final class Money {
  static const currency = 'ج.م';

  /// `125050` -> `1,250.50`
  static String amount(int piastres) {
    final negative = piastres < 0;
    final abs = piastres.abs();
    final pounds = abs ~/ 100;
    final cents = (abs % 100).toString().padLeft(2, '0');
    final grouped = pounds.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '${negative ? '-' : ''}$grouped.$cents';
  }

  /// `125050` -> `1,250.50 ج.م`
  static String format(int piastres) => '${amount(piastres)} $currency';

  /// Parses a non-negative EGP decimal string (at most 2 decimal places) into
  /// integer piastres using integer math only (never `double`).
  ///
  /// Examples: `'12.5'` -> `1250`, `'1,250.05'` -> `125005`, `''` -> `0`.
  /// Returns `null` if the string is invalid, negative, has > 2 decimals, or
  /// exceeds 12 whole-pound digits.
  static int? parsePiastres(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return 0;
    final match = RegExp(r'^(\d{0,12})(?:\.(\d{0,2}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final wholeStr = match.group(1)!;
    final fracStr = match.group(2) ?? '';
    if (wholeStr.isEmpty && fracStr.isEmpty) return null;
    final whole = wholeStr.isEmpty ? 0 : int.tryParse(wholeStr);
    if (whole == null) return null;
    final frac = fracStr.isEmpty ? 0 : int.parse(fracStr.padRight(2, '0'));
    return whole * 100 + frac;
  }

  /// Formats a quantity stored as integer thousandths (`quantityMilli`) using
  /// integer math only and dropping trailing fractional zeros.
  ///
  /// Examples: `2000` -> `'2'`, `1500` -> `'1.5'`, `1250` -> `'1.25'`,
  /// `5` -> `'0.005'`, `-1500` -> `'-1.5'`.
  static String qty(int quantityMilli) {
    final negative = quantityMilli < 0;
    final abs = quantityMilli.abs();
    final whole = abs ~/ 1000;
    final frac = abs % 1000;
    final sign = negative ? '-' : '';
    if (frac == 0) return '$sign$whole';
    final fracStr = frac
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '$sign$whole.$fracStr';
  }
}
