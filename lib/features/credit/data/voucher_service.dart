import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Offline-first customer receipt and supplier payment voucher service
/// (`vouchers/{id}`, `tashil-erp.dbml`, `TAS2-46`).
///
/// Architectural guarantees:
/// - Writes the immutable `vouchers` row + 1 `sync_outbox` row inside ONE
///   atomic Drift transaction (`DocumentCommitter`).
/// - Enforces `AppModule.credit` + `AppPermission.creditCollect`.
/// - Cash vouchers (`method == VoucherPaymentMethod.cash`) attach to the
///   device's active open shift (`shiftId`) so expected drawer cash reconciles
///   automatically (`+` for customer receipts, `-` for supplier payments).
/// - Voiding creates a new immutable voucher (`voidOfId`) without ever
///   mutating the original document (`AGENTS.md` Rule #7).
class VoucherService {
  new(
    this._db, {
    DocumentCommitter? committer,
    DateTime Function()? now,
    Set<String> Function()? enabledModules,
  }) : _committer = committer ?? DocumentCommitter(_db, now: now),
       _enabledModules = enabledModules ?? _defaultEnabledModules;

  static Set<String> _defaultEnabledModules() => AppModule.all;

  static const List<String> _rejectedSyncStatuses = <String>[
    'failed',
    'poison',
  ];

  final AppDatabase _db;
  final DocumentCommitter _committer;
  final Set<String> Function() _enabledModules;

