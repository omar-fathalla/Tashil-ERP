import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/sync/sync_models.dart';

export 'package:tashil_erp/core/sync/sync_models.dart' show BarcodeConflictInfo;

/// Server acknowledgment returned by the `upsertMaster` Cloud Function
/// (`functions/src/callables/upsertMaster.ts`, `core-schema §1.6`).
@immutable
class UpsertMasterResult {
  const new({
    required this.collection,
    required this.id,
    required this.revision,
    required this.deleted,
  });

  /// Parses the map returned by `upsertMaster`.
  factory fromJson(Map<Object?, Object?> raw) {
    final collection = raw['collection'];
    final id = raw['id'];
    final revision = raw['revision'];
    final deleted = raw['deleted'];

    if (collection is! String || collection.isEmpty) {
      throw const FormatException('upsertMaster response missing collection.');
    }
    if (id is! String || id.isEmpty) {
      throw const FormatException('upsertMaster response missing id.');
    }
    if (revision is! int || revision < 1) {
      throw const FormatException(
        'upsertMaster response missing positive integer revision.',
      );
    }
    if (deleted is! bool) {
      throw const FormatException('upsertMaster response missing deleted.');
    }

    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: revision,
      deleted: deleted,
    );
  }

  final String collection;
  final String id;
  final int revision;
  final bool deleted;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UpsertMasterResult &&
          collection == other.collection &&
          id == other.id &&
          revision == other.revision &&
          deleted == other.deleted;

  @override
  int get hashCode => Object.hash(collection, id, revision, deleted);
}

/// Categorized error kinds for `upsertMaster` failures so UI screens can
/// present actionable Arabic feedback and trigger conflict refreshes.
enum UpsertMasterErrorKind {
  revisionConflict,
  integrityViolation,
  alreadyExists,
  permissionDenied,
  unauthenticated,
  invalidArgument,
  notFound,
  network,
  unknown,
}

/// Typed exception thrown by [MasterDataClient] when `upsertMaster` fails.
@immutable
class UpsertMasterException implements Exception {
  const new({
    required this.kind,
    required this.code,
    required this.message,
    required this.messageAr,
    this.barcodeConflict,
  });

  final UpsertMasterErrorKind kind;
  final String code;
  final String message;
  final String messageAr;

  /// Populated when `kind == UpsertMasterErrorKind.alreadyExists` and the
  /// server reported `reason == 'barcode_already_exists'` (`TAS2-116`).
  final BarcodeConflictInfo? barcodeConflict;

  @override
  String toString() => 'UpsertMasterException($kind, $code): $message';
}

/// Client interface for writing Reference (master) collections online via the
/// `upsertMaster` Cloud Function (`core-schema §1.6`, `sync-strategy §3`).
///
/// Reference collections NEVER write directly to Firestore and NEVER enter
/// `sync_outbox`.
abstract interface class MasterDataClient {
  /// Creates or updates a reference document on the server.
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  });

  /// Soft-deletes (tombstones) a reference document on the server.
  Future<UpsertMasterResult> tombstone({
    required String collection,
    required String id,
    required int expectedRevision,
  });
}

/// Production [MasterDataClient] backed by the `upsertMaster` Firebase Callable
/// deployed in `europe-west1`.
class FirebaseMasterDataClient implements MasterDataClient {
  new({
    this.functions,
    this.timeout = const Duration(seconds: 30),
    this.invokeCallable,
  });

  static const String region = 'europe-west1';
  static const String callableName = 'upsertMaster';

  final FirebaseFunctions? functions;
  final Duration timeout;

