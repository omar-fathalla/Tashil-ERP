import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

/// Deterministic Crockford-Base32 Nil ULID reserved for every company's system
/// default Cash Customer (`عميل نقدي`, `Step 08 Task 2`, `TAS2-29`).
///
/// Mirrors `CASH_CUSTOMER_ID` in `functions/src/core/parties.ts`.
const String kCashCustomerId = '00000000000000000000000000';
const String kCashCustomerName = 'عميل نقدي';

/// Party category (`core-schema §4`).
enum PartyKind {
  customer('العملاء', 'عميل'),
  supplier('الموردون', 'مورد');

  new(this.pluralLabelAr, this.singularLabelAr);

  final String pluralLabelAr;
  final String singularLabelAr;
}

/// Egyptian Tax Authority (ETA) buyer classification (`core-schema §4.1`).
enum EtaBuyerType {
  person('P', 'شخص'),
  business('B', 'شركة'),
  foreign('F', 'أجنبي');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static EtaBuyerType fromCode(String? code) {
    return switch (code?.trim().toUpperCase()) {
      'B' => EtaBuyerType.business,
      'F' => EtaBuyerType.foreign,
      _ => EtaBuyerType.person,
    };
  }
}

final RegExp _egyptMobileRegex = RegExp(r'^01[0125]\d{8}$');
final RegExp _egyptLandlineRegex = RegExp(r'^0[2-9]\d{7,8}$');
final RegExp _taxIdRegex = RegExp(r'^\d{9}$');
final RegExp _nationalIdRegex = RegExp(r'^\d{14}$');

/// Converts Arabic-Indic (`٠-٩`) and Extended Arabic-Indic (`۰-۹`) digits to
/// ASCII `0-9`.
String normalizeDigitsToAscii(String raw) {
  final buffer = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final code = raw.codeUnitAt(i);
    if (code >= 0x0660 && code <= 0x0669) {
      buffer.writeCharCode(0x30 + (code - 0x0660));
    } else if (code >= 0x06F0 && code <= 0x06F9) {
      buffer.writeCharCode(0x30 + (code - 0x06F0));
    } else {
      buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}

/// Normalizes Egyptian mobile/landline phone numbers to `01xxxxxxxxx`
/// (`core-schema §4.1`, `Step 08 Task 1`). Mirrors TS `normalizeEgyptianPhone`.
String normalizeEgyptianPhone(String raw) {
  final trimmed = normalizeDigitsToAscii(raw).trim();
  if (trimmed.isEmpty) return '';

  final stripped = trimmed.replaceAll(RegExp(r'[\s\-().+]'), '');
  if (stripped.isEmpty) return '';
  if (!RegExp(r'^\d+$').hasMatch(stripped)) return stripped;

  if (stripped.startsWith('00201') && stripped.length == 14) {
    return '0${stripped.substring(4)}';
  }
  if (stripped.startsWith('002001') && stripped.length == 15) {
    return stripped.substring(4);
  }
  if (stripped.startsWith('201') && stripped.length == 12) {
    return '0${stripped.substring(2)}';
  }
  if (stripped.startsWith('2001') && stripped.length == 13) {
    return stripped.substring(2);
  }
  if (RegExp(r'^1[0125]\d{8}$').hasMatch(stripped)) {
    return '0$stripped';
  }
  if (stripped.startsWith('0020') &&
      stripped.length >= 12 &&
      stripped.length <= 13) {
    return '0${stripped.substring(4)}';
  }
  if (stripped.startsWith('20') &&
      !stripped.startsWith('201') &&
      stripped.length >= 10 &&
      stripped.length <= 11) {
    return '0${stripped.substring(2)}';
  }
  return stripped;
}

/// Extracts only ASCII digits from a search query so partial phone lookup works
/// whether the user types Western or Arabic-Indic digits with dashes/spaces.
String extractSearchPhoneDigits(String raw) {
  final ascii = normalizeDigitsToAscii(raw);
  final digits = ascii.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('00201') && digits.length >= 6) {
    return '0${digits.substring(4)}';
  }
  if (digits.startsWith('201') && digits.length >= 4) {
    return '0${digits.substring(2)}';
  }
  return digits;
}

/// Returns `true` when [normalizedPhone] is empty or a valid Egyptian mobile
/// (`01[0125]xxxxxxxx`) or Egyptian landline (`0[2-9]xxxxxxx[x]`).
bool isValidEgyptianPhone(String normalizedPhone) {
  if (normalizedPhone.isEmpty) return true;
  return _egyptMobileRegex.hasMatch(normalizedPhone) ||
      _egyptLandlineRegex.hasMatch(normalizedPhone);
}

/// Validates a party phone input, returning an Arabic error message or `null`.
String? validatePartyPhone(String raw) {
  final normalized = normalizeEgyptianPhone(raw);
  if (isValidEgyptianPhone(normalized)) return null;
  return 'أدخل رقم موبايل مصري صحيح (01xxxxxxxxx) أو رقم أرضي.';
}

/// Validates an optional 9-digit ETA Tax Registration Number.
String? validateEtaTaxId(String raw) {
  final cleaned = normalizeDigitsToAscii(raw)
      .trim()
      .replaceAll(RegExp(r'[\s-]'), '');
  if (cleaned.isEmpty) return null;
  if (_taxIdRegex.hasMatch(cleaned)) return null;
  return 'الرقم الضريبي يجب أن يكون 9 أرقام بالضبط.';
}

