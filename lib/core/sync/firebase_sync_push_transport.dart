import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';

/// Production [SyncPushTransport] backed by the `syncPush` Firebase Callable
/// deployed in `europe-west1`.
class FirebaseSyncPushTransport implements SyncPushTransport {
  new({
    this.functions,
    this.timeout = const Duration(seconds: 30),
    this.invokeCallable,
  });

  static const String region = 'europe-west1';
  static const String callableName = 'syncPush';

  final FirebaseFunctions? functions;
  final Duration timeout;

  /// Optional test hook overriding the raw `httpsCallable('syncPush').call`
  /// invocation so response parsing and error classification can be unit
  /// tested without a live Firebase app.
  final Future<Object?> Function(Map<String, Object?> payload)? invokeCallable;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    try {
      final Object? data;
      if (invokeCallable != null) {
        data = await invokeCallable!(request.toJson());
      } else {
        final client =
            functions ?? FirebaseFunctions.instanceFor(region: region);
        final callable = client.httpsCallable(
          callableName,
          options: HttpsCallableOptions(timeout: timeout),
        );
        final result = await callable.call<Object?>(request.toJson());
        data = result.data;
      }
      if (data is! Map<Object?, Object?>) {
        throw const SyncPushTransportException(
          kind: SyncTransportErrorKind.permanent,
          code: 'invalid-response',
          message: 'syncPush returned a non-map response.',
        );
      }
      return SyncPushResponse.fromJson(data);
    } on SyncPushTransportException {
      rethrow;
    } on FirebaseFunctionsException catch (error) {
      throw SyncPushTransportException(
        kind: classifyFunctionsErrorCode(error.code),
        code: error.code,
        message: error.message ?? error.code,
      );
    } on TimeoutException catch (error) {
      throw SyncPushTransportException(
        kind: SyncTransportErrorKind.transient,
        code: 'deadline-exceeded',
        message: error.message ?? 'syncPush request timed out.',
      );
    } on FormatException catch (error) {
      throw SyncPushTransportException(
        kind: SyncTransportErrorKind.permanent,
        code: 'malformed-response',
        message: error.message,
      );
    } on Object catch (error) {
      throw SyncPushTransportException(
        kind: SyncTransportErrorKind.transient,
        code: 'network-error',
        message: '$error',
      );
    }
  }

  /// Classifies a Firebase Functions error code per `sync-strategy §11.3`.
  static SyncTransportErrorKind classifyFunctionsErrorCode(String code) {
    final normalized = code.trim().toLowerCase();
    return switch (normalized) {
      'unauthenticated' ||
      'permission-denied' => SyncTransportErrorKind.authBlocked,
      'invalid-argument' ||
      'failed-precondition' ||
      'out-of-range' ||
      'not-found' => SyncTransportErrorKind.permanent,
      'unavailable' ||
      'deadline-exceeded' ||
      'aborted' ||
      'internal' ||
      'resource-exhausted' ||
      'cancelled' ||
      'unknown' => SyncTransportErrorKind.transient,
      _ => SyncTransportErrorKind.transient,
    };
  }
}
