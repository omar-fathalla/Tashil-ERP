import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

/// Thermal receipt paper width supported on device (`local_settings`).
///
/// SUNMI V3 built-in thermal printer uses `58mm` (`384 px` @ 203 dpi).
enum PrinterPaperWidth {
  mm58('58', '58 مم'),
  mm80('80', '80 مم');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static PrinterPaperWidth fromCode(String? code) {
    return switch (code?.trim()) {
      '80' => PrinterPaperWidth.mm80,
      _ => PrinterPaperWidth.mm58,
    };
  }
}

/// Canonical `local_settings` key names (`core-schema §6.1`).
abstract final class LocalSettingKeys {
  static const String printerPaperMm = 'printer_paper_mm';
  static const String soundOnScan = 'sound_on_scan';
  static const String autoPrintReceipt = 'auto_print_receipt';
  static const String blockOverCreditLimit = 'credit_block_over_limit';
}

/// Device-local settings persisted in SQLite `local_settings` (never synced).
@immutable
class LocalDeviceSettings {
  const new({
    this.paperWidth = PrinterPaperWidth.mm58,
    this.soundOnScan = true,
    this.autoPrintReceipt = true,
    this.blockOverCreditLimit = false,
  });

  final PrinterPaperWidth paperWidth;
  final bool soundOnScan;
  final bool autoPrintReceipt;

  /// When `false` (default), over-limit credit sales warn and ask for
  /// confirmation. When `true`, over-limit credit sales are blocked unless a
  /// manager approves via Manager PIN Override (`TAS2-39`, Step 13 AC #2).
  final bool blockOverCreditLimit;

  LocalDeviceSettings copyWith({
    PrinterPaperWidth? paperWidth,
    bool? soundOnScan,
    bool? autoPrintReceipt,
    bool? blockOverCreditLimit,
  }) {
    return LocalDeviceSettings(
      paperWidth: paperWidth ?? this.paperWidth,
      soundOnScan: soundOnScan ?? this.soundOnScan,
      autoPrintReceipt: autoPrintReceipt ?? this.autoPrintReceipt,
      blockOverCreditLimit: blockOverCreditLimit ?? this.blockOverCreditLimit,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LocalDeviceSettings &&
            other.paperWidth == paperWidth &&
            other.soundOnScan == soundOnScan &&
            other.autoPrintReceipt == autoPrintReceipt &&
            other.blockOverCreditLimit == blockOverCreditLimit;
  }

  @override
  int get hashCode => Object.hash(
    paperWidth,
    soundOnScan,
    autoPrintReceipt,
    blockOverCreditLimit,
  );
}

/// Read-only shop & VAT configuration projected from Drift `company` + active
/// `branches` rows (`core-schema §2.2`, `§2.3`, Step 04 Task 8).
///
/// Reference tables are never edited locally on the POS device; changes happen
/// online via Admin (`upsertMaster` with `admin.settings`).
@immutable
class CompanyProfileView {
  const new({
    required this.tradeName,
    required this.legalName,
    required this.code,
    required this.pricesIncludeVat,
    required this.defaultVatRateBp,
    required this.currency,
    required this.timezone,
    this.taxRegistrationNo,
    this.commercialRegisterNo,
    this.addressFormatted,
    this.branchName,
    this.branchPhone,
    this.receiptHeader,
    this.receiptFooter,
  });

  final String tradeName;
  final String legalName;
  final String code;
  final String? taxRegistrationNo;
  final String? commercialRegisterNo;
  final String? addressFormatted;
  final String? branchName;
  final String? branchPhone;
  final bool pricesIncludeVat;

  /// Default VAT rate in basis points (`1400` = `14%`, integer only).
  final int defaultVatRateBp;
  final String currency;
  final String timezone;
  final String? receiptHeader;
  final String? receiptFooter;

  /// Human-readable VAT rate string using Western digits (`1400 -> "14%"`,
  /// `1450 -> "14.5%"`).
  String get formattedVatRate => formatRateBp(defaultVatRateBp);
}

/// Formats an integer basis-points rate (`0..10000`) into a clean percentage
/// string without floating-point arithmetic (`1400 -> "14%"`,
/// `1450 -> "14.5%"`, `1425 -> "14.25%"`).
String formatRateBp(int basisPoints) {
  final negative = basisPoints < 0;
  final abs = basisPoints.abs();
  final whole = abs ~/ 100;
  final frac = abs % 100;
  final prefix = negative ? '-' : '';
  if (frac == 0) return '$prefix$whole%';
  final fracStr = frac
      .toString()
      .padLeft(2, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$prefix$whole.$fracStr%';
}

/// Formats an ETA address JSON map (`{governorate, regionCity, street,
/// buildingNumber}`) into a single Arabic display string, returning `null`
/// when empty or unparseable.
String? formatAddressJson(String? addressJson) {
  if (addressJson == null || addressJson.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(addressJson);
    if (decoded is! Map) return null;
    const keys = <String>[
      'buildingNumber',
      'street',
      'regionCity',
      'governorate',
    ];
    final parts = <String>[];
    for (final key in keys) {
      final raw = decoded[key];
      if (raw is String && raw.trim().isNotEmpty) {
        parts.add(raw.trim());
      }
    }
    if (parts.isEmpty) return null;
    return parts.join('، ');
  } on FormatException {
    return null;
  }
}
