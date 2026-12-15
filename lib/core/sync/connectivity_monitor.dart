import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Abstraction over device network connectivity changes (`TAS2-32`).
///
/// Emits `true` when at least one network interface is available and `false`
/// when offline. Overridable in tests with [StreamConnectivityMonitor].
abstract interface class ConnectivityMonitor {
  Stream<bool> get onOnlineChanged;
}

/// Production [ConnectivityMonitor] backed by `connectivity_plus`.
class ConnectivityPlusMonitor implements ConnectivityMonitor {
  new({this.connectivity});

  final Connectivity? connectivity;

  @override
  Stream<bool> get onOnlineChanged {
    try {
      final client = connectivity ?? Connectivity();
      return client.onConnectivityChanged
          .map(isOnlineFromResults)
          .handleError((Object _) {});
    } on Object {
      return const Stream<bool>.empty();
    }
  }

  /// Pure helper classifying `connectivity_plus` result lists.
  static bool isOnlineFromResults(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return results.any((result) => result != ConnectivityResult.none);
  }
}

/// Deterministic [ConnectivityMonitor] backed by a caller-owned stream.
class StreamConnectivityMonitor implements ConnectivityMonitor {
  const new(this.onOnlineChanged);

  @override
  final Stream<bool> onOnlineChanged;
}
