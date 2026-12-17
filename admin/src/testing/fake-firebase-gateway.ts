import { vi } from 'vitest';
import type {
  DailyProductSalesPageResult,
  DailySummariesQueryOptions,
  FirebaseGateway,
  PagedListResult,
} from '../app/core/firebase/firebase-gateway';
import type {
  AccountEntrySummary,
  ActivateDeviceRequest,
  ActivateDeviceResult,
  AdminClaims,
  AdminUserSession,
  AuditLogSummary,
  BranchSummary,
  CategorySummary,
  CompanyMembership,
  CompanyModuleRecord,
  CompanySummary,
  CustomerSummary,
  DailyProductSalesRecord,
  DailySummaryRecord,
  DeadLetterSummary,
  DeviceSummary,
  EtaDocumentSummary,
  EtaPosSerialConfig,
  EtaSettingsSummary,
  ExpenseCategorySummary,
  ExpenseRecordSummary,
  MemberSummary,
  PartyBalanceSummary,
  ProductBarcodeSummary,
  ProductBranchPriceSummary,
  ProductSummary,
  ProjectionFailureSummary,
  ResolveDeadLetterRequest,
  ResolveDeadLetterResult,
  RetryEtaDocumentRequest,
  RetryEtaDocumentResult,
  RetryProjectionFailureRequest,
  RetryProjectionFailureResult,
  RevokeDeviceRequest,
  RevokeDeviceResult,
  RoleSummary,
  SetCompanyModulesRequest,
  SetCompanyModulesResult,
  StockAlertSummary,
  StockLevelRecord,
  SupplierSummary,
  UnitSummary,
  UpsertEtaSettingsRequest,
  UpsertEtaSettingsResult,
  UpsertMasterRequest,
  UpsertMasterResult,
  UpsertMemberRequest,
  UpsertMemberResult,
  UpsertRoleRequest,
  UpsertRoleResult,
  UserProfileDoc,
  VoucherSummary,
} from '../app/core/models/admin.models';

export const DEFAULT_ADMIN_CLAIMS: AdminClaims = {
  cid: 'comp-1',
  mid: 'mem-1',
  role: 'owner',
  bids: [],
  mods: ['core', 'pos', 'inventory', 'products'],
  pv: 1,
  sa: false,
  isDevice: false,
};

export interface FakeGatewaySeed {
  initialSession?: AdminUserSession | null;
  profile?: UserProfileDoc | null;
  memberships?: readonly CompanyMembership[];
  companies?: Readonly<Record<string, CompanySummary>>;
  memberBranchIds?: Readonly<Record<string, readonly string[] | null>>;
  branchesByCompany?: Readonly<Record<string, readonly BranchSummary[]>>;
  claimsByCompany?: Readonly<Record<string, AdminClaims>>;
  membersByCompany?: Readonly<Record<string, readonly MemberSummary[]>>;
  rolesByCompany?: Readonly<Record<string, readonly RoleSummary[]>>;
  categoriesByCompany?: Readonly<Record<string, readonly CategorySummary[]>>;
  unitsByCompany?: Readonly<Record<string, readonly UnitSummary[]>>;
  productsByCompany?: Readonly<Record<string, readonly ProductSummary[]>>;
  barcodesByCompany?: Readonly<Record<string, readonly ProductBarcodeSummary[]>>;
  branchPricesByCompany?: Readonly<Record<string, readonly ProductBranchPriceSummary[]>>;
  devicesByCompany?: Readonly<Record<string, readonly DeviceSummary[]>>;
  stockLevelsByCompany?: Readonly<Record<string, readonly StockLevelRecord[]>>;
  dailySummariesByCompany?: Readonly<Record<string, readonly DailySummaryRecord[]>>;
  dailyProductSalesByCompany?: Readonly<Record<string, readonly DailyProductSalesRecord[]>>;
  expenseCategoriesByCompany?: Readonly<Record<string, readonly ExpenseCategorySummary[]>>;
  expensesByCompany?: Readonly<Record<string, readonly ExpenseRecordSummary[]>>;
  modulesByCompany?: Readonly<Record<string, readonly CompanyModuleRecord[]>>;
  stockAlertsByCompany?: Readonly<Record<string, readonly StockAlertSummary[]>>;
  customersByCompany?: Readonly<Record<string, readonly CustomerSummary[]>>;
  suppliersByCompany?: Readonly<Record<string, readonly SupplierSummary[]>>;
  partyBalancesByCompany?: Readonly<Record<string, readonly PartyBalanceSummary[]>>;
  vouchersByCompany?: Readonly<Record<string, readonly VoucherSummary[]>>;
  accountEntriesByCompany?: Readonly<Record<string, readonly AccountEntrySummary[]>>;
  auditLogsByCompany?: Readonly<Record<string, readonly AuditLogSummary[]>>;
  deadLettersByCompany?: Readonly<Record<string, readonly DeadLetterSummary[]>>;
  projectionFailuresByCompany?: Readonly<Record<string, readonly ProjectionFailureSummary[]>>;
  etaSettingsByCompany?: Readonly<Record<string, EtaSettingsSummary | null>>;
  etaDocumentsByCompany?: Readonly<Record<string, readonly EtaDocumentSummary[]>>;
}

