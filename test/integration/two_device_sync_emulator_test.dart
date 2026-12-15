import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/catalog/data/catalog_repository.dart';
import 'package:tashil_erp/features/sync/data/sync_inspector_repository.dart';

/// Live Firebase Emulator integration test (`TAS2-110`, Step 06) automating
/// scenarios a, b, c, and e across TWO real Drift SQLite [AppDatabase]
/// instances (`dbA`, `dbB`) against the real Auth, Firestore, and Functions
/// Emulators (`createCompany`, `activateDevice`, `upsertMaster`, `syncPush`,
/// and Firestore Rules).
///
/// Automatically skipped when `FIRESTORE_EMULATOR_HOST` /
/// `FUNCTIONS_EMULATOR_HOST` are unset (normal offline `flutter test`).
/// Run on Mac via `firebase emulators:exec --only auth,firestore,functions`.
void main() {
  final authHost = Platform.environment['FIREBASE_AUTH_EMULATOR_HOST'];
  final firestoreHost = Platform.environment['FIRESTORE_EMULATOR_HOST'];
  final functionsHost = Platform.environment['FUNCTIONS_EMULATOR_HOST'];
  final projectId = Platform.environment['GCLOUD_PROJECT'] ?? 'demo-tashil-erp';
  final emulatorsReady =
      authHost != null &&
      authHost.isNotEmpty &&
      firestoreHost != null &&
      firestoreHost.isNotEmpty &&
      functionsHost != null &&
      functionsHost.isNotEmpty;

  group(
    'Two-DB live Firebase Emulator sync integration (a, b, c, e — TAS2-110)',
    skip: emulatorsReady
        ? null
        : 'Requires FIREBASE_AUTH_EMULATOR_HOST, FIRESTORE_EMULATOR_HOST, '
              'and FUNCTIONS_EMULATOR_HOST',
    () {
      late _EmulatorClient emu;
      late String ownerEmail;
      late String ownerToken;
      late String companyId;
      late String branchId;
      late String deviceAId;
      late String deviceBId;
      late String deviceAToken;
      late String deviceBToken;

      late AppDatabase dbA;
      late AppDatabase dbB;
      late PullWorker pullA;
      late PullWorker pullB;
      late CatalogRepository catalogA;
      late CatalogRepository catalogB;
      late _InterruptibleEmulatorPushTransport pushTransportA;
      late PushWorker pushA;
      late SyncInspectorRepository inspectorA;

      setUpAll(() async {
        emu = _EmulatorClient(
          authHost: authHost!,
          firestoreHost: firestoreHost!,
          functionsHost: functionsHost!,
          projectId: projectId,
        );

        final suffix = DateTime.now().millisecondsSinceEpoch;
        ownerEmail = 'step06_$suffix@tashil.test';
        const password = 'Password123!';
        final initialToken = await emu.signUpEmail(ownerEmail, password);

        final created = await emu.callFunction(
          'createCompany',
          <String, Object?>{
            'code': 'S6${suffix.toString().substring(7)}',
            'legalName': 'شركة تسهيل لاختبار المزامنة',
            'tradeName': 'تسهيل ستور',
            'branchName': 'الفرع الرئيسي',
            'branchCode': 'MAIN',
            'ownerDisplayName': 'مالك المحل',
          },
          idToken: initialToken,
        );
        companyId = created['companyId']! as String;
        branchId = created['branchId']! as String;

        // Refresh ID token so custom claims (`cid`, `role`, `mods`) exist.
        ownerToken = await emu.signInEmail(ownerEmail, password);

        final devA = await emu.callFunction('activateDevice', <String, Object?>{
          'branchId': branchId,
          'label': 'SUNMI A',
        }, idToken: ownerToken);
        deviceAId = devA['deviceId']! as String;
        deviceAToken = await emu.signInCustomToken(
          devA['customToken']! as String,
        );

        final devB = await emu.callFunction('activateDevice', <String, Object?>{
          'branchId': branchId,
          'label': 'Phone B',
        }, idToken: ownerToken);
        deviceBId = devB['deviceId']! as String;
        deviceBToken = await emu.signInCustomToken(
          devB['customToken']! as String,
        );

        dbA = AppDatabase(NativeDatabase.memory());
        dbB = AppDatabase(NativeDatabase.memory());

        final pullSourceA = _EmulatorFirestorePullSource(
          emu: emu,
          idToken: deviceAToken,
        );
        final pullSourceB = _EmulatorFirestorePullSource(
          emu: emu,
          idToken: deviceBToken,
        );
        pullA = PullWorker(dbA, source: pullSourceA);
        pullB = PullWorker(dbB, source: pullSourceB);

        final masterClientA = FirebaseMasterDataClient(
          invokeCallable: (payload) =>
              emu.callFunction('upsertMaster', payload, idToken: ownerToken),
        );
        final masterClientB = FirebaseMasterDataClient(
          invokeCallable: (payload) =>
              emu.callFunction('upsertMaster', payload, idToken: ownerToken),
        );

        catalogA = CatalogRepository(
          dbA,
          client: masterClientA,
          onAfterMutation: () async {
            await pullA.pullAll(
              companyId: companyId,
              branchId: branchId,
              deviceId: deviceAId,
              enabledModules: AppModule.all,
            );
          },
        );
        catalogB = CatalogRepository(
          dbB,
          client: masterClientB,
          onAfterMutation: () async {
            await pullB.pullAll(
              companyId: companyId,
              branchId: branchId,
              deviceId: deviceBId,
              enabledModules: AppModule.all,
            );
          },
        );

        pushTransportA = _InterruptibleEmulatorPushTransport(
          emu: emu,
          deviceToken: deviceAToken,
        );
        pushA = PushWorker(
          dbA,
          transport: pushTransportA,
          backoffPolicy: PushBackoffPolicy(
            baseDelayMs: 50,
            maxDelayMs: 100,
            nextRandomUnit: () => 0,
          ),
        );
        inspectorA = SyncInspectorRepository(
          dbA,
          deadLetterSource: _NoopDeadLetterSource(),
        );
      });

      tearDownAll(() async {
        await dbA.close();
        await dbB.close();
        emu.close();
      });

      test('Scenarios a, c, e on live Emulators', () async {
        // Scenario a: Create on Device A -> appears on Device B via real pull.
        final cat = await catalogA.saveCategory(name: 'مشروبات', sortOrder: 1);
        final unit = await catalogA.saveUnit(
          name: 'كيلو',
          etaUnitCode: 'KGM',
          decimals: 3,
        );

        await pullB.pullAll(
          companyId: companyId,
          branchId: branchId,
          deviceId: deviceBId,
          enabledModules: AppModule.all,
        );
        final bCats = await catalogB.watchCategories().first;
        final bUnits = await catalogB.watchUnits().first;
        expect(bCats.single.id, cat.id);
        expect(bCats.single.name, 'مشروبات');
        expect(bUnits.single.id, unit.id);
        expect(bUnits.single.decimals, 3);

        // Scenario c: Concurrent edit — A wins rev 2, B pulls winner.
        final winner = await catalogA.saveCategory(
          id: cat.id,
          name: 'مشروبات باردة',
          expectedRevision: 1,
        );
        expect(winner.revision, 2);

        await expectLater(
          catalogB.saveCategory(
            id: cat.id,
            name: 'مشروبات ساخنة',
            expectedRevision: 1,
          ),
          throwsA(
            isA<UpsertMasterException>().having(
              (e) => e.kind,
              'kind',
              UpsertMasterErrorKind.revisionConflict,
            ),
          ),
        );
        final bAfterConflict = (await catalogB.watchCategories().first).single;
        expect(bAfterConflict.name, 'مشروبات باردة');
        expect(bAfterConflict.revision, 2);

        // Scenario e: Tombstone delete on Device A propagates to Device B.
        await catalogA.deleteCategory(id: cat.id, expectedRevision: 2);
        await catalogA.deleteUnit(id: unit.id, expectedRevision: 1);

        await pullB.pullAll(
          companyId: companyId,
          branchId: branchId,
          deviceId: deviceBId,
          enabledModules: AppModule.all,
        );
        expect(await catalogB.watchCategories().first, isEmpty);
        expect(await catalogB.watchUnits().first, isEmpty);
      });

      test('Scenario b on live Emulators: mid-push cut recovers', () async {
        final writer = OutboxWriter(dbA);
        final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
        final ulids = UlidFactory(nowMs: () => nowMs);
        final docId1 = ulids.next();
        final docId2 = ulids.next();

        for (final docId in <String>[docId1, docId2]) {
          await dbA.transaction(() async {
            await writer.writeInTransaction(
              docType: 'audit_log',
              collection: 'auditLogs',
              docId: docId,
              buildPayload: (seq) => <String, Object?>{
                'id': docId,
                'branchId': branchId,
                'deviceId': deviceAId,
                'deviceSeq': seq,
                'deviceTime': DateTime.fromMillisecondsSinceEpoch(
                  nowMs,
                  isUtc: true,
                ).toIso8601String(),
                'businessDay': '20261215',
                'action': 'pos.discount',
                'permission': 'pos.discount',
                'actorMemberId': '01J0000000MEMBER0000000001',
                'actorName': 'كاشير 1',
              },
            );
          });
        }

        // Let the real server commit both docs, then drop response before ACK.
        pushTransportA.dropResponseAfterServerWrite = true;
        final interrupted = await pushA.drain();
        expect(interrupted.retriedCount, 2);
        expect(interrupted.syncedCount, 0);
        expect((await inspectorA.readSnapshot()).outboxCounts.pending, 2);

        // Retry via Sync Inspector -> server returns `duplicate` ACKs, 0 dupes.
        await inspectorA.clearBackoffForPending();
        final recovered = await pushA.drain();
        expect(recovered.retriedCount, 0);
        expect(recovered.syncedCount, 2);
        expect(recovered.duplicateCount, 2);
        expect((await inspectorA.readSnapshot()).outboxCounts.pending, 0);
        expect((await inspectorA.readSnapshot()).outboxCounts.synced, 2);
      });
    },
  );
}

