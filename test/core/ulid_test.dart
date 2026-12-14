import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';

void main() {
  final raw = File('shared/test-vectors/ulid.json').readAsStringSync();
  final vectors = jsonDecode(raw) as Map<String, Object?>;

  group('shared/test-vectors/ulid.json', () {
    test('validates ULIDs and extracts timestamps accurately', () {
      for (final item in vectors['valid']! as List<Object?>) {
        final entry = item! as Map<String, Object?>;
        final ulid = entry['ulid']! as String;
        expect(isValidUlid(ulid), isTrue);
        expect(extractUlidTimestampMs(ulid), entry['timestampMs']! as int);
      }

      for (final bad in vectors['invalid']! as List<Object?>) {
        expect(isValidUlid(bad! as String), isFalse, reason: 'bad: $bad');
      }
    });

    test('UlidFactory stays monotonic across clock regression '
        'and notifies persistence hook', () {
      var now = 1732722368491;
      final persisted = <int>[];
      final factory = UlidFactory(
        nowMs: () => now,
        random: Random(42),
        onTimestampAdvanced: persisted.add,
      );

      final id1 = factory.next();
      now -= 5000; // clock moves backwards
      final id2 = factory.next();
      final id3 = factory.next();

      expect(isValidUlid(id1), isTrue);
      expect(id2.compareTo(id1), greaterThan(0));
      expect(id3.compareTo(id2), greaterThan(0));
      expect(extractUlidTimestampMs(id2), 1732722368491);
      expect(persisted, [1732722368491]);
    });

    test('UlidFactory is strictly monotonic inside the same millisecond', () {
      const fixedMs = 1732722368491;
      final factory = UlidFactory(nowMs: () => fixedMs, random: Random(95));
      final ids = List<String>.generate(256, (_) => factory.next());
      final expectedPrefix = encodeUlidTimestamp(fixedMs);

      for (var i = 0; i < ids.length; i++) {
        expect(isValidUlid(ids[i]), isTrue);
        expect(ids[i].substring(0, 10), expectedPrefix);
        expect(extractUlidTimestampMs(ids[i]), fixedMs);
        if (i > 0) {
          expect(ids[i].compareTo(ids[i - 1]), greaterThan(0));
        }
      }
    });

    test('UlidFactory default timestamp matches device UTC time closely', () {
      final beforeMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final id = UlidFactory().next();
      final afterMs = DateTime.now().toUtc().millisecondsSinceEpoch;

      expect(isValidUlid(id), isTrue);
      final encodedMs = extractUlidTimestampMs(id);
      expect(encodedMs, greaterThanOrEqualTo(beforeMs));
      expect(encodedMs, lessThanOrEqualTo(afterMs));
    });
  });
}