export class FakeFirebaseGateway implements FirebaseGateway {
  private sessionListener?: (session: AdminUserSession | null) => void;
  private currentSession: AdminUserSession | null;

  profile: UserProfileDoc | null;
  memberships: readonly CompanyMembership[];
  companies: Record<string, CompanySummary>;
  memberBranchIds: Record<string, readonly string[] | null>;
  branchesByCompany: Record<string, readonly BranchSummary[]>;
  claimsByCompany: Record<string, AdminClaims>;
  membersByCompany: Record<string, readonly MemberSummary[]>;
  rolesByCompany: Record<string, readonly RoleSummary[]>;
  categoriesByCompany: Record<string, readonly CategorySummary[]>;
  unitsByCompany: Record<string, readonly UnitSummary[]>;
  productsByCompany: Record<string, readonly ProductSummary[]>;
  barcodesByCompany: Record<string, readonly ProductBarcodeSummary[]>;
  branchPricesByCompany: Record<string, readonly ProductBranchPriceSummary[]>;
  devicesByCompany: Record<string, readonly DeviceSummary[]>;
  stockLevelsByCompany: Record<string, readonly StockLevelRecord[]>;
  dailySummariesByCompany: Record<string, readonly DailySummaryRecord[]>;
  dailyProductSalesByCompany: Record<string, readonly DailyProductSalesRecord[]>;
  expenseCategoriesByCompany: Record<string, readonly ExpenseCategorySummary[]>;
  expensesByCompany: Record<string, readonly ExpenseRecordSummary[]>;
  modulesByCompany: Record<string, readonly CompanyModuleRecord[]>;
  stockAlertsByCompany: Record<string, readonly StockAlertSummary[]>;
  customersByCompany: Record<string, readonly CustomerSummary[]>;
  suppliersByCompany: Record<string, readonly SupplierSummary[]>;
  partyBalancesByCompany: Record<string, readonly PartyBalanceSummary[]>;
  vouchersByCompany: Record<string, readonly VoucherSummary[]>;
  accountEntriesByCompany: Record<string, readonly AccountEntrySummary[]>;
  auditLogsByCompany: Record<string, readonly AuditLogSummary[]>;
  deadLettersByCompany: Record<string, readonly DeadLetterSummary[]>;
  projectionFailuresByCompany: Record<string, readonly ProjectionFailureSummary[]>;
  etaSettingsByCompany: Record<string, EtaSettingsSummary | null>;
  etaDocumentsByCompany: Record<string, readonly EtaDocumentSummary[]>;

