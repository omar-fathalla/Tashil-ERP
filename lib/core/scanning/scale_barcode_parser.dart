import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Meaning of the variable numeric field inside an EAN-13 scale barcode
/// (`core-schema §3.5`, `docs/plan/steps/07-products.md` Task 4).
enum ScaleValueType {
  /// Encodes weight in integer `*Milli` (e.g. `1500` = `1.500 kg`).
  weight,

  /// Encodes total line price in integer piastres (e.g. `1500` = `15.00 EGP`).
  price,
}

/// Company-level scale barcode layout matching
/// `companies/{cid}/modules/products.settings.scaleBarcode` (`core-schema §3.5`).
///
/// Default layout (`prefixes: ["20", "21"]`, `itemDigits: 5`,
/// `valueType: weight`, `valueDigits: 5`, `valueDecimals: 3`) parses
/// `2012345015008` -> item `12345`, `1.500 kg` (`weightMilli = 1500`,
/// `lookupBarcode = "2012345"`).
@immutable
class ScaleBarcodeConfig {
  const new({
    this.prefixes = const <String>['20', '21'],
    this.itemDigits = 5,
    this.valueType = ScaleValueType.weight,
    this.valueDigits = 5,
    this.valueDecimals = 3,
    this.validateCheckDigit = false,
  });

  factory fromJson(Map<Object?, Object?> json) {
    final rawPrefixes = json['prefixes'];
    final prefixes = rawPrefixes is List
        ? rawPrefixes
              .whereType<String>()
              .map((p) => p.trim())
              .where((p) => p.isNotEmpty)
              .toList(growable: false)
        : const <String>['20', '21'];
    final itemDigits = json['itemDigits'] is int
        ? json['itemDigits']! as int
        : 5;
    final valueType = json['valueType'] == 'price'
        ? ScaleValueType.price
        : ScaleValueType.weight;
    final valueDigits = json['valueDigits'] is int
        ? json['valueDigits']! as int
        : 5;
    final valueDecimals = json['valueDecimals'] is int
        ? json['valueDecimals']! as int
        : (valueType == ScaleValueType.price ? 2 : 3);
    final validateCheckDigit = json['validateCheckDigit'] == true;

    return ScaleBarcodeConfig(
      prefixes: prefixes.isEmpty ? const <String>['20', '21'] : prefixes,
      itemDigits: itemDigits,
      valueType: valueType,
      valueDigits: valueDigits,
      valueDecimals: valueDecimals,
      validateCheckDigit: validateCheckDigit,
    );
  }

  static const ScaleBarcodeConfig defaultConfig = ScaleBarcodeConfig();

  final List<String> prefixes;
  final int itemDigits;
  final ScaleValueType valueType;
  final int valueDigits;
  final int valueDecimals;

  /// Optional strict EAN-13 mod-10 check-digit verification. Defaults to
  /// `false` so shop scales with custom check digits remain supported.
  final bool validateCheckDigit;

  Map<String, Object?> toJson() => <String, Object?>{
    'prefixes': prefixes,
    'itemDigits': itemDigits,
    'valueType': valueType.name,
    'valueDigits': valueDigits,
    'valueDecimals': valueDecimals,
    'validateCheckDigit': validateCheckDigit,
  };
}

/// Parsed result of an EAN-13 scale barcode (`core-schema §3.5`).
///
/// All numeric fields are strictly integer (`weightMilli` in thousandths of
/// unit, `pricePiastres` in piastres — ZERO `double`).
@immutable
class ParsedScaleBarcode {
  const new({
    required this.rawBarcode,
    required this.prefix,
    required this.itemCode,
    required this.lookupBarcode,
    required this.valueType,
    this.weightMilli,
    this.pricePiastres,
  });

  final String rawBarcode;
  final String prefix;

  /// Extracted item number (e.g. `"12345"` from `"2012345015008"`).
  final String itemCode;

  /// Key stored in `productBarcodes/{prefix+item}` (e.g. `"2012345"`).
  final String lookupBarcode;
  final ScaleValueType valueType;

