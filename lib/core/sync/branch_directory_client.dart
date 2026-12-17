import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';

/// Read-only client for fetching the active company's sibling branches &
/// warehouses via the `listCompanyBranches` Cloud Function (`TAS2-41`).
///
/// Firestore Security Rules intentionally restrict direct `/branches/{branchId}`
/// reads to the device's own branch; this client loads safe directory metadata
/// (`id`, `name`, `code`, `kind`, `isActive`, `revision`, timestamps) so POS
/// devices can select sibling branches as stock transfer destinations.
abstract interface class CompanyBranchDirectoryClient {
  /// Fetches all non-deleted branches for the caller's company as
  /// [PullDocument] rows ready for `PullWorker.applyCompanyBranchesDirectory`.
  Future<List<PullDocument>> fetchCompanyBranches();
}

/// Production [CompanyBranchDirectoryClient] backed by the
/// `listCompanyBranches` Firebase Callable deployed in `europe-west1`.
class FirebaseCompanyBranchDirectoryClient
    implements CompanyBranchDirectoryClient {
  new({
    this.functions,
    this.timeout = const Duration(seconds: 20),
    this.invokeCallable,
  });

  static const String region = 'europe-west1';
  static const String callableName = 'listCompanyBranches';

  final FirebaseFunctions? functions;
  final Duration timeout;

  /// Optional test hook overriding `httpsCallable('listCompanyBranches').call`
  /// so wiring, parsing, throttling, and offline fail-soft behavior can be
  /// verified without a live Firebase app.
  final Future<Object?> Function(Map<String, Object?> payload)? invokeCallable;

  @override
  Future<List<PullDocument>> fetchCompanyBranches() async {
    final Object? rawData;
    if (invokeCallable != null) {
      rawData = await invokeCallable!(const <String, Object?>{});
    } else {
      final client = functions ?? FirebaseFunctions.instanceFor(region: region);
      final callable = client.httpsCallable(
        callableName,
        options: HttpsCallableOptions(timeout: timeout),
      );
      final result = await callable.call<Object?>(const <String, Object?>{});
      rawData = result.data;
    }
    return parseResponse(rawData);
  }

  /// Parses the `{branches: [...]}` payload returned by `listCompanyBranches`
  /// into canonical [PullDocument] rows.
  static List<PullDocument> parseResponse(Object? rawData) {
    if (rawData is! Map<Object?, Object?>) return const <PullDocument>[];
    final rawBranches = rawData['branches'];
    if (rawBranches is! List<Object?>) return const <PullDocument>[];

    final docs = <PullDocument>[];
    for (final entry in rawBranches) {
      if (entry is! Map<Object?, Object?>) continue;
      final id = entry['id'];
      if (id is! String || id.trim().isEmpty) continue;

      final name =
          entry['name'] is String && (entry['name']! as String).isNotEmpty
          ? entry['name']! as String
          : id;
      final code = entry['code'] is String ? entry['code']! as String : '';
      final kind =
          entry['kind'] is String && (entry['kind']! as String).isNotEmpty
          ? entry['kind']! as String
          : 'store';
      final isActive = entry['isActive'] is! bool || entry['isActive']! as bool;
      final revision = _readPositiveInt(entry['revision'], fallback: 1);
      final updatedAtMs = _readNonNegInt(entry['updatedAtMs'], fallback: 0);
      final createdAtMs = _readNonNegInt(
        entry['createdAtMs'],
        fallback: updatedAtMs,
      );

      docs.add(
        PullDocument(
          id: id.trim(),
          revision: revision,
          updatedAtMs: updatedAtMs,
          createdAtMs: createdAtMs,
          data: Map<String, Object?>.unmodifiable(<String, Object?>{
            'name': name,
            'code': code,
            'kind': kind,
            'isActive': isActive,
            'revision': revision,
            'createdAt': createdAtMs,
            'updatedAt': updatedAtMs,
          }),
        ),
      );
    }
    return List<PullDocument>.unmodifiable(docs);
  }

  static int _readPositiveInt(Object? raw, {required int fallback}) {
    if (raw is int && raw >= 1) return raw;
    if (raw is double &&
        raw.isFinite &&
        raw == raw.truncateToDouble() &&
        raw >= 1) {
      return raw.toInt();
    }
    return fallback;
  }

  static int _readNonNegInt(Object? raw, {required int fallback}) {
    if (raw is int && raw >= 0) return raw;
    if (raw is double &&
        raw.isFinite &&
        raw == raw.truncateToDouble() &&
        raw >= 0) {
      return raw.toInt();
    }
    return fallback;
  }
}
