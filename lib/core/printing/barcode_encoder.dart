import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// 1D barcode symbology rendered on 58mm thermal labels (`TAS2-13`).
enum PrintableBarcodeSymbology { ean13, code128B }

/// Encoded monochrome bar pattern (`true` = black module, `false` = white
/// space) ready for crisp integer-pixel rasterization on 58mm thermal printers.
@immutable
class EncodedBarcode {
  const new({
    required this.symbology,
    required this.data,
    required this.modules,
  });

  final PrintableBarcodeSymbology symbology;
  final String data;
  final List<bool> modules;
}

/// Default GS1 restricted-distribution in-store prefix for internal barcodes
/// (`29...`). Intentionally avoids `20`/`21` scale barcode prefixes
/// (`core-schema §3.5`) and `622` Egyptian manufacturer barcodes.
const String kInternalBarcodePrefix = '29';

/// Computes the standard GS1 mod-10 EAN-13 check digit for a 12-digit payload.
int computeEan13CheckDigit(String twelveDigits) {
  if (twelveDigits.length != 12 ||
      !RegExp(r'^\d{12}$').hasMatch(twelveDigits)) {
    throw ArgumentError.value(
      twelveDigits,
      'twelveDigits',
      'Must contain exactly 12 ASCII digits.',
    );
  }
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final digit = twelveDigits.codeUnitAt(i) - 0x30;
    sum += i.isEven ? digit : digit * 3;
  }
  return (10 - (sum % 10)) % 10;
}

/// Generates a valid 13-digit in-store EAN-13 barcode (`29` + 10 random digits
/// + mod-10 check digit) for products without a manufacturer barcode
/// (`TAS2-13` AC #1).
String generateInternalEan13({
  String prefix = kInternalBarcodePrefix,
  Random? random,
}) {
  if (prefix.length != 2 || !RegExp(r'^\d{2}$').hasMatch(prefix)) {
    throw ArgumentError.value(
      prefix,
      'prefix',
      'Prefix must be exactly 2 ASCII digits.',
    );
  }
  final rng = random ?? Random.secure();
  final buffer = StringBuffer(prefix);
  for (var i = 0; i < 10; i++) {
    buffer.write(rng.nextInt(10));
  }
  final body = buffer.toString();
  final check = computeEan13CheckDigit(body);
  return '$body$check';
}

/// Encodes [rawCode] as EAN-13 (when 13 ASCII digits with a valid mod-10 check
/// digit) or Code128B (for any non-empty printable ASCII string `0x20..0x7E`).
///
/// Returns `null` if [rawCode] is empty or contains non-ASCII characters that
/// cannot be encoded in Code128B.
EncodedBarcode? encodeBarcodeModules(String rawCode) {
  final normalized = normalizeBarcodeInput(rawCode);
  if (normalized.isEmpty) return null;

  if (normalized.length == 13 && RegExp(r'^\d{13}$').hasMatch(normalized)) {
    final expectedCheck = computeEan13CheckDigit(normalized.substring(0, 12));
    final actualCheck = normalized.codeUnitAt(12) - 0x30;
    if (expectedCheck == actualCheck) {
      return EncodedBarcode(
        symbology: PrintableBarcodeSymbology.ean13,
        data: normalized,
        modules: encodeEan13Modules(normalized),
      );
    }
  }

  for (var i = 0; i < normalized.length; i++) {
    final unit = normalized.codeUnitAt(i);
    if (unit < 0x20 || unit > 0x7E) return null;
  }

  return EncodedBarcode(
    symbology: PrintableBarcodeSymbology.code128B,
    data: normalized,
    modules: encodeCode128BModules(normalized),
  );
}

// ---------------------------------------------------------------------------
// ISO/IEC 15420 EAN-13 encoding tables
// ---------------------------------------------------------------------------

const List<String> _ean13LeftParity = <String>[
  'LLLLLL', // 0
  'LLGLGG', // 1
  'LLGGLG', // 2
  'LLGGGL', // 3
  'LGLLGG', // 4
  'LGGLLG', // 5
  'LGGGLL', // 6
  'LGLGLG', // 7
  'LGLGGL', // 8
  'LGGLGL', // 9
];

const List<String> _ean13LCodes = <String>[
  '0001101', // 0
  '0011001', // 1
  '0010011', // 2
  '0111101', // 3
  '0100011', // 4
  '0110001', // 5
  '0101111', // 6
  '0111011', // 7
  '0110111', // 8
  '0001011', // 9
];

const List<String> _ean13GCodes = <String>[
  '0100111', // 0
  '0110011', // 1
  '0011011', // 2
  '0100001', // 3
  '0011101', // 4
  '0111001', // 5
  '0000101', // 6
  '0010001', // 7
  '0001001', // 8
  '0010111', // 9
];

const List<String> _ean13RCodes = <String>[
  '1110010', // 0
  '1100110', // 1
  '1101100', // 2
  '1000010', // 3
  '1011100', // 4
  '1001110', // 5
  '1010000', // 6
  '1000100', // 7
  '1001000', // 8
  '1110100', // 9
];

