import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/ids/ulid_factory.dart';

/// Canonical device invoice prefix format assigned by `activateDevice`
/// (`D1`, `D2`, ... — core-schema §2.6).
final RegExp deviceInvoicePrefixRegex = RegExp(r'^D[1-9][0-9]*$');

/// Persisted identity of an activated SUNMI POS device bound to a single
/// company and store branch (`core-schema §2.6–§2.7`).
///
/// Stored behind `DeviceIdentityStorage` (secure storage now; mirrored into
/// Drift `sync_state` when Step 04 lands). Never stores authentication tokens
/// or member secrets.
@immutable
class DeviceIdentity {
  new({
    required this.companyId,
    required this.deviceId,
    required this.branchId,
    required this.invoicePrefix,
    required this.label,
    required this.activatedAtMs,
    this.companyName,
    this.branchName,
    this.isRevoked = false,
  }) {
    if (!isValidUlid(companyId)) {
      throw ArgumentError.value(companyId, 'companyId', 'Must be a valid ULID');
    }
    if (!isValidUlid(deviceId)) {
      throw ArgumentError.value(deviceId, 'deviceId', 'Must be a valid ULID');
    }
    if (!isValidUlid(branchId)) {
      throw ArgumentError.value(branchId, 'branchId', 'Must be a valid ULID');
    }
    if (!deviceInvoicePrefixRegex.hasMatch(invoicePrefix)) {
      throw ArgumentError.value(
        invoicePrefix,
        'invoicePrefix',
        'Must match D<positive int> (e.g. D1)',
      );
    }
    if (label.trim().isEmpty) {
      throw ArgumentError.value(label, 'label', 'Must not be empty');
    }
    if (activatedAtMs < 0) {
      throw ArgumentError.value(
        activatedAtMs,
        'activatedAtMs',
        'Must be non-negative UTC epoch milliseconds',
      );
    }
  }
  factory fromJson(Map<String, dynamic> json) {
    final version = json['v'];
    if (version != null && version != 1) {
      throw FormatException('Unsupported DeviceIdentity version: $version');
    }
    final companyId = json['companyId'];
    final deviceId = json['deviceId'];
    final branchId = json['branchId'];
    final invoicePrefix = json['invoicePrefix'];
    final label = json['label'];
    final activatedAtMs = json['activatedAtMs'];
    final companyName = json['companyName'];
    final branchName = json['branchName'];
    final isRevoked = json['isRevoked'];

    if (companyId is! String ||
        deviceId is! String ||
        branchId is! String ||
        invoicePrefix is! String ||
        label is! String ||
        activatedAtMs is! int) {
      throw const FormatException('Missing or invalid DeviceIdentity fields');
    }

    return DeviceIdentity(
      companyId: companyId,
      deviceId: deviceId,
      branchId: branchId,
      invoicePrefix: invoicePrefix,
      label: label,
      companyName: companyName is String && companyName.trim().isNotEmpty
          ? companyName.trim()
          : null,
      branchName: branchName is String && branchName.trim().isNotEmpty
          ? branchName.trim()
          : null,
      activatedAtMs: activatedAtMs,
      isRevoked: isRevoked == true,
    );
  }

  final String companyId;
  final String deviceId;
  final String branchId;
  final String invoicePrefix;
  final String label;
  final String? companyName;
  final String? branchName;
  final int activatedAtMs;
  final bool isRevoked;

  /// Firebase Auth UID minted for this device by `activateDevice`.
  String get deviceUid => 'device_$deviceId';

  DeviceIdentity copyWith({
    String? companyId,
    String? deviceId,
    String? branchId,
    String? invoicePrefix,
    String? label,
    String? companyName,
    String? branchName,
    int? activatedAtMs,
    bool? isRevoked,
  }) {
    return DeviceIdentity(
      companyId: companyId ?? this.companyId,
      deviceId: deviceId ?? this.deviceId,
      branchId: branchId ?? this.branchId,
      invoicePrefix: invoicePrefix ?? this.invoicePrefix,
      label: label ?? this.label,
      companyName: companyName ?? this.companyName,
      branchName: branchName ?? this.branchName,
      activatedAtMs: activatedAtMs ?? this.activatedAtMs,
      isRevoked: isRevoked ?? this.isRevoked,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'v': 1,
    'companyId': companyId,
    'deviceId': deviceId,
    'branchId': branchId,
    'invoicePrefix': invoicePrefix,
    'label': label,
    if (companyName != null && companyName!.isNotEmpty)
      'companyName': companyName,
    if (branchName != null && branchName!.isNotEmpty) 'branchName': branchName,
    'activatedAtMs': activatedAtMs,
    'isRevoked': isRevoked,
  };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DeviceIdentity &&
            other.companyId == companyId &&
            other.deviceId == deviceId &&
            other.branchId == branchId &&
            other.invoicePrefix == invoicePrefix &&
            other.label == label &&
            other.companyName == companyName &&
            other.branchName == branchName &&
            other.activatedAtMs == activatedAtMs &&
            other.isRevoked == isRevoked;
  }

  @override
  int get hashCode => Object.hash(
    companyId,
    deviceId,
    branchId,
    invoicePrefix,
    label,
    companyName,
    branchName,
    activatedAtMs,
    isRevoked,
  );

  @override
  String toString() =>
      'DeviceIdentity(deviceId: $deviceId, companyId: $companyId, '
      'branchId: $branchId, prefix: $invoicePrefix, revoked: $isRevoked)';
}
