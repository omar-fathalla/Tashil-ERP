import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/eta/eta_qr_helper.dart';

void main() {
  final raw = File('shared/test-vectors/eta.json').readAsStringSync();
  final vectors = jsonDecode(raw) as Map<String, Object?>;
  final receipts = (vectors['receipts']! as List<Object?>)
      .cast<Map<String, Object?>>();

  group('ETA e-Receipt v1.2 Dart PreProd & signing contract (TAS2-106)', () {
    test('matches every shared vector (s, r, RWR, B2B multi-line) QR URL '
        'and #Total suffix', () {
      expect(receipts.length, greaterThanOrEqualTo(5));

      for (final vec in receipts) {
        final name = vec['name']! as String;
        final input = vec['input']! as Map<String, Object?>;
        final env = input['environment']! as String;
        final uuid = vec['expectedUuid']! as String;
        final totalPiastres = input['totalPiastres']! as int;
        final rin = input['sellerRin']! as String;
        final issuedUtc = input['dateTimeIssuedUtc']! as String;

        // UUID is strictly 64-char lowercase SHA-256 hex
        expect(
          RegExp(r'^[0-9a-f]{64}$').hasMatch(uuid),
          isTrue,
          reason: '$name expectedUuid must be 64-char lowercase hex',
        );

        // Exact 2-decimal total matches vector without floating-point drift
        expect(
          formatPiastresEtaDecimal(totalPiastres),
          vec['expectedTotalAmount'],
          reason: name,
        );

        // Exact QR URL with environment-appropriate portal host + #Total
        final qrUrl = buildEtaQrString(
          environment: env,
          uuid: uuid,
          dateTimeIssuedUtc: issuedUtc,
          totalPiastres: totalPiastres,
          issuerRin: rin,
        );
        expect(qrUrl, vec['expectedQrUrl'], reason: name);

        if (env == 'preprod') {
          expect(
            qrUrl,
            startsWith('https://preprod.invoicing.eta.gov.eg/receipts/search/'),
            reason: name,
          );
        } else {
          expect(
            qrUrl,
            startsWith('https://invoicing.eta.gov.eg/receipts/search/'),
            reason: name,
          );
        }
        expect(
          qrUrl,
          endsWith('#Total:${vec['expectedTotalAmount']},IssuerRIN:$rin'),
          reason: name,
        );
      }
    });

    test(
      'isPrintableEtaStatus strictly allows only accepted/submitted statuses '
      'on 58mm receipts',
      () {
        expect(isPrintableEtaStatus('valid'), isTrue);
        expect(isPrintableEtaStatus('submitted'), isTrue);

        for (final unprintable in const <String?>[
          null,
          '',
          'queued',
          'submitting',
          'invalid',
          'failed',
          'unknown',
        ]) {
          expect(
            isPrintableEtaStatus(unprintable),
            isFalse,
            reason: 'Status "$unprintable" must never print ETA QR/UUID',
          );
        }
      },
    );

    test('sanitizeEtaInternalId produces Firestore-safe document IDs', () {
      expect(
        sanitizeEtaInternalId('SUNMI01-20261217-0001', 'fb'),
        'SUNMI01-20261217-0001',
      );
      expect(sanitizeEtaInternalId('INV/01 #2', 'fb'), 'INV_01__2');
      expect(sanitizeEtaInternalId('   ', 'fallback-1'), 'fallback-1');
    });
  });
}
