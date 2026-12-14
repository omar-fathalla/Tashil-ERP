import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';

void main() {
  final raw = File('shared/test-vectors/canonical-json.json')
      .readAsStringSync();
  final vectors = jsonDecode(raw) as Map<String, Object?>;

  group('shared/test-vectors/canonical-json.json', () {
    test('matches canonical JSON and SHA-256 digests identically with TS', () {
      expect(hashVersion, vectors['hashVersion']);
      for (final item in vectors['cases']! as List<Object?>) {
        final tc = item! as Map<String, Object?>;
        final input = tc['input']! as Map<String, Object?>;
        expect(
          canonicalJson(input),
          tc['expectedCanonical'],
          reason: '${tc['name']}',
        );
        expect(
          computePayloadHash(input),
          tc['expectedSha256'],
          reason: '${tc['name']}',
        );
      }
    });

    test(
      'rejects non-integer doubles, handles -0.0, and formats UTC DateTime',
      () {
        expect(() => canonicalJson({'price': 12.5}), throwsArgumentError);
        expect(() => canonicalJson({'nan': double.nan}), throwsArgumentError);
        expect(canonicalJson({'negZero': -0.0}), '{"negZero":0}');
        expect(
          canonicalJson({
            'deviceTime': DateTime.utc(2026, 11, 29, 7, 34, 51, 123),
          }),
          '{"deviceTime":"2026-11-29T07:34:51.123Z"}',
        );
      },
    );
  });
}
