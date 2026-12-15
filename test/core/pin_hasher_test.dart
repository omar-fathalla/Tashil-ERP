import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';

void main() {
  group('pin_hasher (core-schema §2.5 / TAS2-6)', () {
    // Vectors generated directly by Node 24 `crypto.pbkdf2Sync` matching
    // `functions/src/core/pin.ts` (`pbkdf2-sha256`, 100000 iterations, 32 B).
    const nodeHash1234 =
        r'pbkdf2-sha256$100000$ASNFZ4mrze8BI0VniavN7w==$'
        'EmB4ygO6mhvDxlLIvNxsC1UWabLjXUzngRVJdVVZ17k=';
    const nodeHash049281 =
        r'pbkdf2-sha256$100000$ASNFZ4mrze8BI0VniavN7w==$'
        'qtrzlqjahRh5P5kdXrgSiFZSrXTXsUM4dERant0jLpY=';
    final fixedSalt = Uint8List.fromList(const <int>[
      0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, //
      0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef,
    ]);

    test('validates 4 to 6 ASCII digits only', () {
      expect(isValidPin('1234'), isTrue);
      expect(isValidPin('00000'), isTrue);
      expect(isValidPin('049281'), isTrue);

      expect(isValidPin(''), isFalse);
      expect(isValidPin('123'), isFalse);
      expect(isValidPin('1234567'), isFalse);
      expect(isValidPin('12a4'), isFalse);
      expect(isValidPin('١٢٣٤'), isFalse); // Arabic-Indic digits rejected.
    });

    test(
      'matches functions/src/core/pin.ts byte-for-byte at 100k iterations',
      () {
        expect(hashPin('1234', salt: fixedSalt), nodeHash1234);
        expect(hashPin('049281', salt: fixedSalt), nodeHash049281);

        expect(verifyPin('1234', nodeHash1234), isTrue);
        expect(verifyPin('049281', nodeHash049281), isTrue);
        expect(verifyPin('1235', nodeHash1234), isFalse);
        expect(verifyPin('0000', nodeHash049281), isFalse);
      },
    );

    test('produces unique random salts by default and verifies round-trip', () {
      final hashA = hashPin('4821', iterations: kMinPinIterations);
      final hashB = hashPin('4821', iterations: kMinPinIterations);

      expect(hashA, isNot(equals(hashB)));
      expect(verifyPin('4821', hashA), isTrue);
      expect(verifyPin('4821', hashB), isTrue);
      expect(verifyPin('4822', hashA), isFalse);
    });

    test(
      'rejects invalid inputs, out-of-range iterations, and malformed hashes',
      () {
        expect(() => hashPin('12'), throwsArgumentError);
        expect(() => hashPin('1234', iterations: 9999), throwsArgumentError);
        expect(
          () => hashPin('1234', iterations: kMaxPinIterations + 1),
          throwsArgumentError,
        );
        expect(
          () => hashPin('1234', salt: Uint8List(0), iterations: 10000),
          throwsArgumentError,
        );

        expect(verifyPin('12', nodeHash1234), isFalse);
        expect(verifyPin('1234', 'not-a-hash'), isFalse);
        expect(verifyPin('1234', r'sha256$100000$AAAA$BBBB'), isFalse);
        expect(verifyPin('1234', r'pbkdf2-sha256$5000$AAAA$BBBB'), isFalse);
        expect(
          verifyPin(
            '1234',
            'pbkdf2-sha256\$${kMaxPinIterations + 1}\$AAAA\$BBBB',
          ),
          isFalse,
        );
        expect(verifyPin('1234', r'pbkdf2-sha256$10000$!!!$BBBB'), isFalse);
        expect(verifyPin('1234', r'pbkdf2-sha256$10000$$BBBB'), isFalse);
      },
    );

    test(
      'hashPinAsync and verifyPinAsync run off-thread via Isolate.run',
      () async {
        final hash = await hashPinAsync('049281', salt: fixedSalt);
        expect(hash, nodeHash049281);
        expect(await verifyPinAsync('049281', hash), isTrue);
        expect(await verifyPinAsync('000000', hash), isFalse);
      },
    );
  });
}