  readonly signInWithEmailSpy = vi.fn<FirebaseGateway['signInWithEmail']>();
  readonly signOutSpy = vi.fn<FirebaseGateway['signOut']>();
  readonly refreshSessionClaimsSpy = vi.fn<FirebaseGateway['refreshSessionClaims']>();
  readonly callRefreshClaimsSpy = vi.fn<FirebaseGateway['callRefreshClaims']>();
  readonly getMemberBranchIdsSpy = vi.fn<FirebaseGateway['getMemberBranchIds']>();
  readonly listAccessibleBranchesSpy =
    vi.fn<FirebaseGateway['listAccessibleBranches']>();
  readonly upsertMasterSpy = vi.fn<FirebaseGateway['upsertMaster']>();
  readonly upsertMemberSpy = vi.fn<FirebaseGateway['upsertMember']>();
  readonly upsertRoleSpy = vi.fn<FirebaseGateway['upsertRole']>();
  readonly activateDeviceSpy = vi.fn<FirebaseGateway['activateDevice']>();
  readonly revokeDeviceSpy = vi.fn<FirebaseGateway['revokeDevice']>();
  readonly listDailySummariesSpy = vi.fn<FirebaseGateway['listDailySummaries']>();
  readonly listDailyProductSalesSpy = vi.fn<FirebaseGateway['listDailyProductSales']>();
  readonly listStockLevelsSpy = vi.fn<FirebaseGateway['listStockLevels']>();
  readonly listExpensesSpy = vi.fn<FirebaseGateway['listExpenses']>();
  readonly setCompanyModulesSpy = vi.fn<FirebaseGateway['setCompanyModules']>();
  readonly resolveDeadLetterSpy = vi.fn<FirebaseGateway['resolveDeadLetter']>();
  readonly retryProjectionFailureSpy = vi.fn<FirebaseGateway['retryProjectionFailure']>();
  readonly upsertEtaSettingsSpy = vi.fn<FirebaseGateway['upsertEtaSettings']>();
  readonly retryEtaDocumentSpy = vi.fn<FirebaseGateway['retryEtaDocument']>();

  constructor(seed: FakeGatewaySeed = {}) {
    this.currentSession = seed.initialSession ?? null;
    this.profile = seed.profile ?? null;
    this.memberships = seed.memberships ?? [];
    this.companies = { ...(seed.companies ?? {}) };
    this.memberBranchIds = { ...(seed.memberBranchIds ?? {}) };
    this.branchesByCompany = { ...(seed.branchesByCompany ?? {}) };
    this.claimsByCompany = { ...(seed.claimsByCompany ?? {}) };
    this.membersByCompany = { ...(seed.membersByCompany ?? {}) };
    this.rolesByCompany = { ...(seed.rolesByCompany ?? {}) };
    this.categoriesByCompany = { ...(seed.categoriesByCompany ?? {}) };
    this.unitsByCompany = { ...(seed.unitsByCompany ?? {}) };
    this.productsByCompany = { ...(seed.productsByCompany ?? {}) };
    this.barcodesByCompany = { ...(seed.barcodesByCompany ?? {}) };
    this.branchPricesByCompany = { ...(seed.branchPricesByCompany ?? {}) };
    this.devicesByCompany = { ...(seed.devicesByCompany ?? {}) };
    this.stockLevelsByCompany = { ...(seed.stockLevelsByCompany ?? {}) };
    this.dailySummariesByCompany = { ...(seed.dailySummariesByCompany ?? {}) };
    this.dailyProductSalesByCompany = { ...(seed.dailyProductSalesByCompany ?? {}) };
    this.expenseCategoriesByCompany = { ...(seed.expenseCategoriesByCompany ?? {}) };
    this.expensesByCompany = { ...(seed.expensesByCompany ?? {}) };
    this.modulesByCompany = { ...(seed.modulesByCompany ?? {}) };
    this.stockAlertsByCompany = { ...(seed.stockAlertsByCompany ?? {}) };
    this.customersByCompany = { ...(seed.customersByCompany ?? {}) };
    this.suppliersByCompany = { ...(seed.suppliersByCompany ?? {}) };
    this.partyBalancesByCompany = { ...(seed.partyBalancesByCompany ?? {}) };
    this.vouchersByCompany = { ...(seed.vouchersByCompany ?? {}) };
    this.accountEntriesByCompany = { ...(seed.accountEntriesByCompany ?? {}) };
    this.auditLogsByCompany = { ...(seed.auditLogsByCompany ?? {}) };
    this.deadLettersByCompany = { ...(seed.deadLettersByCompany ?? {}) };
    this.projectionFailuresByCompany = { ...(seed.projectionFailuresByCompany ?? {}) };
    this.etaSettingsByCompany = { ...(seed.etaSettingsByCompany ?? {}) };
    this.etaDocumentsByCompany = { ...(seed.etaDocumentsByCompany ?? {}) };
  }

