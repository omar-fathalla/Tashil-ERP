import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';

/// Base name passed to `driftDatabase(name: ...)` for [companyId]
/// (`core-schema §6`: `tashil_{companyId}.sqlite`).
///
/// Before a device is activated against a company (or if [companyId] is not a
/// valid ULID), returns `'tashil_offline'` so pre-activation offline data is
/// strictly isolated from any company database.
String databaseNameForCompany(String? companyId) {
  final trimmed = companyId?.trim();
  if (trimmed != null && isValidUlid(trimmed)) {
    return 'tashil_$trimmed';
  }
  return 'tashil_offline';
}

/// On-disk SQLite filename for [companyId] (`tashil_{companyId}.sqlite`).
String databaseFileNameForCompany(String? companyId) =>
    '${databaseNameForCompany(companyId)}.sqlite';

/// Active company-scoped SQLite database (`tashil_{companyId}.sqlite`).
///
/// Re-opens automatically when the device activates on a company so switching
/// companies never mixes tenant data (`core-schema §6`). Tests override this
/// provider with an in-memory [AppDatabase].
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final companyId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.companyId),
  );
  final db = AppDatabase(
    driftDatabase(name: databaseNameForCompany(companyId)),
  );
  ref.onDispose(db.close);
  return db;
});

/// Injectable clock so tests can control "now".
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
