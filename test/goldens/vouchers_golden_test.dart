import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/design/widgets/voucher_receipt_preview.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/credit/presentation/vouchers_screen.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

import 'harness.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _customerId = '01J0000000CVST0MER00000001';
const int _nowMs = 1765879200000;

class _StaticActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _StaticSession extends MemberSessionNotifier {
  new(this._state);
  final MemberSessionState _state;

  @override
  MemberSessionState build() => _state;
}

void main() {
  group('Vouchers UI & 58mm receipt goldens (SUNMI V3, TAS2-46)', () {
    tashilBrightnessGoldenTests(
      description: 'VouchersScreen & 58mm Receipt RTL 360dp',
      fileNamePrefix: 'vouchers_screen',
      builder: (_) {
        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _nowMs,
        );
        const member = Member(
          id: _memberId,
          displayName: 'أحمد المحصّل',
          roleId: 'owner',
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        const sampleVoucher = CommittedVoucher(
          id: '01J0000000VCH0000000000001',
          voucherNo: 'RCV-D1-00012',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 12,
          deviceTimeMs: _nowMs,
          businessDay: '20261216',
          createdBy: _memberId,
          cashierName: 'أحمد المحصّل',
          kind: VoucherKind.receipt,
          partyId: _customerId,
          partyName: 'شركة النور للتجارة',
          amount: 15000,
          method: VoucherPaymentMethod.cash,
          balanceBefore: 35000,
          balanceAfter: 20000,
          note: 'دفعة جزئية على الحساب',
          syncStatus: 'pending',
        );
        const printDoc = VoucherPrintDocument(
          voucher: sampleVoucher,
          storeName: 'متجر تسهيل',
          branchName: 'الفرع الرئيسي',
          storePhone: '01012345678',
          footer: 'شكراً لتعاملكم معنا',
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'VouchersScreen (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  enabledModulesProvider.overrideWithValue(AppModule.all),
                  canCollectCreditProvider.overrideWithValue(true),
                  deviceActivationProvider.overrideWith(
                    () => _StaticActivation(
                      DeviceActivationState.fromIdentity(identity),
                    ),
                  ),
                  memberSessionProvider.overrideWith(
                    () => _StaticSession(
                      const MemberSessionState(activeMember: member),
                    ),
                  ),
                  partyEffectiveBalanceProvider((
                    PartyKind.customer,
                    _customerId,
                  )).overrideWith((ref) => Stream<int>.value(35000)),
                  recentVouchersProvider((
                    branchId: _branchId,
                    kind: VoucherKind.receipt,
                  )).overrideWith(
                    (ref) => Stream<List<CommittedVoucher>>.value(
                      const <CommittedVoucher>[sampleVoucher],
                    ),
                  ),
                ],
                child: const VouchersScreen(
                  initialPartyId: _customerId,
                  initialPartyName: 'شركة النور للتجارة',
                ),
              ),
            ),
            tashilScenario(
              name: '58mm Voucher Receipt (384px)',
              padding: const EdgeInsets.all(8),
              child: const VoucherReceiptPreview(document: printDoc),
            ),
          ],
        );
      },
    );
  });
}