  observeSession(onSession: (session: AdminUserSession | null) => void): () => void {
    this.sessionListener = onSession;
    queueMicrotask(() => onSession(this.currentSession));
    return () => {
      if (this.sessionListener === onSession) {
        this.sessionListener = undefined;
      }
    };
  }

  emitSession(session: AdminUserSession | null): void {
    this.currentSession = session;
    this.sessionListener?.(session);
  }

  async signInWithEmail(email: string, password: string): Promise<AdminUserSession> {
    this.signInWithEmailSpy(email, password);
    const session = this.currentSession ?? {
      uid: 'user-1',
      email,
      displayName: 'عمر فتح الله',
      claims: DEFAULT_ADMIN_CLAIMS,
    };
    this.currentSession = session;
    return session;
  }

  async signOut(): Promise<void> {
    this.signOutSpy();
    this.currentSession = null;
  }

  async refreshSessionClaims(forceRefresh: boolean): Promise<AdminClaims | null> {
    this.refreshSessionClaimsSpy(forceRefresh);
    return this.currentSession?.claims ?? null;
  }

  async getUserProfile(): Promise<UserProfileDoc | null> {
    return this.profile;
  }

  async listUserMemberships(): Promise<readonly CompanyMembership[]> {
    return this.memberships;
  }

  async listAllCompanies(): Promise<readonly CompanySummary[]> {
    return Object.values(this.companies);
  }

  async getCompany(companyId: string): Promise<CompanySummary | null> {
    return this.companies[companyId] ?? null;
  }

  async listCompanyModules(companyId: string): Promise<readonly CompanyModuleRecord[]> {
    return this.modulesByCompany[companyId] ?? [];
  }

  async getRole(companyId: string, roleId: string): Promise<RoleSummary | null> {
    const roles = this.rolesByCompany[companyId] ?? [];
    return roles.find((r) => r.id === roleId) ?? null;
  }

  async getMemberBranchIds(
    companyId: string,
    memberId: string,
  ): Promise<readonly string[] | null> {
    this.getMemberBranchIdsSpy(companyId, memberId);
    const compositeKey = `${companyId}/${memberId}`;
    if (compositeKey in this.memberBranchIds) {
      return this.memberBranchIds[compositeKey] ?? null;
    }
    return this.memberBranchIds[memberId] ?? null;
  }

  async listAccessibleBranches(
    companyId: string,
    branchScope: readonly string[],
  ): Promise<readonly BranchSummary[]> {
    this.listAccessibleBranchesSpy(companyId, branchScope);
    const all = this.branchesByCompany[companyId] ?? [];
    if (branchScope.length === 0) {
      return all;
    }
    return all.filter((branch) => branchScope.includes(branch.id));
  }

  async callRefreshClaims(companyId?: string): Promise<AdminClaims> {
    this.callRefreshClaimsSpy(companyId);
    const nextClaims =
      (companyId ? this.claimsByCompany[companyId] : undefined) ?? {
        ...DEFAULT_ADMIN_CLAIMS,
        cid: companyId ?? this.currentSession?.claims.cid,
      };
    if (this.currentSession) {
      this.currentSession = {
        ...this.currentSession,
        claims: nextClaims,
      };
    }
    return nextClaims;
  }