  /// Parsed weight in integer thousandths (`*Milli`, e.g. `1500` = `1.500 kg`),
  /// non-null when [valueType] is [ScaleValueType.weight].
  final int? weightMilli;

  /// Parsed price in integer piastres (e.g. `1500` = `15.00 EGP`), non-null
  /// when [valueType] is [ScaleValueType.price].
  final int? pricePiastres;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParsedScaleBarcode &&
          rawBarcode == other.rawBarcode &&
          prefix == other.prefix &&
          itemCode == other.itemCode &&
          lookupBarcode == other.lookupBarcode &&
          valueType == other.valueType &&
          weightMilli == other.weightMilli &&
          pricePiastres == other.pricePiastres;

  @override
  int get hashCode => Object.hash(
    rawBarcode,
    prefix,
    itemCode,
    lookupBarcode,
    valueType,
    weightMilli,
    pricePiastres,
  );
}

final RegExp _ean13Digits = RegExp(r'^[0-9]{13}$');

/// Verifies standard EAN-13 modulo-10 check digit.
bool isValidEan13CheckDigit(String code) {
  if (!_ean13Digits.hasMatch(code)) return false;
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final digit = code.codeUnitAt(i) - 0x30;
    sum += i.isEven ? digit : digit * 3;
  }
  final expected = (10 - (sum % 10)) % 10;
  return (code.codeUnitAt(12) - 0x30) == expected;
}

/// Parses an EAN-13 scale barcode according to [config] (`core-schema §3.5`).
///
/// Returns `null` if [rawBarcode] is not a 13-digit numeric barcode matching
/// one of [ScaleBarcodeConfig.prefixes] (or fails layout/check-digit checks).
ParsedScaleBarcode? parseScaleBarcode(
  String rawBarcode, {
  ScaleBarcodeConfig config = ScaleBarcodeConfig.defaultConfig,
}) {
  final code = normalizeBarcodeInput(rawBarcode);
  if (!_ean13Digits.hasMatch(code)) return null;
  if (config.validateCheckDigit && !isValidEan13CheckDigit(code)) return null;
  if (config.itemDigits <= 0 || config.valueDigits <= 0) return null;

  String? matchedPrefix;
  for (final prefix in config.prefixes) {
    if (prefix.isNotEmpty && code.startsWith(prefix)) {
      matchedPrefix = prefix;
      break;
    }
  }
  if (matchedPrefix == null) return null;

  final itemStart = matchedPrefix.length;
  final itemEnd = itemStart + config.itemDigits;
  final valueStart = itemEnd;
  final valueEnd = valueStart + config.valueDigits;
  // Last digit (index 12) is the EAN-13 check digit.
  if (valueEnd > 12) return null;

  final itemCode = code.substring(itemStart, itemEnd);
  final valueDigitsStr = code.substring(valueStart, valueEnd);
  final rawValue = int.tryParse(valueDigitsStr);
  if (rawValue == null) return null;

  final lookupBarcode = '$matchedPrefix$itemCode';

  if (config.valueType == ScaleValueType.weight) {
    if (config.valueDecimals < 0 || config.valueDecimals > 3) return null;
    final multiplier = _pow10(3 - config.valueDecimals);
    return ParsedScaleBarcode(
      rawBarcode: code,
      prefix: matchedPrefix,
      itemCode: itemCode,
      lookupBarcode: lookupBarcode,
      valueType: ScaleValueType.weight,
      weightMilli: rawValue * multiplier,
    );
  }

  // Price-encoded scale barcode -> integer piastres (2 decimal places).
  if (config.valueDecimals < 0 || config.valueDecimals > 2) return null;
  final multiplier = _pow10(2 - config.valueDecimals);
  return ParsedScaleBarcode(
    rawBarcode: code,
    prefix: matchedPrefix,
    itemCode: itemCode,
    lookupBarcode: lookupBarcode,
    valueType: ScaleValueType.price,
    pricePiastres: rawValue * multiplier,
  );
}

int _pow10(int exp) {
  var result = 1;
  for (var i = 0; i < exp; i++) {
    result *= 10;
  }
  return result;
}