/// Validates an optional 14-digit Egyptian National ID.
String? validateEtaNationalId(String raw) {
  final cleaned = normalizeDigitsToAscii(raw)
      .trim()
      .replaceAll(RegExp(r'[\s-]'), '');
  if (cleaned.isEmpty) return null;
  if (_nationalIdRegex.hasMatch(cleaned)) return null;
  return 'الرقم القومي يجب أن يكون 14 رقماً بالضبط.';
}

/// Normalizes an optional tax/national ID by converting Arabic digits and
/// stripping spaces/dashes. Returns `null` when blank.
String? normalizeOptionalDigitsId(String? raw) {
  if (raw == null) return null;
  final cleaned = normalizeDigitsToAscii(raw)
      .trim()
      .replaceAll(RegExp(r'[\s-]'), '');
  return cleaned.isEmpty ? null : cleaned;
}

/// Structured ETA address map (`core-schema §4.1`).
@immutable
class PartyAddress {
  const new({
    this.country,
    this.governorate,
    this.regionCity,
    this.street,
    this.buildingNumber,
  });

  factory fromMap(Map<String, Object?> map) {
    String? readOpt(String key) {
      final v = map[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      return null;
    }

    return PartyAddress(
      country: readOpt('country'),
      governorate: readOpt('governorate'),
      regionCity: readOpt('regionCity'),
      street: readOpt('street'),
      buildingNumber: readOpt('buildingNumber'),
    );
  }

  static PartyAddress? decodeJson(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      final addr = PartyAddress.fromMap(
        decoded.map((k, v) => MapEntry(k.toString(), v)),
      );
      return addr.isEmpty ? null : addr;
    } on FormatException {
      return null;
    }
  }

  final String? country;
  final String? governorate;
  final String? regionCity;
  final String? street;
  final String? buildingNumber;

  bool get isEmpty =>
      (country == null || country!.isEmpty) &&
      (governorate == null || governorate!.isEmpty) &&
      (regionCity == null || regionCity!.isEmpty) &&
      (street == null || street!.isEmpty) &&
      (buildingNumber == null || buildingNumber!.isEmpty);

  Map<String, Object?> toJson() => <String, Object?>{
    if (country != null && country!.isNotEmpty) 'country': country,
    if (governorate != null && governorate!.isNotEmpty)
      'governorate': governorate,
    if (regionCity != null && regionCity!.isNotEmpty) 'regionCity': regionCity,
    if (street != null && street!.isNotEmpty) 'street': street,
    if (buildingNumber != null && buildingNumber!.isNotEmpty)
      'buildingNumber': buildingNumber,
  };

  String? encodeJson() => isEmpty ? null : jsonEncode(toJson());

  String formattedAr() {
    final parts = <String>[
      if (buildingNumber != null && buildingNumber!.isNotEmpty) buildingNumber!,
      if (street != null && street!.isNotEmpty) street!,
      if (regionCity != null && regionCity!.isNotEmpty) regionCity!,
      if (governorate != null && governorate!.isNotEmpty) governorate!,
    ];
    return parts.join('، ');
  }
}

/// Read model for a customer row joined with its read-only cached
/// `party_balances` projection (`core-schema §4.1`).
@immutable
class CustomerView {
  const new({
    required this.id,
    required this.name,
    required this.phone,
    required this.buyerType,
    required this.creditLimit,
    required this.balancePiastres,
    required this.isActive,
    required this.revision,
    this.taxId,
    this.nationalId,
    this.address,
  });

  final String id;
  final String name;
  final String phone;
  final EtaBuyerType buyerType;
  final String? taxId;
  final String? nationalId;
  final PartyAddress? address;

  /// Maximum credit limit in integer piastres (`0` = cash only).
  final int creditLimit;

  /// Read-only cached balance from `party_balances` in integer piastres.
  final int balancePiastres;
  final bool isActive;

  /// `0` indicates an offline-created customer awaiting its first `syncPush`
  /// conversion to `revision = 1`.
  final int revision;

  bool get isCashCustomer => id == kCashCustomerId;
  bool get isPendingSync => revision == 0;
}

/// Read model for a supplier row joined with its read-only cached
/// `party_balances` projection (`core-schema §4.2`).
@immutable
class SupplierView {
  const new({
    required this.id,
    required this.name,
    required this.phone,
    required this.balancePiastres,
    required this.isActive,
    required this.revision,
    this.taxId,
    this.address,
  });

  final String id;
  final String name;
  final String phone;
  final String? taxId;
  final PartyAddress? address;

  /// Read-only cached balance from `party_balances` in integer piastres.
  final int balancePiastres;
  final bool isActive;
  final int revision;
}

/// Outcome returned when saving a customer (either online via `upsertMaster`
/// or offline via `sync_outbox` `customer_create`).
@immutable
class SavedCustomerResult {
  const new({
    required this.customerId,
    required this.revision,
    required this.queuedOffline,
    this.outboxSeq,
  });

  final String customerId;
  final int revision;
  final bool queuedOffline;
  final int? outboxSeq;
}

/// Outcome returned when saving a supplier online via `upsertMaster`.
@immutable
class SavedSupplierResult {
  const new({required this.supplierId, required this.revision});

  final String supplierId;
  final int revision;
}

/// Validation / business-rule error raised by `PartiesRepository`.
class PartyIntegrityException implements Exception {
  const new(this.messageAr);

  final String messageAr;

  @override
  String toString() => 'PartyIntegrityException: $messageAr';
}