/// Encodes a valid 13-digit EAN-13 string into its exact 95-module bit pattern.
List<bool> encodeEan13Modules(String code13) {
  if (code13.length != 13 || !RegExp(r'^\d{13}$').hasMatch(code13)) {
    throw ArgumentError.value(
      code13,
      'code13',
      'Must contain exactly 13 ASCII digits.',
    );
  }
  final expectedCheck = computeEan13CheckDigit(code13.substring(0, 12));
  if (code13.codeUnitAt(12) - 0x30 != expectedCheck) {
    throw ArgumentError.value(code13, 'code13', 'Invalid EAN-13 check digit.');
  }

  final modules = <bool>[];
  void appendBits(String bits) {
    for (var i = 0; i < bits.length; i++) {
      modules.add(bits.codeUnitAt(i) == 0x31);
    }
  }

  // Start guard (3 modules).
  appendBits('101');

  // Left 6 digits (digits 1..6) using parity selected by digit 0.
  final firstDigit = code13.codeUnitAt(0) - 0x30;
  final parity = _ean13LeftParity[firstDigit];
  for (var i = 0; i < 6; i++) {
    final d = code13.codeUnitAt(i + 1) - 0x30;
    appendBits(parity[i] == 'L' ? _ean13LCodes[d] : _ean13GCodes[d]);
  }

  // Center guard (5 modules).
  appendBits('01010');

  // Right 6 digits (digits 7..12) always use R-codes.
  for (var i = 7; i < 13; i++) {
    final d = code13.codeUnitAt(i) - 0x30;
    appendBits(_ean13RCodes[d]);
  }

  // End guard (3 modules).
  appendBits('101');

  return List<bool>.unmodifiable(modules);
}

// ---------------------------------------------------------------------------
// ISO/IEC 15417 Code128B encoding table (bar/space run-length widths)
// ---------------------------------------------------------------------------

const List<String> _code128Patterns = <String>[
  '212222', '222122', '222221', '121223', '121322', // 0..4
  '131222', '122213', '122312', '132212', '221213', // 5..9
  '221312', '231212', '112232', '122132', '122231', // 10..14
  '113222', '123122', '123221', '223211', '221132', // 15..19
  '221231', '213212', '223112', '312131', '311222', // 20..24
  '321122', '321221', '312212', '322112', '322211', // 25..29
  '212123', '212321', '232121', '111323', '131123', // 30..34
  '131321', '112313', '132113', '132311', '211313', // 35..39
  '231113', '231311', '112133', '112331', '132131', // 40..44
  '113123', '113321', '133121', '313121', '211331', // 45..49
  '231131', '213113', '213311', '213131', '311123', // 50..54
  '311321', '331121', '312113', '312311', '332111', // 55..59
  '314111', '221411', '431111', '111224', '111422', // 60..64
  '121124', '121421', '141122', '141221', '112214', // 65..69
  '112412', '122114', '122411', '142112', '142211', // 70..74
  '241211', '221114', '413111', '241112', '134111', // 75..79
  '111242', '121142', '121241', '114212', '124112', // 80..84
  '124211', '411212', '421112', '421211', '212141', // 85..89
  '214121', '412121', '111143', '111341', '131141', // 90..94
  '114113', '114311', '411113', '411311', '113141', // 95..99
  '114131', '311141', '411131', '211412', '211214', // 100..104 (104=Start B)
  '211232', '2331112', // 105=Start C, 106=Stop (13 modules)
];

/// Encodes a non-empty printable ASCII string (`0x20..0x7E`) into ISO/IEC 15417
/// Code128B modules (Start B + data + weighted mod-103 checksum + Stop).
List<bool> encodeCode128BModules(String data) {
  if (data.isEmpty) {
    throw ArgumentError.value(data, 'data', 'Code128 data must not be empty.');
  }

  const startCodeB = 104;
  const stopCode = 106;

  final codes = <int>[startCodeB];
  var checksum = startCodeB;

  for (var i = 0; i < data.length; i++) {
    final unit = data.codeUnitAt(i);
    if (unit < 0x20 || unit > 0x7E) {
      throw ArgumentError.value(
        data,
        'data',
        'Code128B supports printable ASCII (0x20..0x7E) only.',
      );
    }
    final value = unit - 0x20;
    codes.add(value);
    checksum += value * (i + 1);
  }
  codes
    ..add(checksum % 103)
    ..add(stopCode);

  final modules = <bool>[];
  for (final code in codes) {
    final pattern = _code128Patterns[code];
    var isBar = true;
    for (var i = 0; i < pattern.length; i++) {
      final run = pattern.codeUnitAt(i) - 0x30;
      for (var r = 0; r < run; r++) {
        modules.add(isBar);
      }
      isBar = !isBar;
    }
  }
  return List<bool>.unmodifiable(modules);
}
