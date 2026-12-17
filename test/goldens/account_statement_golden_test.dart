import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/design/widgets/party_statement_preview.dart';
import 'package:tashil_erp/features/credit/domain/account_statement_models.dart';
import 'package:tashil_erp/features/credit/presentation/account_statement_screen.dart';
import 'package:tashil_erp/features/credit/presentation/credit_provider.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

import 'harness.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _customerId = '01J0000000CVST0MER00000001';
const String _supplierId = '01J0000000SVPP71ER00000001';
const String _asOfDay = '20261216';
const int _nowMs = 1797415200000;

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
  group('Account Statement & Debt Aging goldens (SUNMI V3, TAS2-47)', () {
    tashilBrightnessGoldenTests(
      description: 'AccountStatementScreen & 58mm Statement RTL 360dp',
      fileNamePrefix: 'account_statement_screen',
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
          displayName: 'أحمد المحاسب',
          roleId: 'owner',
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );

        const sampleReport = DebtAgingReport(
          asOfBusinessDay: _asOfDay,
          totalReceivablePiastres: 65000,
          totalPayablePiastres: 40000,
          customerItems: <PartyAgingItem>[
            PartyAgingItem(
              partyKind: PartyKind.customer,
              partyId: _customerId,
              partyName: 'شركة النور للتجارة',
              partyPhone: '01012345678',
              effectiveBalance: 65000,
              outstandingDebt: 65000,
              buckets: AgingBuckets(
                days0to30: 25000,
                days31to60: 20000,
                days61to90: 15000,
                over90: 5000,
              ),
              oldestUnpaidDays: 95,
            ),
          ],
          supplierItems: <PartyAgingItem>[
            PartyAgingItem(
              partyKind: PartyKind.supplier,
              partyId: _supplierId,
              partyName: 'مورد الجملة الرئيسي',
              partyPhone: '01099998888',
              effectiveBalance: -40000,
              outstandingDebt: 40000,
              buckets: AgingBuckets(days31to60: 40000),
              oldestUnpaidDays: 45,
            ),
          ],
          customerTotals: AgingBuckets(
            days0to30: 25000,
            days31to60: 20000,
            days61to90: 15000,
            over90: 5000,
          ),
          supplierTotals: AgingBuckets(days31to60: 40000),
        );

        const sampleStatement = PartyAccountStatement(
          partyKind: PartyKind.customer,
          partyId: _customerId,
          partyName: 'شركة النور للتجارة',
          partyPhone: '01012345678',
          fromBusinessDay: '20261116',
          toBusinessDay: _asOfDay,
          openingBalance: 40000,
          totalDebit: 35000,
          totalCredit: 10000,
          closingBalance: 65000,
          currentEffectiveBalance: 65000,
          rows: <AccountStatementRow>[
            AccountStatementRow(
              entry: AccountStatementEntry(
                entryId: 'SALE_1',
                sourceType: StatementSourceType.sale,
                sourceId: '1',
                referenceNo: 'INV-D1-00018',
                descriptionAr: 'فاتورة بيع آجل',
                occurredAtMs: _nowMs - 10 * 86400000,
                businessDay: '20261206',
                debit: 35000,
                credit: 0,
              ),
              runningBalance: 75000,
            ),
            AccountStatementRow(
              entry: AccountStatementEntry(
                entryId: 'VOUCHER_1',
                sourceType: StatementSourceType.voucher,
                sourceId: 'v1',
                referenceNo: 'RCV-D1-00019',
                descriptionAr: 'سند تحصيل (نقدي)',
                occurredAtMs: _nowMs - 5 * 86400000,
                businessDay: '20261211',
                debit: 0,
                credit: 10000,
              ),
              runningBalance: 65000,
            ),
          ],
        );

        const printDoc = PartyStatementPrintDocument(
          statement: sampleStatement,
          storeName: 'متجر تسهيل',
          branchName: 'الفرع الرئيسي',
          storePhone: '01012345678',
          footer: 'شكراً لتعاملكم معنا',
          printedAtMs: _nowMs,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'Debt Aging Screen (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  enabledModulesProvider.overrideWithValue(AppModule.all),
                  canViewCreditStatementsProvider.overrideWithValue(true),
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
                  debtAgingReportProvider(_asOfDay).overrideWith(
                    (ref) => Stream<DebtAgingReport>.value(sampleReport),
                  ),
                ],
                child: const AccountStatementScreen(
                  asOfBusinessDayOverride: _asOfDay,
                ),
              ),
            ),
            tashilScenario(
              name: '58mm Account Statement (384px)',
              padding: const EdgeInsets.all(8),
              child: const PartyStatementPreview(document: printDoc),
            ),
          ],
        );
      },
    );
  });
}