  async listMembers(companyId: string): Promise<readonly MemberSummary[]> {
    return this.membersByCompany[companyId] ?? [];
  }

  async listRoles(companyId: string): Promise<readonly RoleSummary[]> {
    return this.rolesByCompany[companyId] ?? [];
  }

  async listCategories(companyId: string): Promise<readonly CategorySummary[]> {
    return this.categoriesByCompany[companyId] ?? [];
  }

  async listUnits(companyId: string): Promise<readonly UnitSummary[]> {
    return this.unitsByCompany[companyId] ?? [];
  }

  async listProducts(companyId: string): Promise<readonly ProductSummary[]> {
    return this.productsByCompany[companyId] ?? [];
  }

  async listProductBarcodes(companyId: string): Promise<readonly ProductBarcodeSummary[]> {
    return this.barcodesByCompany[companyId] ?? [];
  }

  async listBranchProductPrices(
    companyId: string,
  ): Promise<readonly ProductBranchPriceSummary[]> {
    return this.branchPricesByCompany[companyId] ?? [];
  }

  async listDevices(companyId: string): Promise<readonly DeviceSummary[]> {
    return this.devicesByCompany[companyId] ?? [];
  }

  async listStockLevels(
    companyId: string,
    branchScope: readonly string[] | null,
  ): Promise<readonly StockLevelRecord[]> {
    this.listStockLevelsSpy(companyId, branchScope);
    const all = this.stockLevelsByCompany[companyId] ?? [];
    if (!branchScope || branchScope.length === 0) {
      return all;
    }
    const allowed = new Set(branchScope);
    return all.filter((row) => allowed.has(row.branchId));
  }

  async listStockAlerts(
    companyId: string,
    branchScope: readonly string[] | null,
  ): Promise<readonly StockAlertSummary[]> {
    const all = this.stockAlertsByCompany[companyId] ?? [];
    if (!branchScope || branchScope.length === 0) {
      return all;
    }
    const allowed = new Set(branchScope);
    return all.filter((row) => allowed.has(row.branchId));
  }

