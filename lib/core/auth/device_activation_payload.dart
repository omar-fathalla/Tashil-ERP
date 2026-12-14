import 'dart:convert';

import '../ids/ulid_factory.dart';
import 'device_identity.dart';

/// Machine-readable error categories for device activation.
enum DeviceActivationErrorCode {
  invalidFormat,
  invalidPayload,
  claimsMismatch,
  deviceRevoked,
  alreadyActivated,
  authorizationRequired,
  pendingSyncExists,
  authFailed,
  networkUnavailable,
}

/// Typed activation failure carrying an Arabic user-facing message alongside a
/// machine-readable [code].
class DeviceActivationException implements Exception {
  const DeviceActivationException({
    required this.code,
    required this.message,
    this.debugDetail,
  });

  final DeviceActivationErrorCode code;
  final String message;
  final String? debugDetail;

  @override
  String toString() =>
      'DeviceActivationException(${code.name}): $message'
      '${debugDetail != null ? ' [$debugDetail]' : ''}';
}

/// Payload encoded by the manager's dashboard (QR code or copyable activation
/// code) from the response of the `activateDevice` Cloud Function.
///
/// Accepts either:
/// - Prefixed Base64URL: `TASHIL1:<base64url(utf8(json))>` (preferred for QR /
///   copy-paste), or
/// - Plain JSON object with the same fields.
class DeviceActivationPayload {
  DeviceActivationPayload({
    required this.companyId,
    required this.deviceId,
    required this.branchId,
    required this.invoicePrefix,
    required this.customToken,
    required this.label,
    this.companyName,
    this.branchName,
  });

  /// Canonical prefix for QR / text activation codes (`v1`).
  static const String codePrefix = 'TASHIL1:';

  final String companyId;
  final String deviceId;
  final String branchId;
  final String invoicePrefix;
  final String customToken;
  final String label;
  final String? companyName;
  final String? branchName;

  /// Parses [rawInput] (either `TASHIL1:<base64url>` or raw JSON) and validates
  /// every identifier strictly against `core-schema §1.1 & §2.6`.
  static DeviceActivationPayload parse(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidFormat,
        message: 'من فضلك أدخل كود تفعيل الجهاز أو امسح رمز QR.',
      );
    }

    String jsonString;
    if (trimmed.startsWith(codePrefix)) {
      final encoded = trimmed
          .substring(codePrefix.length)
          .replaceAll(RegExp(r'\s+'), '');
      if (encoded.isEmpty) {
        throw const DeviceActivationException(
          code: DeviceActivationErrorCode.invalidFormat,
          message: 'كود التفعيل غير مكتمل.',
        );
      }
      try {
        final normalized = base64Url.normalize(encoded);
        jsonString = utf8.decode(base64Url.decode(normalized));
      } catch (error) {
        throw DeviceActivationException(
          code: DeviceActivationErrorCode.invalidFormat,
          message: 'صيغة كود التفعيل غير صحيحة.',
          debugDetail: error.toString(),
        );
      }
    } else if (trimmed.startsWith('{')) {
      jsonString = trimmed;
    } else {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidFormat,
        message: 'صيغة كود التفعيل غير معروفة. تأكد من نسخ الكود بالكامل.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(jsonString);
    } catch (error) {
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.invalidFormat,
        message: 'بيانات كود التفعيل تالفة أو غير مكتملة.',
        debugDetail: error.toString(),
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidPayload,
        message: 'بيانات كود التفعيل غير صالحة.',
      );
    }

    final version = decoded['v'];
    if (version != null && version != 1) {
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.invalidPayload,
        message:
            'إصدار كود التفعيل غير مدعوم. حدّث التطبيق أو اطلب كوداً جديداً.',
        debugDetail: 'v=$version',
      );
    }

    final companyId = _readString(decoded, 'companyId');
    final deviceId = _readString(decoded, 'deviceId');
    final branchId = _readString(decoded, 'branchId');
    final invoicePrefix = _readString(decoded, 'invoicePrefix');
    final customToken = _readString(decoded, 'customToken');
    final rawLabel = _readString(decoded, 'label');
    final companyName = _readOptionalString(decoded, 'companyName');
    final branchName = _readOptionalString(decoded, 'branchName');

    if (companyId == null || !isValidUlid(companyId)) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidPayload,
        message: 'معرّف الشركة في كود التفعيل غير صالح.',
        debugDetail: 'invalid companyId',
      );
    }
    if (deviceId == null || !isValidUlid(deviceId)) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidPayload,
        message: 'معرّف الجهاز في كود التفعيل غير صالح.',
        debugDetail: 'invalid deviceId',
      );
    }
    if (branchId == null || !isValidUlid(branchId)) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidPayload,
        message: 'معرّف الفرع في كود التفعيل غير صالح.',
        debugDetail: 'invalid branchId',
      );
    }
    if (invoicePrefix == null ||
        !deviceInvoicePrefixRegex.hasMatch(invoicePrefix)) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidPayload,
        message: 'بادئة الفاتورة في كود التفعيل غير صالحة.',
        debugDetail: 'invalid invoicePrefix',
      );
    }
    if (customToken == null || customToken.length < 16) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.invalidPayload,
        message: 'رمز المصادقة في كود التفعيل مفقود أو غير صالح.',
        debugDetail: 'invalid customToken',
      );
    }

    return DeviceActivationPayload(
      companyId: companyId,
      deviceId: deviceId,
      branchId: branchId,
      invoicePrefix: invoicePrefix,
      customToken: customToken,
      label: (rawLabel != null && rawLabel.isNotEmpty)
          ? rawLabel
          : 'جهاز $invoicePrefix',
      companyName: companyName,
      branchName: branchName,
    );
  }

  /// Encodes this payload into the canonical `TASHIL1:<base64url>` QR/text code.
  String toActivationCode() {
    final map = <String, Object?>{
      'v': 1,
      'companyId': companyId,
      'deviceId': deviceId,
      'branchId': branchId,
      'invoicePrefix': invoicePrefix,
      'customToken': customToken,
      'label': label,
      if (companyName != null) 'companyName': companyName,
      if (branchName != null) 'branchName': branchName,
    };
    final bytes = utf8.encode(jsonEncode(map));
    return '$codePrefix${base64UrlEncode(bytes)}';
  }

  static String? _readString(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _readOptionalString(Map<String, dynamic> map, String key) {
    return _readString(map, key);
  }
}