  /// Commits a customer receipt (`VoucherKind.receipt`) or supplier payment
  /// (`VoucherKind.payment`) voucher atomically in Drift + `sync_outbox`.
  Future<CommittedVoucher> commitVoucher({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required VoucherKind kind,
    required String partyId,
    required int amount,
    required VoucherPaymentMethod method,
    String? shiftId,
    String? reference,
    String? note,
  }) async {
    _validateScope(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (amount <= 0) {
      throw const VoucherException(
        'مبلغ السند يجب أن يكون أكبر من صفر.',
        code: 'invalid_amount',
      );
    }
    final cleanPartyId = partyId.trim();
    if (kind == VoucherKind.receipt && cleanPartyId == kCashCustomerId) {
      throw const VoucherException(
        'لا يمكن تسجيل سند تحصيل للعميل النقدي. اختر عميلاً مسجلاً.',
        code: 'cash_customer_not_allowed',
      );
    }
    if (!isValidUlid(cleanPartyId)) {
      throw const VoucherException(
        'اختر عميلاً أو مورداً مسجلاً صالحاً.',
        code: 'invalid_party',
      );
    }
    final cleanShiftId = _cleanOptional(shiftId);
    if (cleanShiftId != null && !isValidUlid(cleanShiftId)) {
      throw const VoucherException(
        'معرّف الوردية غير صالح.',
        code: 'invalid_shift',
      );
    }
    final cleanRef = _cleanOptional(reference);
    final cleanNote = _cleanOptional(note);

    final committed = await _db.transaction<CommittedVoucher>(() async {
      final actor = await _authorizeCollector(
        memberId: createdBy,
        branchId: branchId,
      );
      final prefix = await _readDevicePrefix();

      // Resolve party snapshot (`AGENTS.md` Rule #11).
      final String partyName;
      if (kind == VoucherKind.receipt) {
        final cust =
            await (_db.select(_db.customers)
                  ..where(
                    (t) => t.id.equals(cleanPartyId) & t.deletedAt.isNull(),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (cust == null || !cust.isActive) {
          throw const VoucherException(
            'العميل المحدد غير موجود أو غير نشط.',
            code: 'party_not_found',
          );
        }
        partyName = cust.name;
      } else {
        final supp =
            await (_db.select(_db.suppliers)
                  ..where(
                    (t) => t.id.equals(cleanPartyId) & t.deletedAt.isNull(),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (supp == null || !supp.isActive) {
          throw const VoucherException(
            'المورد المحدد غير موجود أو غير نشط.',
            code: 'party_not_found',
          );
        }
        partyName = supp.name;
      }

      // Cash vouchers must attach to an active open shift so register cash
      // reconciles (`TAS2-46` AC #2, `multi-tenant-plan §3.4`).
      String? resolvedShiftId;
      if (method == VoucherPaymentMethod.cash) {
        resolvedShiftId = await _resolveOpenShiftId(
          explicitShiftId: cleanShiftId,
          branchId: branchId,
          deviceId: deviceId,
        );
      }

      final balanceBefore = await PartyBalanceCalculator(_db)
          .getEffectiveBalance(kind.partyKind, cleanPartyId);
      final delta = kind == VoucherKind.receipt ? -amount : amount;
      final balanceAfter = balanceBefore + delta;

      final result = await _committer.commit<CommittedVoucher>(
        docType: 'voucher',
        collection: 'vouchers',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        buildPayload: (env) {
          final voucherNo = _formatVoucherNo(
            kind.numberPrefix,
            prefix,
            env.deviceSeq,
          );
          return <String, Object?>{
            'id': env.id,
            'voucherNo': voucherNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'cashierName': actor.displayName,
            'kind': kind.code,
            'customerId': kind == VoucherKind.receipt ? cleanPartyId : null,
            'supplierId': kind == VoucherKind.payment ? cleanPartyId : null,
            'partyName': partyName,
            'amount': amount,
            'method': method.code,
            'shiftId': resolvedShiftId,
            'voidOfId': null,
            'reference': cleanRef,
            'note': cleanNote,
            'balanceBefore': balanceBefore,
            'balanceAfter': balanceAfter,
          };
        },
        writeDocument: (meta) async {
          final voucherNo = _formatVoucherNo(
            kind.numberPrefix,
            prefix,
            meta.deviceSeq,
          );
          await _db
              .into(_db.vouchers)
              .insert(
                VouchersCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  voucherNo: voucherNo,
                  kind: kind.code,
                  customerId: Value(
                    kind == VoucherKind.receipt ? cleanPartyId : null,
                  ),
                  supplierId: Value(
                    kind == VoucherKind.payment ? cleanPartyId : null,
                  ),
                  partyName: partyName,
                  amount: amount,
                  method: method.code,
                  shiftId: Value(resolvedShiftId),
                  voidOfId: const Value(null),
                  reference: Value(cleanRef),
                  note: Value(cleanNote),
                  cashierName: actor.displayName,
                  balanceBefore: Value(balanceBefore),
                  balanceAfter: Value(balanceAfter),
                ),
              );
          return CommittedVoucher(
            id: meta.id,
            voucherNo: voucherNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            cashierName: actor.displayName,
            kind: kind,
            partyId: cleanPartyId,
            partyName: partyName,
            amount: amount,
            method: method,
            shiftId: resolvedShiftId,
            reference: cleanRef,
            note: cleanNote,
            balanceBefore: balanceBefore,
            balanceAfter: balanceAfter,
            syncStatus: 'pending',
          );
        },
      );
      return result.value;
    });

    await _committer.runAfterCommit();
    return committed;
  }

  /// Voids a previously committed voucher by creating a new immutable
  /// reversal voucher with `voidOfId = voucherId` (`AGENTS.md` Rule #7).
  Future<CommittedVoucher> voidVoucher({
    required String voucherId,
    required String branchId,
    required String deviceId,
    required String createdBy,
    required String reason,
  }) async {
    _validateScope(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const VoucherException(
        'سبب إلغاء السند مطلوب.',
        code: 'reason_required',
      );
    }

    final committed = await _db.transaction<CommittedVoucher>(() async {
      final actor = await _authorizeCollector(
        memberId: createdBy,
        branchId: branchId,
      );
      final prefix = await _readDevicePrefix();

      final orig =
          await (_db.select(_db.vouchers)
                ..where(
                  (t) =>
                      t.id.equals(voucherId) &
                      t.syncStatus.isNotIn(_rejectedSyncStatuses),
                )
                ..limit(1))
              .getSingleOrNull();
      if (orig == null) {
        throw const VoucherException(
          'السند غير موجود.',
          code: 'voucher_not_found',
        );
      }
      if (orig.branchId != branchId) {
        throw const VoucherException(
          'لا يمكن إلغاء سند يخص فرعاً آخر.',
          code: 'branch_mismatch',
        );
      }
      if (orig.voidOfId != null && orig.voidOfId!.trim().isNotEmpty) {
        throw const VoucherException(
          'لا يمكن إلغاء سند إلغاء.',
          code: 'cannot_void_reversal',
        );
      }
      final existingVoid =
          await (_db.select(_db.vouchers)
                ..where(
                  (t) =>
                      t.voidOfId.equals(voucherId) &
                      t.syncStatus.isNotIn(_rejectedSyncStatuses),
                )
                ..limit(1))
              .getSingleOrNull();
      if (existingVoid != null) {
        throw const VoucherException(
          'تم إلغاء هذا السند مسبقاً.',
          code: 'already_voided',
        );
      }

      final kind = VoucherKind.fromCode(orig.kind);
      final method = VoucherPaymentMethod.fromCode(orig.method);
      final partyId = kind == VoucherKind.receipt
          ? (orig.customerId ?? '')
          : (orig.supplierId ?? '');
      String? resolvedShiftId;
      if (method == VoucherPaymentMethod.cash) {
        resolvedShiftId = await _resolveOpenShiftId(
          explicitShiftId: null,
          branchId: branchId,
          deviceId: deviceId,
        );
      }

      final balanceBefore = await PartyBalanceCalculator(_db)
          .getEffectiveBalance(kind.partyKind, partyId);
      final reversalDelta = kind == VoucherKind.receipt
          ? orig.amount
          : -orig.amount;
      final balanceAfter = balanceBefore + reversalDelta;

      final result = await _committer.commit<CommittedVoucher>(
        docType: 'voucher',
        collection: 'vouchers',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        buildPayload: (env) {
          final voucherNo = _formatVoucherNo(
            '${kind.numberPrefix}-V',
            prefix,
            env.deviceSeq,
          );
          return <String, Object?>{
            'id': env.id,
            'voucherNo': voucherNo,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeMs,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'cashierName': actor.displayName,
            'kind': kind.code,
            'customerId': kind == VoucherKind.receipt ? partyId : null,
            'supplierId': kind == VoucherKind.payment ? partyId : null,
            'partyName': orig.partyName,
            'amount': orig.amount,
            'method': method.code,
            'shiftId': resolvedShiftId,
            'voidOfId': orig.id,
            'reference': orig.reference,
            'note': cleanReason,
            'balanceBefore': balanceBefore,
            'balanceAfter': balanceAfter,
          };
        },
        writeDocument: (meta) async {
          final voucherNo = _formatVoucherNo(
            '${kind.numberPrefix}-V',
            prefix,
            meta.deviceSeq,
          );
          await _db
              .into(_db.vouchers)
              .insert(
                VouchersCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  voucherNo: voucherNo,
                  kind: kind.code,
                  customerId: Value(
                    kind == VoucherKind.receipt ? partyId : null,
                  ),
                  supplierId: Value(
                    kind == VoucherKind.payment ? partyId : null,
                  ),
                  partyName: orig.partyName,
                  amount: orig.amount,
                  method: method.code,
                  shiftId: Value(resolvedShiftId),
                  voidOfId: Value(orig.id),
                  reference: Value(orig.reference),
                  note: Value(cleanReason),
                  cashierName: actor.displayName,
                  balanceBefore: Value(balanceBefore),
                  balanceAfter: Value(balanceAfter),
                ),
              );
          return CommittedVoucher(
            id: meta.id,
            voucherNo: voucherNo,
            branchId: meta.branchId,
            deviceId: meta.deviceId,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            cashierName: actor.displayName,
            kind: kind,
            partyId: partyId,
            partyName: orig.partyName,
            amount: orig.amount,
            method: method,
            shiftId: resolvedShiftId,
            voidOfId: orig.id,
            reference: orig.reference,
            note: cleanReason,
            balanceBefore: balanceBefore,
            balanceAfter: balanceAfter,
            syncStatus: 'pending',
          );
        },
      );
      return result.value;
    });

    await _committer.runAfterCommit();
    return committed;
  }

  /// Reactively watches recent vouchers for [branchId], optionally filtered by
  /// [kind], ordered newest first.
  Stream<List<CommittedVoucher>> watchVouchers({
    required String branchId,
    VoucherKind? kind,
    int limit = 50,
  }) {
    final query = _db.select(_db.vouchers)
      ..where((t) {
        final base =
            t.branchId.equals(branchId) &
            t.syncStatus.isNotIn(_rejectedSyncStatuses);
        if (kind == null) return base;
        return base & t.kind.equals(kind.code);
      })
      ..orderBy(<OrderClauseGenerator<$VouchersTable>>[
        (t) => OrderingTerm.desc(t.deviceTime),
      ])
      ..limit(limit);

    return query.watch().map(
      (rows) => List<CommittedVoucher>.unmodifiable([
        for (final row in rows) _mapRow(row),
      ]),
    );
  }

  Future<MemberRow> _authorizeCollector({
    required String memberId,
    required String branchId,
  }) async {
    final modules = _enabledModules();
    if (!modules.contains(AppModule.credit)) {
      throw const VoucherException(
        'موديول الحسابات الآجلة غير مفعّل لهذه الشركة.',
        code: 'credit_module_disabled',
      );
    }
    final member =
        await (_db.select(_db.members)
              ..where((t) => t.id.equals(memberId) & t.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (member == null || member.status != 'active') {
      throw const VoucherException(
        'المستخدم غير نشط أو غير موجود.',
        code: 'member_inactive',
      );
    }
    final branchIds = _decodeStringList(member.branchIdsJson);
    if (branchIds.isNotEmpty && !branchIds.contains(branchId)) {
      throw const VoucherException(
        'المستخدم لا يملك صلاحية على هذا الفرع.',
        code: 'branch_forbidden',
      );
    }
    if (member.roleId == 'owner') {
      return member;
    }
    final role =
        await (_db.select(_db.roles)
              ..where((t) => t.id.equals(member.roleId) & t.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (role == null) {
      throw const VoucherException(
        'لا تملك صلاحية تسجيل سندات التحصيل والسداد.',
        code: 'credit_collect_forbidden',
      );
    }
    final perms = _decodeStringList(role.permissionsJson);
    if (!perms.contains(AppPermission.creditCollect)) {
      throw const VoucherException(
        'لا تملك صلاحية تسجيل سندات التحصيل والسداد.',
        code: 'credit_collect_forbidden',
      );
    }
    return member;
  }

  Future<String> _resolveOpenShiftId({
    required String? explicitShiftId,
    required String branchId,
    required String deviceId,
  }) async {
    final query =
        _db.select(_db.shifts).join(<Join<HasResultSet, Object?>>[
            leftOuterJoin(
              _db.shiftCloses,
              _db.shiftCloses.shiftId.equalsExp(_db.shifts.id) &
                  _db.shiftCloses.syncStatus.isNotIn(_rejectedSyncStatuses),
            ),
          ])
          ..where(
            _db.shifts.branchId.equals(branchId) &
                _db.shifts.deviceId.equals(deviceId) &
                _db.shifts.syncStatus.isNotIn(_rejectedSyncStatuses) &
                _db.shiftCloses.id.isNull(),
          )
          ..orderBy(<OrderingTerm>[OrderingTerm.desc(_db.shifts.deviceTime)])
          ..limit(1);

    final openRows = await query.get();
    if (openRows.isEmpty) {
      throw const VoucherException(
        'يجب فتح وردية أولاً لتسجيل سند نقدي يؤثر على درج الكاش.',
        code: 'no_open_shift',
      );
    }
    final openShift = openRows.first.readTable(_db.shifts);
    if (explicitShiftId != null && explicitShiftId != openShift.id) {
      throw const VoucherException(
        'الوردية المحددة غير مفتوحة حالياً على هذا الجهاز.',
        code: 'shift_mismatch',
      );
    }
    return openShift.id;
  }

  Future<String> _readDevicePrefix() async {
    final row =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.invoicePrefix))
              ..limit(1))
            .getSingleOrNull();
    final raw = row?.value.trim() ?? '';
    return raw.isEmpty ? 'D1' : raw.toUpperCase();
  }

  static String _formatVoucherNo(String kindPrefix, String devPrefix, int seq) {
    final padded = seq.toString().padLeft(5, '0');
    return '$kindPrefix-$devPrefix-$padded';
  }

  static void _validateScope({
    required String branchId,
    required String deviceId,
    required String createdBy,
  }) {
    if (!isValidUlid(branchId)) {
      throw const VoucherException('معرّف الفرع غير صالح.', code: 'bad_branch');
    }
    if (!isValidUlid(deviceId)) {
      throw const VoucherException(
        'معرّف الجهاز غير صالح.',
        code: 'bad_device',
      );
    }
    if (!isValidUlid(createdBy)) {
      throw const VoucherException(
        'معرّف المستخدم غير صالح.',
        code: 'bad_user',
      );
    }
  }

  static String? _cleanOptional(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static List<String> _decodeStringList(String jsonText) {
    try {
      final decoded = jsonDecode(jsonText);
      if (decoded is List) {
        return <String>[
          for (final item in decoded)
            if (item is String) item,
        ];
      }
    } on FormatException {
      return const <String>[];
    }
    return const <String>[];
  }

  static CommittedVoucher _mapRow(VoucherRow row) {
    final kind = VoucherKind.fromCode(row.kind);
    return CommittedVoucher(
      id: row.id,
      voucherNo: row.voucherNo,
      branchId: row.branchId,
      deviceId: row.deviceId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      cashierName: row.cashierName,
      kind: kind,
      partyId: kind == VoucherKind.receipt
          ? (row.customerId ?? '')
          : (row.supplierId ?? ''),
      partyName: row.partyName,
      amount: row.amount,
      method: VoucherPaymentMethod.fromCode(row.method),
      shiftId: row.shiftId,
      voidOfId: row.voidOfId,
      reference: row.reference,
      note: row.note,
      balanceBefore: row.balanceBefore,
      balanceAfter: row.balanceAfter,
      syncStatus: row.syncStatus,
    );
  }
}