  async listDailySummaries(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<readonly DailySummaryRecord[]> {
    this.listDailySummariesSpy(companyId, branchScope, options);
    const fromDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.fromBusinessDay
        : options.toBusinessDay;
    const toDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.toBusinessDay
        : options.fromBusinessDay;
    const maxDocs = Math.max(1, Math.min(500, Math.trunc(options.maxDocs ?? 300)));
    const allowed =
      branchScope && branchScope.length > 0 ? new Set(branchScope) : null;
    return (this.dailySummariesByCompany[companyId] ?? [])
      .filter((item) => {
        if (allowed && !allowed.has(item.branchId)) {
          return false;
        }
        return item.businessDay >= fromDay && item.businessDay <= toDay;
      })
      .sort(
        (a, b) =>
          b.businessDay.localeCompare(a.businessDay) ||
          a.branchId.localeCompare(b.branchId),
      )
      .slice(0, maxDocs);
  }

  async listDailyProductSales(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<DailyProductSalesPageResult> {
    this.listDailyProductSalesSpy(companyId, branchScope, options);
    const fromDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.fromBusinessDay
        : options.toBusinessDay;
    const toDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.toBusinessDay
        : options.fromBusinessDay;
    const hardCap = Math.max(1, Math.min(20_000, Math.trunc(options.maxDocs ?? 10_000)));
    const allowed =
      branchScope && branchScope.length > 0 ? new Set(branchScope) : null;
    const matched = (this.dailyProductSalesByCompany[companyId] ?? []).filter((item) => {
      if (allowed && !allowed.has(item.branchId)) {
        return false;
      }
      return item.businessDay >= fromDay && item.businessDay <= toDay;
    });
    return {
      items: matched.slice(0, hardCap),
      truncated: matched.length > hardCap,
    };
  }

  async listExpenseCategories(companyId: string): Promise<readonly ExpenseCategorySummary[]> {
    return this.expenseCategoriesByCompany[companyId] ?? [];
  }

  async listExpenses(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<readonly ExpenseRecordSummary[]> {
    this.listExpensesSpy(companyId, branchScope, options);
    const fromDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.fromBusinessDay
        : options.toBusinessDay;
    const toDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.toBusinessDay
        : options.fromBusinessDay;
    const maxDocs = Math.max(1, Math.min(500, Math.trunc(options.maxDocs ?? 300)));
    const allowed =
      branchScope && branchScope.length > 0 ? new Set(branchScope) : null;
    return (this.expensesByCompany[companyId] ?? [])
      .filter((item) => {
        if (allowed && !allowed.has(item.branchId)) {
          return false;
        }
        return item.businessDay >= fromDay && item.businessDay <= toDay;
      })
      .sort(
        (a, b) =>
          b.businessDay.localeCompare(a.businessDay) ||
          b.deviceTime - a.deviceTime ||
          b.id.localeCompare(a.id),
      )
      .slice(0, maxDocs);
  }

  async upsertMaster(request: UpsertMasterRequest): Promise<UpsertMasterResult> {
    this.upsertMasterSpy(request);
    return {
      collection: request.collection,
      id: request.id,
      revision: (request.expectedRevision ?? 0) + 1,
      deleted: request.delete === true,
    };
  }

  async upsertMember(request: UpsertMemberRequest): Promise<UpsertMemberResult> {
    this.upsertMemberSpy(request);
    return {
      memberId: request.memberId ?? '01JMEMNEW00000000000000001',
      companyId: this.currentSession?.claims.cid ?? 'comp-1',
      roleId: request.roleId,
      status: request.status,
      permissionsVersion: 2,
      claimsApplied: Boolean(request.uid),
    };
  }

  async upsertRole(request: UpsertRoleRequest): Promise<UpsertRoleResult> {
    this.upsertRoleSpy(request);
    return {
      roleId: request.roleId ?? '01JROLENEW0000000000000001',
      name: request.name,
      isSystem: false,
      permissions: [...(request.permissions ?? [])],
      maxDiscountBp: request.maxDiscountBp ?? 0,
      revision: 1,
      permissionsVersion: 2,
    };
  }

  async activateDevice(request: ActivateDeviceRequest): Promise<ActivateDeviceResult> {
    this.activateDeviceSpy(request);
    return {
      deviceId: '01JDEVNEW00000000000000001',
      deviceUid: 'device_01JDEVNEW00000000000000001',
      companyId: this.currentSession?.claims.cid ?? 'comp-1',
      branchId: request.branchId,
      invoicePrefix: 'DEV-01',
      activationCode: request.activationCode ?? 'MINTED_CODE_1234567890',
    };
  }

  async revokeDevice(request: RevokeDeviceRequest): Promise<RevokeDeviceResult> {
    this.revokeDeviceSpy(request);
    return {
      deviceId: request.deviceId,
      companyId: this.currentSession?.claims.cid ?? 'comp-1',
      status: 'revoked',
      immediateLockout: request.immediateLockout,
    };
  }

  async listCustomers(companyId: string): Promise<readonly CustomerSummary[]> {
    return this.customersByCompany[companyId] ?? [];
  }

  async listSuppliers(companyId: string): Promise<readonly SupplierSummary[]> {
    return this.suppliersByCompany[companyId] ?? [];
  }

  async listPartyBalances(companyId: string): Promise<readonly PartyBalanceSummary[]> {
    return this.partyBalancesByCompany[companyId] ?? [];
  }

  async listVouchers(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<PagedListResult<VoucherSummary>> {
    const fromDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.fromBusinessDay
        : options.toBusinessDay;
    const toDay =
      options.fromBusinessDay <= options.toBusinessDay
        ? options.toBusinessDay
        : options.fromBusinessDay;
    const cap = Math.max(1, Math.min(5000, Math.trunc(options.maxDocs ?? 2000)));
    const allowed =
      branchScope && branchScope.length > 0 ? new Set(branchScope) : null;
    const matched = (this.vouchersByCompany[companyId] ?? []).filter((v) => {
      if (allowed && v.branchId && !allowed.has(v.branchId)) {
        return false;
      }
      return v.businessDay >= fromDay && v.businessDay <= toDay;
    });
    return { items: matched.slice(0, cap), truncated: matched.length > cap };
  }

  async listAccountEntries(
    companyId: string,
    branchScope: readonly string[] | null,
    maxDocs = 5000,
  ): Promise<PagedListResult<AccountEntrySummary>> {
    const cap = Math.max(1, Math.min(10_000, Math.trunc(maxDocs)));
    const allowed =
      branchScope && branchScope.length > 0 ? new Set(branchScope) : null;
    const matched = (this.accountEntriesByCompany[companyId] ?? []).filter((e) => {
      if (allowed && e.branchId && !allowed.has(e.branchId)) {
        return false;
      }
      return true;
    });
    return { items: matched.slice(0, cap), truncated: matched.length > cap };
  }

  async listAuditLogs(
    companyId: string,
    maxDocs = 200,
  ): Promise<PagedListResult<AuditLogSummary>> {
    const all = this.auditLogsByCompany[companyId] ?? [];
    return { items: all.slice(0, maxDocs), truncated: all.length > maxDocs };
  }

  async listDeadLetters(
    companyId: string,
    maxDocs = 200,
  ): Promise<PagedListResult<DeadLetterSummary>> {
    const all = this.deadLettersByCompany[companyId] ?? [];
    return { items: all.slice(0, maxDocs), truncated: all.length > maxDocs };
  }

  async listProjectionFailures(
    companyId: string,
    maxDocs = 200,
  ): Promise<PagedListResult<ProjectionFailureSummary>> {
    const all = this.projectionFailuresByCompany[companyId] ?? [];
    return { items: all.slice(0, maxDocs), truncated: all.length > maxDocs };
  }

  async setCompanyModules(
    request: SetCompanyModulesRequest,
  ): Promise<SetCompanyModulesResult> {
    this.setCompanyModulesSpy(request);
    const enabled = new Set(request.modules);
    const current = this.modulesByCompany[request.companyId] ?? [];
    const existingIds = new Set(current.map((m) => m.id));
    const nextList: CompanyModuleRecord[] = current.map((m) => ({
      ...m,
      enabled: enabled.has(m.id),
      revision: m.revision + 1,
    }));
    for (const modId of request.modules) {
      if (!existingIds.has(modId)) {
        nextList.push({
          id: modId,
          companyId: request.companyId,
          enabled: true,
          revision: 1,
          updatedAtMs: Date.now(),
        });
      }
    }
    this.modulesByCompany[request.companyId] = nextList;
    return {
      companyId: request.companyId,
      modules: [...request.modules].sort(),
      permissionsVersion: (this.companies[request.companyId]?.permissionsVersion ?? 1) + 1,
      refreshedUsers: 2,
    };
  }

  async resolveDeadLetter(
    request: ResolveDeadLetterRequest,
  ): Promise<ResolveDeadLetterResult> {
    this.resolveDeadLetterSpy(request);
    const cid = request.companyId ?? this.currentSession?.claims.cid ?? 'comp-1';
    const current = this.deadLettersByCompany[cid] ?? [];
    let alreadyResolved = false;
    this.deadLettersByCompany[cid] = current.map((item) => {
      if (item.id !== request.deadLetterId) return item;
      alreadyResolved = item.status === 'resolved';
      return {
        ...item,
        status: 'resolved',
        resolutionNote: request.resolutionNote ?? item.resolutionNote,
        resolvedAtMs: Date.now(),
      };
    });
    return {
      companyId: cid,
      deadLetterId: request.deadLetterId,
      status: 'resolved',
      alreadyResolved,
    };
  }

  async retryProjectionFailure(
    request: RetryProjectionFailureRequest,
  ): Promise<RetryProjectionFailureResult> {
    this.retryProjectionFailureSpy(request);
    const cid = request.companyId ?? this.currentSession?.claims.cid ?? 'comp-1';
    const current = this.projectionFailuresByCompany[cid] ?? [];
    this.projectionFailuresByCompany[cid] = current.map((item) => {
      if (item.id !== request.failureId) return item;
      return {
        ...item,
        status: 'resolved',
        manualRetries: item.manualRetries + (request.action === 'retry' ? 1 : 0),
        resolutionNote:
          request.note ??
          (request.action === 'dismiss' ? 'dismissed_by_admin' : 'retried_by_admin'),
        resolvedAtMs: Date.now(),
      };
    });
    return {
      companyId: cid,
      failureId: request.failureId,
      status: 'resolved',
      resolved: true,
      outcome: request.action === 'dismiss' ? 'dismissed' : 'applied',
      errorMessage: null,
    };
  }

  async getEtaSettings(companyId: string): Promise<EtaSettingsSummary | null> {
    return this.etaSettingsByCompany[companyId] ?? null;
  }

  async listEtaDocuments(
    companyId: string,
    branchScope: readonly string[] | null,
    maxDocs = 200,
  ): Promise<PagedListResult<EtaDocumentSummary>> {
    const allowed =
      branchScope && branchScope.length > 0 ? new Set(branchScope) : null;
    const all = (this.etaDocumentsByCompany[companyId] ?? []).filter((d) =>
      allowed ? allowed.has(d.branchId) : true,
    );
    return { items: all.slice(0, maxDocs), truncated: all.length > maxDocs };
  }

  async upsertEtaSettings(
    request: UpsertEtaSettingsRequest,
  ): Promise<UpsertEtaSettingsResult> {
    this.upsertEtaSettingsSpy(request);
    const cid = request.companyId ?? this.currentSession?.claims.cid ?? 'comp-1';
    const prev = this.etaSettingsByCompany[cid];
    const nextRev = (prev?.revision ?? 0) + 1;
    const mergedSerials: Record<string, EtaPosSerialConfig> = {};
    for (const [devId, cfg] of Object.entries(request.posSerials)) {
      const old = prev?.posSerials[devId];
      mergedSerials[devId] = {
        ...cfg,
        lastSubmittedUuid: old?.lastSubmittedUuid ?? '',
        lastSubmittedSeq: old?.lastSubmittedSeq ?? 0,
      };
    }
    this.etaSettingsByCompany[cid] = {
      companyId: cid,
      enabled: request.enabled,
      environment: request.environment,
      taxpayerRin: request.taxpayerRin,
      activityCode: request.activityCode,
      clientId: request.clientId,
      clientSecretRef: request.clientSecretRef,
      defaultItemType: request.defaultItemType,
      defaultTaxType: request.defaultTaxType,
      defaultTaxSubtype: request.defaultTaxSubtype,
      defaultUnitCode: request.defaultUnitCode,
      submissionDeadlineHours: request.submissionDeadlineHours,
      offlineWarningHours: request.offlineWarningHours,
      posSerials: mergedSerials,
      revision: nextRev,
      updatedAtMs: Date.now(),
    };
    return { companyId: cid, revision: nextRev, enabled: request.enabled };
  }

  async retryEtaDocument(
    request: RetryEtaDocumentRequest,
  ): Promise<RetryEtaDocumentResult> {
    this.retryEtaDocumentSpy(request);
    const cid = request.companyId ?? this.currentSession?.claims.cid ?? 'comp-1';
    const docs = this.etaDocumentsByCompany[cid] ?? [];
    let etaUuid: string | null = null;
    let qrUrl: string | null = null;
    this.etaDocumentsByCompany[cid] = docs.map((d) => {
      if (d.internalId !== request.internalId) return d;
      etaUuid = d.etaUuid;
      qrUrl = d.qrUrl;
      return { ...d, status: 'queued', errors: [], updatedAtMs: Date.now() };
    });
    return {
      companyId: cid,
      internalId: request.internalId,
      status: 'queued',
      etaUuid,
      qrUrl,
    };
  }
}