class _NoopDeadLetterSource implements DeadLetterCountSource {
  @override
  Future<int?> fetchDeadLetterCount({required String companyId}) async => 0;
}

class _InterruptibleEmulatorPushTransport implements SyncPushTransport {
  new({required this.emu, required this.deviceToken});

  final _EmulatorClient emu;
  final String deviceToken;
  bool dropResponseAfterServerWrite = false;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    final result = await emu.callFunction(
      'syncPush',
      request.toJson(),
      idToken: deviceToken,
    );
    if (dropResponseAfterServerWrite) {
      dropResponseAfterServerWrite = false;
      throw const SyncPushTransportException(
        kind: SyncTransportErrorKind.transient,
        code: 'deadline-exceeded',
        message: 'Simulated network drop after server commit',
      );
    }
    return SyncPushResponse.fromJson(result);
  }
}

class _EmulatorFirestorePullSource implements SyncPullSource {
  new({required this.emu, required this.idToken});

  final _EmulatorClient emu;
  final String idToken;

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      null;

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => null;

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    if (spec.collection != 'categories' && spec.collection != 'units') {
      return PullPage(
        documents: const <PullDocument>[],
        hasMore: false,
        lastCursor: pageAfterCursor,
      );
    }
    final docs = await emu.listCollectionDocs(
      'companies/$companyId/${spec.collection}',
      idToken: idToken,
    );
    final parsed =
        docs.where((d) => d.updatedAtMs >= windowStartUpdatedAtMs).toList()
          ..sort((a, b) => a.cursor.compareTo(b.cursor));
    final filtered = pageAfterCursor == null || pageAfterCursor.isInitial
        ? parsed
        : parsed.where((d) => d.cursor.compareTo(pageAfterCursor) > 0).toList();
    final hasMore = filtered.length > pageSize;
    final pageDocs = hasMore ? filtered.sublist(0, pageSize) : filtered;
    return PullPage(
      documents: pageDocs,
      hasMore: hasMore,
      lastCursor: pageDocs.isEmpty ? pageAfterCursor : pageDocs.last.cursor,
    );
  }
}

