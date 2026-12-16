import 'dart:async';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';

/// Persistence boundary for device-local settings (`local_settings`) and
/// read-only company/branch profile (`company`, `branches`).
abstract interface class LocalSettingsRepository {
  /// Loads current device-local settings (falling back to defaults).
  Future<LocalDeviceSettings> loadSettings();

  /// Reactively streams device-local settings whenever `local_settings`
  /// changes.
  Stream<LocalDeviceSettings> watchSettings();

  /// Persists the thermal printer paper width locally (`local_settings`).
  Future<void> setPaperWidth(PrinterPaperWidth width);

  /// Persists the scan-beep sound toggle locally (`local_settings`).
  Future<void> setSoundOnScan({required bool enabled});

  /// Persists the auto-print-after-sale toggle locally (`local_settings`).
  Future<void> setAutoPrintReceipt({required bool enabled});

  /// Persists the over-credit-limit block policy toggle (`local_settings`,
  /// `TAS2-39`).
  Future<void> setBlockOverCreditLimit({required bool enabled});

  /// Reactively streams the read-only company + active branch profile pulled
  /// into Drift (`company` + `branches`), or `null` if not synced yet.
  Stream<CompanyProfileView?> watchCompanyProfile({String? branchId});
}

/// Drift/SQLite implementation backed by `local_settings`, `company`, and
/// `branches` (`core-schema §6.1`).
class DriftLocalSettingsRepository implements LocalSettingsRepository {
  new(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  @override
  Future<LocalDeviceSettings> loadSettings() async {
    final rows = await _db.select(_db.localSettings).get();
    return _decodeSettings(rows);
  }

  @override
  Stream<LocalDeviceSettings> watchSettings() {
    return _db.select(_db.localSettings).watch().map(_decodeSettings);
  }

  @override
  Future<void> setPaperWidth(PrinterPaperWidth width) =>
      _writeKey(LocalSettingKeys.printerPaperMm, width.code);

  @override
  Future<void> setSoundOnScan({required bool enabled}) =>
      _writeKey(LocalSettingKeys.soundOnScan, enabled ? 'true' : 'false');

  @override
  Future<void> setAutoPrintReceipt({required bool enabled}) =>
      _writeKey(LocalSettingKeys.autoPrintReceipt, enabled ? 'true' : 'false');

  @override
  Future<void> setBlockOverCreditLimit({required bool enabled}) => _writeKey(
    LocalSettingKeys.blockOverCreditLimit,
    enabled ? 'true' : 'false',
  );

  @override
  Stream<CompanyProfileView?> watchCompanyProfile({String? branchId}) {
    final sql = branchId != null && branchId.isNotEmpty
        ? '''
          SELECT
            c.trade_name,
            c.legal_name,
            c.code,
            c.tax_registration_no,
            c.commercial_register_no,
            c.address_json AS company_address_json,
            c.prices_include_vat,
            c.default_vat_rate_bp,
            c.currency,
            c.timezone,
            c.receipt_header,
            c.receipt_footer,
            b.name AS branch_name,
            b.phone AS branch_phone,
            b.address_json AS branch_address_json
          FROM company c
          LEFT JOIN branches b
            ON b.id = ? AND b.deleted_at IS NULL
          LIMIT 1
        '''
        : '''
          SELECT
            c.trade_name,
            c.legal_name,
            c.code,
            c.tax_registration_no,
            c.commercial_register_no,
            c.address_json AS company_address_json,
            c.prices_include_vat,
            c.default_vat_rate_bp,
            c.currency,
            c.timezone,
            c.receipt_header,
            c.receipt_footer,
            NULL AS branch_name,
            NULL AS branch_phone,
            NULL AS branch_address_json
          FROM company c
          LIMIT 1
        ''';

    final query = _db.customSelect(
      sql,
      variables: branchId != null && branchId.isNotEmpty
          ? [Variable<String>(branchId)]
          : const <Variable<Object>>[],
      readsFrom: {_db.company, _db.branches},
    );

    return query.watchSingleOrNull().map((row) {
      if (row == null) return null;
      final branchAddress = formatAddressJson(
        row.readNullable<String>('branch_address_json'),
      );
      final companyAddress = formatAddressJson(
        row.readNullable<String>('company_address_json'),
      );
      return CompanyProfileView(
        tradeName: row.read<String>('trade_name'),
        legalName: row.read<String>('legal_name'),
        code: row.read<String>('code'),
        taxRegistrationNo: row.readNullable<String>('tax_registration_no'),
        commercialRegisterNo: row.readNullable<String>(
          'commercial_register_no',
        ),
        addressFormatted: branchAddress ?? companyAddress,
        branchName: row.readNullable<String>('branch_name'),
        branchPhone: row.readNullable<String>('branch_phone'),
        pricesIncludeVat: row.read<bool>('prices_include_vat'),
        defaultVatRateBp: row.read<int>('default_vat_rate_bp'),
        currency: row.read<String>('currency'),
        timezone: row.read<String>('timezone'),
        receiptHeader: row.readNullable<String>('receipt_header'),
        receiptFooter: row.readNullable<String>('receipt_footer'),
      );
    });
  }

  Future<void> _writeKey(String key, String value) async {
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    await _db
        .into(_db.localSettings)
        .insertOnConflictUpdate(
          LocalSettingsCompanion.insert(
            key: key,
            value: value,
            updatedAt: nowMs,
          ),
        );
  }

  static LocalDeviceSettings _decodeSettings(List<LocalSettingRow> rows) {
    final map = <String, String>{for (final r in rows) r.key: r.value};
    return LocalDeviceSettings(
      paperWidth: PrinterPaperWidth.fromCode(
        map[LocalSettingKeys.printerPaperMm],
      ),
      soundOnScan: _parseBool(
        map[LocalSettingKeys.soundOnScan],
        fallback: true,
      ),
      autoPrintReceipt: _parseBool(
        map[LocalSettingKeys.autoPrintReceipt],
        fallback: true,
      ),
      blockOverCreditLimit: _parseBool(
        map[LocalSettingKeys.blockOverCreditLimit],
        fallback: false,
      ),
    );
  }

  static bool _parseBool(String? raw, {required bool fallback}) {
    if (raw == null) return fallback;
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
    return fallback;
  }
}

/// In-memory [LocalSettingsRepository] for isolated widget tests.
class InMemoryLocalSettingsRepository implements LocalSettingsRepository {
  new({
    LocalDeviceSettings initialSettings = const LocalDeviceSettings(),
    this.companyProfile,
  }) : _settings = initialSettings;

