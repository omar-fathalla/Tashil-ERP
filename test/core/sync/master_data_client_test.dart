import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';

void main() {
  group('UpsertMasterResult', () {
    test('parses valid response and supports value equality', () {
      final a = UpsertMasterResult.fromJson(const <Object?, Object?>{
        'collection': 'categories',
        'id': '01J0000000000000000000CAT1',
        'revision': 2,
        'deleted': false,
      });
      const b = UpsertMasterResult(
        collection: 'categories',
        id: '01J0000000000000000000CAT1',
        revision: 2,
        deleted: false,
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('rejects malformed payloads', () {
      expect(
        () => UpsertMasterResult.fromJson(const <Object?, Object?>{
          'collection': '',
          'id': '01J0000000000000000000CAT1',
          'revision': 1,
          'deleted': false,
        }),
        throwsFormatException,
      );
      expect(
        () => UpsertMasterResult.fromJson(const <Object?, Object?>{
          'collection': 'units',
          'id': '',
          'revision': 1,
          'deleted': false,
        }),
        throwsFormatException,
      );
      expect(
        () => UpsertMasterResult.fromJson(const <Object?, Object?>{
          'collection': 'units',
          'id': '01J0000000000000000000VN01',
          'revision': 0,
          'deleted': false,
        }),
        throwsFormatException,
      );
      expect(
        () => UpsertMasterResult.fromJson(const <Object?, Object?>{
          'collection': 'units',
          'id': '01J0000000000000000000VN01',
          'revision': 1,
          'deleted': 'false',
        }),
        throwsFormatException,
      );
    });
  });

  group('FirebaseMasterDataClient', () {
    test('sends exact payload for create, update, and tombstone', () async {
      final captured = <Map<String, Object?>>[];
      final client = FirebaseMasterDataClient(
        invokeCallable: (payload) async {
          captured.add(payload);
          final isDelete = payload['delete'] == true;
          final expected = payload['expectedRevision'] as int? ?? 0;
          return <String, Object?>{
            'collection': payload['collection'],
            'id': payload['id'],
            'revision': expected + 1,
            'deleted': isDelete,
          };
        },
      );

      final created = await client.upsert(
        collection: 'categories',
        id: '01J0000000000000000000CAT1',
        data: const <String, Object?>{
          'name': 'مشروبات',
          'parentId': null,
          'sortOrder': 1,
          'isActive': true,
        },
      );
      expect(created.revision, 1);
      expect(created.deleted, isFalse);
      expect(captured[0].containsKey('expectedRevision'), isFalse);
      expect(captured[0]['collection'], 'categories');

      final updated = await client.upsert(
        collection: 'categories',
        id: '01J0000000000000000000CAT1',
        expectedRevision: 1,
        data: const <String, Object?>{
          'name': 'مشروبات ساخنة',
          'parentId': null,
          'sortOrder': 2,
          'isActive': true,
        },
      );
      expect(updated.revision, 2);
      expect(captured[1]['expectedRevision'], 1);

      final deleted = await client.tombstone(
        collection: 'categories',
        id: '01J0000000000000000000CAT1',
        expectedRevision: 2,
      );
      expect(deleted.revision, 3);
      expect(deleted.deleted, isTrue);
      expect(captured[2]['delete'], isTrue);
      expect(captured[2]['expectedRevision'], 2);
      expect(captured[2].containsKey('data'), isFalse);
    });

    test(
      'classifies FirebaseFunctionsException codes to Arabic messages',
      () async {
        final cases = <(String, UpsertMasterErrorKind)>[
          ('failed-precondition', UpsertMasterErrorKind.revisionConflict),
          ('aborted', UpsertMasterErrorKind.revisionConflict),
          ('permission-denied', UpsertMasterErrorKind.permissionDenied),
          ('unauthenticated', UpsertMasterErrorKind.unauthenticated),
          ('invalid-argument', UpsertMasterErrorKind.invalidArgument),
          ('out-of-range', UpsertMasterErrorKind.invalidArgument),
          ('not-found', UpsertMasterErrorKind.notFound),
          ('unavailable', UpsertMasterErrorKind.network),
          ('deadline-exceeded', UpsertMasterErrorKind.network),
          ('internal', UpsertMasterErrorKind.unknown),
        ];

        for (final (code, expectedKind) in cases) {
          final client = FirebaseMasterDataClient(
            invokeCallable: (_) async {
              throw FirebaseFunctionsException(
                message: 'boom $code',
                code: code,
              );
            },
          );

          await expectLater(
            client.upsert(
              collection: 'units',
              id: '01J0000000000000000000VN01',
              data: const <String, Object?>{'name': 'قطعة', 'decimals': 0},
            ),
            throwsA(
              isA<UpsertMasterException>()
                  .having((e) => e.kind, 'kind', expectedKind)
                  .having((e) => e.code, 'code', code)
                  .having((e) => e.messageAr, 'messageAr', isNotEmpty)
                  .having((e) => e.toString(), 'toString', contains(code)),
            ),
          );
        }

        // Structured server catalog-integrity details.reason maps to
        // integrityViolation with specific Arabic copy.
        for (final (reason, expectedAr) in const <(String, String)>[
          ('unit_in_use', 'لا يمكن حذف الوحدة'),
          ('category_in_use', 'لا يمكن حذف التصنيف'),
          ('unit_decimals_lowered', 'لا يمكن تقليل المنازل العشرية'),
        ]) {
          final client = FirebaseMasterDataClient(
            invokeCallable: (_) async {
              throw FirebaseFunctionsException(
                message: 'blocked $reason',
                code: 'failed-precondition',
                details: <String, Object?>{'reason': reason},
              );
            },
          );
          await expectLater(
            client.tombstone(
              collection: 'units',
              id: '01J0000000000000000000VN01',
              expectedRevision: 1,
            ),
            throwsA(
              isA<UpsertMasterException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    UpsertMasterErrorKind.integrityViolation,
                  )
                  .having(
                    (e) => e.messageAr,
                    'messageAr',
                    contains(expectedAr),
                  ),
            ),
          );
        }

        // Barcode uniqueness conflict (`already-exists`).
        final dupClient = FirebaseMasterDataClient(
          invokeCallable: (_) async => throw FirebaseFunctionsException(
            code: 'already-exists',
            message: 'Barcode already exists',
            details: const <String, Object?>{
              'reason': 'barcode_already_exists',
            },
          ),
        );
        await expectLater(
          dupClient.upsert(
            collection: 'productBarcodes',
            id: '6221000000001',
            data: const <String, Object?>{
              'productId': '01J0000000PR0DVCT000000001',
            },
          ),
          throwsA(
            isA<UpsertMasterException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  UpsertMasterErrorKind.alreadyExists,
                )
                .having(
                  (e) => e.messageAr,
                  'messageAr',
                  contains('الباركود مسجل بالفعل'),
                ),
          ),
        );
      },
    );

    test(
      'maps timeout, non-map, malformed, and generic network errors',
      () async {
        final timeoutClient = FirebaseMasterDataClient(
          invokeCallable: (_) async => throw TimeoutException('slow'),
        );
        await expectLater(
          timeoutClient.upsert(
            collection: 'units',
            id: '01J0000000000000000000VN01',
            data: const <String, Object?>{'name': 'قطعة', 'decimals': 0},
          ),
          throwsA(
            isA<UpsertMasterException>().having(
              (e) => e.kind,
              'kind',
              UpsertMasterErrorKind.network,
            ),
          ),
        );

        final nonMapClient = FirebaseMasterDataClient(
          invokeCallable: (_) async => 'unexpected',
        );
        await expectLater(
          nonMapClient.upsert(
            collection: 'units',
            id: '01J0000000000000000000VN01',
            data: const <String, Object?>{'name': 'قطعة', 'decimals': 0},
          ),
          throwsA(
            isA<UpsertMasterException>().having(
              (e) => e.code,
              'code',
              'invalid-response',
            ),
          ),
        );

        final malformedClient = FirebaseMasterDataClient(
          invokeCallable: (_) async => <String, Object?>{'collection': 'units'},
        );
        await expectLater(
          malformedClient.upsert(
            collection: 'units',
            id: '01J0000000000000000000VN01',
            data: const <String, Object?>{'name': 'قطعة', 'decimals': 0},
          ),
          throwsA(
            isA<UpsertMasterException>().having(
              (e) => e.code,
              'code',
              'malformed-response',
            ),
          ),
        );

        final genericClient = FirebaseMasterDataClient(
          invokeCallable: (_) async => throw StateError('offline'),
        );
        await expectLater(
          genericClient.upsert(
            collection: 'units',
            id: '01J0000000000000000000VN01',
            data: const <String, Object?>{'name': 'قطعة', 'decimals': 0},
          ),
          throwsA(
            isA<UpsertMasterException>().having(
              (e) => e.kind,
              'kind',
              UpsertMasterErrorKind.network,
            ),
          ),
        );
      },
    );
  });
}