class _EmulatorClient {
  new({
    required this.authHost,
    required this.firestoreHost,
    required this.functionsHost,
    required this.projectId,
  });

  final String authHost;
  final String firestoreHost;
  final String functionsHost;
  final String projectId;
  final HttpClient _http = HttpClient();

  void close() => _http.close(force: true);

  Future<String> signUpEmail(String email, String password) async {
    final json = await _postJson(
      'http://$authHost/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key',
      <String, Object?>{
        'email': email,
        'password': password,
        'returnSecureToken': true,
      },
    );
    return json['idToken']! as String;
  }

  Future<String> signInEmail(String email, String password) async {
    final json = await _postJson(
      'http://$authHost/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key',
      <String, Object?>{
        'email': email,
        'password': password,
        'returnSecureToken': true,
      },
    );
    return json['idToken']! as String;
  }

  Future<String> signInCustomToken(String customToken) async {
    final json = await _postJson(
      'http://$authHost/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=fake-api-key',
      <String, Object?>{'token': customToken, 'returnSecureToken': true},
    );
    return json['idToken']! as String;
  }

  Future<Map<String, Object?>> callFunction(
    String name,
    Map<String, Object?> data, {
    required String idToken,
  }) async {
    final json = await _postJson(
      'http://$functionsHost/$projectId/europe-west1/$name',
      <String, Object?>{'data': data},
      bearerToken: idToken,
      allowErrorStatus: true,
    );
    if (json['error'] is Map<Object?, Object?>) {
      final err = json['error']! as Map<Object?, Object?>;
      final status = (err['status'] as String? ?? 'internal')
          .toLowerCase()
          .replaceAll('_', '-');
      throw FirebaseFunctionsException(
        message: err['message'] as String? ?? status,
        code: status,
        details: err['details'],
      );
    }
    return (json['result']! as Map<Object?, Object?>).cast<String, Object?>();
  }

