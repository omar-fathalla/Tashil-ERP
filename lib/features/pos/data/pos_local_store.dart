import 'dart:convert';

import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';

/// Maximum number of parked/held carts retained per device in `sync_state`
/// (`TAS2-22`).
const int kMaxHeldCartsPerDevice = 20;

/// Device-local persistence for POS quick-pick favorites and parked/held carts
/// (`docs/plan/steps/11-pos-shifts.md`, `TAS2-22`).
///
/// Stored strictly in Drift `sync_state` — never synced to Firestore and never
/// creates outbox entries or stock movements.
class PosLocalStore {
  new(this._db, {DateTime Function()? now}) : _now = now ?? _defaultNow;

  final AppDatabase _db;
  final DateTime Function() _now;

  static DateTime _defaultNow() => DateTime.now().toUtc();

  int _nowMs() => _now().toUtc().millisecondsSinceEpoch;

  /// Reactive stream of pinned quick-pick favorite product ULIDs in pin order.
  Stream<List<String>> watchFavoriteProductIds() {
    return (_db.select(_db.syncState)
          ..where((t) => t.key.equals(SyncStateKeys.posFavoriteProductIds)))
        .watchSingleOrNull()
        .map((row) => _decodeStringList(row?.value));
  }

  /// Reads the current list of pinned favorite product ULIDs.
  Future<List<String>> readFavoriteProductIds() async {
    final row =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.posFavoriteProductIds)))
            .getSingleOrNull();
    return _decodeStringList(row?.value);
  }

  /// Pins [productId] as a favorite if absent, or unpins it if already pinned.
  /// Returns `true` if [productId] is now pinned, `false` if unpinned.
  Future<bool> toggleFavorite(String productId) {
    final trimmed = productId.trim();
    if (trimmed.isEmpty) return Future<bool>.syncValue(false);
    return _db.transaction(() async {
      final current = List<String>.of(await readFavoriteProductIds());
      final bool isPinned;
      if (current.contains(trimmed)) {
        current.remove(trimmed);
        isPinned = false;
      } else {
        current.insert(0, trimmed);
        isPinned = true;
      }
      await _writeKey(SyncStateKeys.posFavoriteProductIds, jsonEncode(current));
      return isPinned;
    });
  }

  /// Reactive stream of locally held carts for [branchId] (newest first).
  Stream<List<PosHeldCart>> watchHeldCarts({String? branchId}) {
    final cleanBranch = branchId?.trim();
    return (_db.select(_db.syncState)
          ..where((t) => t.key.equals(SyncStateKeys.posHeldCarts)))
        .watchSingleOrNull()
        .map((row) {
          final all = _decodeHeldCarts(row?.value);
          final filtered = (cleanBranch == null || cleanBranch.isEmpty)
              ? all
              : [
                  for (final cart in all)
                    if (cart.branchId.isEmpty || cart.branchId == cleanBranch)
                      cart,
                ];
          return List<PosHeldCart>.unmodifiable(filtered);
        });
  }

  /// Reads all locally held carts across the device.
  Future<List<PosHeldCart>> readHeldCarts({String? branchId}) async {
    final row =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.posHeldCarts)))
            .getSingleOrNull();
    final all = _decodeHeldCarts(row?.value);
    final cleanBranch = branchId?.trim();
    if (cleanBranch == null || cleanBranch.isEmpty) {
      return List<PosHeldCart>.unmodifiable(all);
    }
    return List<PosHeldCart>.unmodifiable([
      for (final cart in all)
        if (cart.branchId.isEmpty || cart.branchId == cleanBranch) cart,
    ]);
  }

  /// Persists a held cart at the top of the local list (never synced).
  Future<void> saveHeldCart(PosHeldCart cart) async {
    await _db.transaction(() async {
      final existing = List<PosHeldCart>.of(await readHeldCarts())
        ..removeWhere((c) => c.id == cart.id)
        ..insert(0, cart);
      if (existing.length > kMaxHeldCartsPerDevice) {
        existing.removeRange(kMaxHeldCartsPerDevice, existing.length);
      }
      await _writeKey(
        SyncStateKeys.posHeldCarts,
        jsonEncode([for (final c in existing) c.toJson()]),
      );
    });
  }

  /// Removes a held cart by its ULID (e.g. after recall or discard).
  Future<void> deleteHeldCart(String id) async {
    await _db.transaction(() async {
      final existing = List<PosHeldCart>.of(await readHeldCarts())
        ..removeWhere((c) => c.id == id);
      await _writeKey(
        SyncStateKeys.posHeldCarts,
        jsonEncode([for (final c in existing) c.toJson()]),
      );
    });
  }

  Future<void> _writeKey(String key, String value) async {
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: key,
            value: value,
            updatedAt: _nowMs(),
          ),
        );
  }

  static List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      final result = <String>[];
      final seen = <String>{};
      for (final item in decoded) {
        if (item is String && item.trim().isNotEmpty && seen.add(item.trim())) {
          result.add(item.trim());
        }
      }
      return List<String>.unmodifiable(result);
    } on FormatException {
      return const <String>[];
    }
  }

  static List<PosHeldCart> _decodeHeldCarts(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <PosHeldCart>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <PosHeldCart>[];
      final carts = <PosHeldCart>[];
      for (final item in decoded) {
        if (item is Map) {
          try {
            carts.add(
              PosHeldCart.fromJson(
                item.map((k, v) => MapEntry(k.toString(), v)),
              ),
            );
          } on Object {
            // Skip malformed legacy entry cleanly rather than crashing POS.
          }
        }
      }
      carts.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      return List<PosHeldCart>.unmodifiable(carts);
    } on FormatException {
      return const <PosHeldCart>[];
    }
  }
}
