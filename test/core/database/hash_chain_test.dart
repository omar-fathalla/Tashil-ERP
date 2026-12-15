import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';

void main() {
  group('Outbox hash chain & shared canonical-json vectors (TAS2-108)', () {
    test('verifies a 1,000-row hash chain end-to-end and detects '
        'tampering', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final baseTime = DateTime.utc(2026, 12, 15, 10);
      final writer = OutboxWriter(db, now: () => baseTime);

      // Write 1,000 rows in a single batched transaction (fast on SQLite).
      await db.transaction(() async {
        for (var i = 1; i <= 1000; i++) {
          final id = '01J000000000000000000${i.toString().padLeft(5, '0')}';
          await writer.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: id,
            buildPayload: (seq) => <String, Object?>{
              'id': id,
              'deviceSeq': seq,
              'total': seq * 150,
              'lines': <Map<String, Object?>>[
                <String, Object?>{
                  'name': 'صنف $seq',
                  'quantityMilli': 1000,
                  'unitPrice': 150,
                },
              ],
            },
          );
        }
      });

      final valid = await writer.verifyHashChain();
      expect(valid.isValid, isTrue);
      expect(valid.rowCount, 1000);
      expect(valid.lastSeq, 1000);
      expect(valid.lastHash, hasLength(64));

      // Tamper 1: modify payload_json at row 500 without updating payload_hash.
      final originalRow500 = await (db.select(
        db.syncOutbox,
      )..where((t) => t.seq.equals(500))).getSingle();
      await (db.update(db.syncOutbox)..where((t) => t.seq.equals(500))).write(
        const SyncOutboxCompanion(
          payloadJson: Value('{"deviceSeq":500,"tampered":true}'),
        ),
      );
      final tamperHash = await writer.verifyHashChain();
      expect(tamperHash.isValid, isFalse);
      expect(tamperHash.failureSeq, 500);
      expect(tamperHash.failureReason, contains('Hash mismatch'));

      // Tamper 2: re-hash row 500's tampered payload -> row 501 prev_hash
      // catches the chain break!
      final forgedHash = sha256Hex('{"deviceSeq":500,"tampered":true}');
      await (db.update(db.syncOutbox)..where((t) => t.seq.equals(500))).write(
        SyncOutboxCompanion(payloadHash: Value(forgedHash)),
      );
      final brokenLink = await writer.verifyHashChain();
      expect(brokenLink.isValid, isFalse);
      expect(brokenLink.failureSeq, 501);
      expect(brokenLink.failureReason, contains('Broken prev_hash'));

      // Restore row 500 cleanly -> chain valid again.
      await (db.update(db.syncOutbox)..where((t) => t.seq.equals(500))).write(
        SyncOutboxCompanion(
          payloadJson: Value(originalRow500.payloadJson),
          payloadHash: Value(originalRow500.payloadHash),
        ),
      );
      expect((await writer.verifyHashChain()).isValid, isTrue);

      // Tamper 3: delete row 750 -> sequence gap detected!
      await (db.delete(db.syncOutbox)..where((t) => t.seq.equals(750))).go();
      final gapResult = await writer.verifyHashChain();
      expect(gapResult.isValid, isFalse);
      expect(gapResult.failureSeq, 751);
      expect(gapResult.failureReason, contains('Sequence gap'));
    });

    test('matches every shared/test-vectors/canonical-json.json vector '
        'byte-for-byte inside sync_outbox', () async {
      final vectorFile = File('shared/test-vectors/canonical-json.json');
      expect(vectorFile.existsSync(), isTrue);

      final parsed =
          jsonDecode(vectorFile.readAsStringSync()) as Map<String, dynamic>;
      expect(parsed['hashVersion'], hashVersion);
      final cases = (parsed['cases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(cases, isNotEmpty);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final writer = OutboxWriter(
        db,
        now: () => DateTime.utc(2026, 12, 15, 12),
      );

      var expectedPrev = '';
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i];
        final name = c['name'] as String;
        final input = (c['input'] as Map<String, dynamic>)
            .cast<String, Object?>();
        final expectedCanonical = c['expectedCanonical'] as String;
        final expectedSha256 = c['expectedSha256'] as String;

        final result = await db.transaction(
          () => writer.writeInTransaction(
            docType: 'vector_test',
            collection: 'vectors',
            docId: '01J00000000000000000VEC00$i',
            buildPayload: (_) => input,
          ),
        );

        expect(
          result.payloadJson,
          expectedCanonical,
          reason: 'Vector "$name" canonical JSON mismatch',
        );
        expect(
          result.payloadHash,
          expectedSha256,
          reason: 'Vector "$name" SHA-256 mismatch',
        );
        expect(result.prevHash, expectedPrev);
        expectedPrev = expectedSha256;
      }

      final chain = await writer.verifyHashChain();
      expect(chain.isValid, isTrue);
      expect(chain.rowCount, cases.length);

      // Corrupt sync_state.last_hash and verify detection.
      await (db.update(db.syncState)
            ..where((t) => t.key.equals(SyncStateKeys.lastHash)))
          .write(const SyncStateCompanion(value: Value('deadbeef')));
      final badTail = await writer.verifyHashChain();
      expect(badTail.isValid, isFalse);
      expect(badTail.failureReason, contains('sync_state.last_hash'));
    });
  });
}