  Future<List<PullDocument>> listCollectionDocs(
    String collectionPath, {
    required String idToken,
  }) async {
    final uri = Uri.parse(
      'http://$firestoreHost/v1/projects/$projectId/databases/(default)/documents/$collectionPath',
    );
    final req = await _http.getUrl(uri);
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    if (res.statusCode == 404) return const <PullDocument>[];
    if (res.statusCode != 200) {
      throw HttpException('Firestore GET failed (${res.statusCode}): $body');
    }
    final decoded = jsonDecode(body) as Map<String, Object?>;
    final rawDocs = decoded['documents'] as List<Object?>? ?? const <Object?>[];
    final results = <PullDocument>[];
    for (final raw in rawDocs) {
      final map = raw! as Map<String, Object?>;
      final fullName = map['name']! as String;
      final id = fullName.split('/').last;
      final fields =
          map['fields'] as Map<String, Object?>? ?? const <String, Object?>{};
      final plain = _decodeFields(fields);
      results.add(FirestoreSyncPullSource.parseDocumentMap(id, plain));
    }
    return results;
  }

  Future<Map<String, Object?>> _postJson(
    String url,
    Map<String, Object?> body, {
    String? bearerToken,
    bool allowErrorStatus = false,
  }) async {
    final req = await _http.postUrl(Uri.parse(url));
    req.headers.contentType = ContentType.json;
    if (bearerToken != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
    }
    req.write(jsonEncode(body));
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    final decoded = jsonDecode(text) as Map<String, Object?>;
    if (!allowErrorStatus && (res.statusCode < 200 || res.statusCode >= 300)) {
      throw HttpException('POST $url failed (${res.statusCode}): $text');
    }
    return decoded;
  }

  static Map<String, Object?> _decodeFields(Map<String, Object?> fields) {
    final out = <String, Object?>{};
    for (final entry in fields.entries) {
      out[entry.key] = _decodeValue(entry.value! as Map<String, Object?>);
    }
    return out;
  }

  static Object? _decodeValue(Map<String, Object?> value) {
    if (value.containsKey('nullValue')) return null;
    if (value.containsKey('stringValue')) return value['stringValue'];
    if (value.containsKey('booleanValue')) return value['booleanValue'];
    if (value.containsKey('integerValue')) {
      return int.parse(value['integerValue']! as String);
    }
    if (value.containsKey('doubleValue')) return value['doubleValue'];
    if (value.containsKey('timestampValue')) return value['timestampValue'];
    if (value.containsKey('mapValue')) {
      final mapVal = value['mapValue']! as Map<String, Object?>;
      final nested =
          mapVal['fields'] as Map<String, Object?>? ??
          const <String, Object?>{};
      return _decodeFields(nested);
    }
    if (value.containsKey('arrayValue')) {
      final arrVal = value['arrayValue']! as Map<String, Object?>;
      final vals = arrVal['values'] as List<Object?>? ?? const <Object?>[];
      return vals.map((e) => _decodeValue(e! as Map<String, Object?>)).toList();
    }
    return null;
  }
}