  LocalDeviceSettings _settings;
  final CompanyProfileView? companyProfile;
  final StreamController<LocalDeviceSettings> _controller =
      StreamController<LocalDeviceSettings>.broadcast();

  LocalDeviceSettings get current => _settings;

  @override
  Future<LocalDeviceSettings> loadSettings() async => _settings;

  @override
  Stream<LocalDeviceSettings> watchSettings() async* {
    yield _settings;
    yield* _controller.stream;
  }

  @override
  Future<void> setPaperWidth(PrinterPaperWidth width) async {
    _settings = _settings.copyWith(paperWidth: width);
    _controller.add(_settings);
  }

  @override
  Future<void> setSoundOnScan({required bool enabled}) async {
    _settings = _settings.copyWith(soundOnScan: enabled);
    _controller.add(_settings);
  }

  @override
  Future<void> setAutoPrintReceipt({required bool enabled}) async {
    _settings = _settings.copyWith(autoPrintReceipt: enabled);
    _controller.add(_settings);
  }

  @override
  Future<void> setBlockOverCreditLimit({required bool enabled}) async {
    _settings = _settings.copyWith(blockOverCreditLimit: enabled);
    _controller.add(_settings);
  }

  @override
  Stream<CompanyProfileView?> watchCompanyProfile({String? branchId}) async* {
    yield companyProfile;
  }

  Future<void> dispose() => _controller.close();
}