  /// Optional test hook overriding `httpsCallable('upsertMaster').call` so
  /// request shapes, response parsing, and error mapping can be unit tested
  /// without a live Firebase app.
  final Future<Object?> Function(Map<String, Object?> payload)? invokeCallable;

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) {
    final payload = <String, Object?>{
      'collection': collection,
      'id': id,
      'data': data,
      'expectedRevision': ?expectedRevision,
    };
    return _call(payload);
  }

  @override
  Future<UpsertMasterResult> tombstone({
    required String collection,
    required String id,
    required int expectedRevision,
  }) {
    final payload = <String, Object?>{
      'collection': collection,
      'id': id,
      'expectedRevision': expectedRevision,
      'delete': true,
    };
    return _call(payload);
  }

  Future<UpsertMasterResult> _call(Map<String, Object?> payload) async {
    try {
      final Object? data;
      if (invokeCallable != null) {
        data = await invokeCallable!(payload);
      } else {
        final client =
            functions ?? FirebaseFunctions.instanceFor(region: region);
        final callable = client.httpsCallable(
          callableName,
          options: HttpsCallableOptions(timeout: timeout),
        );
        final result = await callable.call<Object?>(payload);
        data = result.data;
      }

      if (data is! Map<Object?, Object?>) {
        throw const UpsertMasterException(
          kind: UpsertMasterErrorKind.unknown,
          code: 'invalid-response',
          message: 'upsertMaster returned a non-map response.',
          messageAr: 'استجابة غير متوقعة من الخادم. حاول مرة أخرى.',
        );
      }
      return UpsertMasterResult.fromJson(data);
    } on UpsertMasterException {
      rethrow;
    } on FirebaseFunctionsException catch (error) {
      final reason = extractErrorReason(error.details);
      final kind = classifyErrorCode(error.code, reason: reason);
      final barcodeConflict =
          kind == UpsertMasterErrorKind.alreadyExists &&
              reason == 'barcode_already_exists'
          ? BarcodeConflictInfo.tryParse(error.details)
          : null;
      throw UpsertMasterException(
        kind: kind,
        code: error.code,
        message: error.message ?? error.code,
        messageAr: arabicMessageForError(kind, reason: reason),
        barcodeConflict: barcodeConflict,
      );
    } on TimeoutException catch (error) {
      throw UpsertMasterException(
        kind: UpsertMasterErrorKind.network,
        code: 'deadline-exceeded',
        message: error.message ?? 'upsertMaster request timed out.',
        messageAr: arabicMessageForKind(UpsertMasterErrorKind.network),
      );
    } on FormatException catch (error) {
      throw UpsertMasterException(
        kind: UpsertMasterErrorKind.unknown,
        code: 'malformed-response',
        message: error.message,
        messageAr: 'استجابة غير صالحة من الخادم. حاول مرة أخرى.',
      );
    } on Object catch (error) {
      throw UpsertMasterException(
        kind: UpsertMasterErrorKind.network,
        code: 'network-error',
        message: '$error',
        messageAr: arabicMessageForKind(UpsertMasterErrorKind.network),
      );
    }
  }

  /// Extracts the structured server `details.reason` string when present.
  static String? extractErrorReason(Object? details) {
    if (details is Map<Object?, Object?>) {
      final reason = details['reason'];
      if (reason is String && reason.trim().isNotEmpty) {
        return reason.trim().toLowerCase();
      }
    }
    return null;
  }

  /// Classifies a Firebase Functions error code (and optional structured
  /// `details.reason`) from `upsertMaster`.
  static UpsertMasterErrorKind classifyErrorCode(
    String code, {
    String? reason,
  }) {
    final normalized = code.trim().toLowerCase();
    if (normalized == 'failed-precondition' &&
        (reason == 'unit_in_use' ||
            reason == 'category_in_use' ||
            reason == 'unit_decimals_lowered')) {
      return UpsertMasterErrorKind.integrityViolation;
    }
    return switch (normalized) {
      'already-exists' => UpsertMasterErrorKind.alreadyExists,
      'failed-precondition' ||
      'aborted' => UpsertMasterErrorKind.revisionConflict,
      'permission-denied' => UpsertMasterErrorKind.permissionDenied,
      'unauthenticated' => UpsertMasterErrorKind.unauthenticated,
      'invalid-argument' ||
      'out-of-range' => UpsertMasterErrorKind.invalidArgument,
      'not-found' => UpsertMasterErrorKind.notFound,
      'unavailable' ||
      'deadline-exceeded' ||
      'resource-exhausted' ||
      'cancelled' => UpsertMasterErrorKind.network,
      _ => UpsertMasterErrorKind.unknown,
    };
  }

  /// Returns a concise, user-facing Arabic error message for [kind] and
  /// optional server [reason].
  static String arabicMessageForError(
    UpsertMasterErrorKind kind, {
    String? reason,
  }) {
    if (kind == UpsertMasterErrorKind.integrityViolation) {
      return switch (reason) {
        'unit_in_use' =>
          'لا يمكن حذف الوحدة لأنها مستخدمة في أصناف حالية — '
              'عطّل أو انقل الأصناف لوحدة أخرى أولاً.',
        'category_in_use' =>
          'لا يمكن حذف التصنيف لوجود أصناف أو تصنيفات فرعية مرتبطة به — '
              'يمكنك تعطيله بدلاً من الحذف.',
        'unit_decimals_lowered' =>
          'لا يمكن تقليل المنازل العشرية لوحدة مستخدمة في أصناف حالية. '
              'يمكنك زيادة المنازل العشرية فقط.',
        _ => arabicMessageForKind(kind),
      };
    }
    if (kind == UpsertMasterErrorKind.alreadyExists) {
      return switch (reason) {
        'barcode_already_exists' => 'هذا الباركود مسجل بالفعل لصنف آخر.',
        _ => arabicMessageForKind(kind),
      };
    }
    return arabicMessageForKind(kind);
  }

  /// Returns a concise, user-facing Arabic error message for [kind].
  static String arabicMessageForKind(UpsertMasterErrorKind kind) {
    return switch (kind) {
      UpsertMasterErrorKind.revisionConflict =>
        'تم تعديل السجل من جهاز آخر. جاري تحديث البيانات — حاول مرة أخرى.',
      UpsertMasterErrorKind.integrityViolation =>
        'لا يمكن إتمام العملية لوجود بيانات مرتبطة بهذا السجل.',
      UpsertMasterErrorKind.alreadyExists => 'هذا السجل مسجل بالفعل.',
      UpsertMasterErrorKind.permissionDenied =>
        'ليس لديك صلاحية تعديل البيانات الأساسية.',
      UpsertMasterErrorKind.unauthenticated =>
        'يجب تسجيل الدخول بحساب مخوّل لتعديل البيانات الأساسية.',
      UpsertMasterErrorKind.invalidArgument =>
        'البيانات المدخلة غير صالحة. راجع الحقول وحاول مرة أخرى.',
      UpsertMasterErrorKind.notFound => 'السجل المطلوب غير موجود على الخادم.',
      UpsertMasterErrorKind.network =>
        'تعذّر الاتصال بالخادم. '
            'تعديل البيانات الأساسية يتطلب اتصالاً بالإنترنت.',
      UpsertMasterErrorKind.unknown =>
        'حدث خطأ غير متوقع أثناء الحفظ. حاول مرة أخرى.',
    };
  }
}
