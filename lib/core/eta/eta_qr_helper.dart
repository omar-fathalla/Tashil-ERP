/// Pure ETA e-Receipt v1.2 formatting & QR helper shared with
/// `functions/src/core/etaCanonical.ts` and pinned against
/// `shared/test-vectors/eta.json` (`docs/eta.md` §3.1–§3.3, `TAS2-42`).
library;

const Map<String, String> kEtaPortalBases = <String, String>{
  'preprod': 'https://preprod.invoicing.eta.gov.eg',
  'prod': 'https://invoicing.eta.gov.eg',
};

final RegExp _etaUtcRegex = RegExp(
  r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2})(?::\d{2})?Z$',
);
final RegExp _nonSafeIdRegex = RegExp('[^A-Za-z0-9_-]');

/// Formats integer piastres into an exact 2-decimal string without using
/// floating-point arithmetic (`1250 -> "12.50"`, `-50 -> "-0.50"`).
String formatPiastresEtaDecimal(int piastres) {
  final negative = piastres < 0;
  final abs = piastres.abs();
  final whole = abs ~/ 100;
  final frac = (abs % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$whole.$frac';
}

/// Formats integer thousandths (`*Milli`) into an exact decimal string with up
/// to 3 fractional digits (`2000 -> "2"`, `1500 -> "1.5"`, `125 -> "0.125"`).
String formatMilliEtaDecimal(int milli) {
  final negative = milli < 0;
  final abs = milli.abs();
  final whole = abs ~/ 1000;
  final rem = abs % 1000;
  if (rem == 0) {
    return '${negative ? '-' : ''}$whole';
  }
  final frac = rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
  return '${negative ? '-' : ''}$whole.$frac';
}

/// Formats integer basis points (`1400 -> "14"`, `1450 -> "14.5"`,
/// `1425 -> "14.25"`) without floating-point arithmetic.
String formatBasisPointsEtaDecimal(int bp) {
  final negative = bp < 0;
  final abs = bp.abs();
  final whole = abs ~/ 100;
  final rem = abs % 100;
  if (rem == 0) {
    return '${negative ? '-' : ''}$whole';
  }
  final frac = rem.toString().padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '');
  return '${negative ? '-' : ''}$whole.$frac';
}

/// Truncates a full ETA UTC timestamp (`YYYY-MM-DDTHH:MM:SSZ`) to the minute
/// precision required by the ETA QR verification path (`YYYY-MM-DDTHH:MMZ`).
String formatEtaQrDateTime(String dateTimeIssuedUtc) {
  final match = _etaUtcRegex.firstMatch(dateTimeIssuedUtc.trim());
  if (match == null) {
    throw FormatException('Invalid ETA UTC timestamp: "$dateTimeIssuedUtc"');
  }
  return '${match.group(1)!}Z';
}

/// Builds the official ETA e-Receipt QR verification string (`docs/eta.md` §3.3):
/// `{portalBase}/receipts/search/{UUID}/share/{YYYY-MM-DDTHH:MMZ}#Total:{Total},IssuerRIN:{IssuerRIN}`
String buildEtaQrString({
  required String environment,
  required String uuid,
  required String dateTimeIssuedUtc,
  required int totalPiastres,
  required String issuerRin,
}) {
  final portalBase = kEtaPortalBases[environment];
  if (portalBase == null) {
    throw ArgumentError.value(
      environment,
      'environment',
      'Unsupported ETA env',
    );
  }
  final qrDateTime = formatEtaQrDateTime(dateTimeIssuedUtc);
  final totalFormatted = formatPiastresEtaDecimal(totalPiastres);
  final rin = issuerRin.trim();
  return '$portalBase/receipts/search/$uuid/share/$qrDateTime'
      '#Total:$totalFormatted,IssuerRIN:$rin';
}

/// Mirrors `sanitizeEtaInternalId` in `functions/src/core/etaWorkerCore.ts`.
String sanitizeEtaInternalId(String rawNumber, String fallbackDocId) {
  final cleaned = rawNumber.trim().replaceAll(_nonSafeIdRegex, '_');
  if (cleaned.isNotEmpty && cleaned.length <= 160) {
    return cleaned;
  }
  return fallbackDocId.replaceAll(_nonSafeIdRegex, '_');
}

/// Returns `true` only when ETA has actually accepted the receipt (`valid` or
/// `submitted`). Receipts in `queued`, `submitting`, or `invalid` states must
/// NEVER print an official ETA QR/UUID and must fall back to the local
/// `tashil://` verification QR (`TAS2-42`).
bool isPrintableEtaStatus(String? status) =>
    status == 'valid' || status == 'submitted';
