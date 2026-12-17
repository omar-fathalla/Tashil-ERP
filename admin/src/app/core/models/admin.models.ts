export interface AdminClaims {
  readonly cid?: string;
  readonly mid?: string;
  readonly role?: string;
  readonly bids: readonly string[] | undefined;
  readonly mods: readonly string[];
  readonly pv?: number;
  readonly sa: boolean;
  readonly isDevice: boolean;
}

export interface AdminUserSession {
  readonly uid: string;
  readonly email: string | null;
  readonly displayName: string | null;
  readonly claims: AdminClaims;
}

export interface UserProfileDoc {
  readonly displayName?: string;
  readonly email?: string | null;
  readonly defaultCompanyId?: string;
}

export interface CompanyMembership {
  readonly companyId: string;
  readonly memberId: string;
  readonly companyName: string;
  readonly roleId: string;
  readonly status: string;
}

export interface CompanySummary {
  readonly id: string;
  readonly code: string;
  readonly legalName: string;
  readonly tradeName: string;
  readonly status: string;
  readonly pricesIncludeVat: boolean;
  readonly defaultVatRateBp: number;
  readonly maxOfflineHours: number;
  readonly permissionsVersion: number;
  readonly taxRegistrationNo?: string | null;
  readonly commercialRegisterNo?: string | null;
  readonly receiptHeader?: string | null;
  readonly receiptFooter?: string | null;
  readonly revision?: number;
}

export interface AddressData {
  readonly country?: string;
  readonly governorate?: string;
  readonly regionCity?: string;
  readonly street?: string;
  readonly buildingNumber?: string;
}

export interface BranchSummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly code: string;
  readonly kind: 'store' | 'warehouse' | string;
  readonly isActive: boolean;
  readonly address: AddressData | null;
  readonly phone?: string | null;
  readonly etaBranchId?: string | null;
  readonly revision?: number;
}

export interface MemberSummary {
  readonly id: string;
  readonly companyId: string;
  readonly uid: string | null;
  readonly displayName: string;
  readonly phone: string | null;
  readonly roleId: string;
  readonly branchIds: readonly string[];
  readonly status: 'active' | 'invited' | 'disabled' | string;
  readonly hasPin: boolean;
  readonly revision: number;
}

export interface RoleSummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly nameEn: string | null;
  readonly isSystem: boolean;
  readonly permissions: readonly string[];
  readonly maxDiscountBp: number;
  readonly revision: number;
}

export interface CategorySummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly parentId: string | null;
  readonly sortOrder: number;
  readonly isActive: boolean;
  readonly revision: number;
}

export interface UnitSummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly etaUnitCode: string | null;
  readonly decimals: number;
  readonly revision: number;
}

export interface ProductUnitOption {
  readonly id: string;
  readonly name: string;
  readonly factorMilli: number;
  readonly sellingPrice: number | null;
  readonly isDefaultSale: boolean;
  readonly isDefaultPurchase: boolean;
}

export interface ProductSummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly nameEn: string | null;
  readonly categoryId: string | null;
  readonly baseUnitId: string;
  readonly sku: string | null;
  readonly sellingPrice: number;
  readonly costPrice?: number;
  readonly createdAtMs?: number;
  readonly vatRateBp: number | null;
  readonly etaItemType: string | null;
  readonly etaItemCode: string | null;
  readonly etaTaxType: string | null;
  readonly etaTaxSubtype: string | null;
  readonly minStockMilli: number;
  readonly trackStock: boolean;
  readonly allowNegativeStock: boolean;
  readonly isWeighed: boolean;
  readonly isActive: boolean;
  readonly units: readonly ProductUnitOption[];
  readonly revision: number;
}

export interface DeviceSummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly label: string;
  readonly serialNo: string | null;
  readonly invoicePrefix: string;
  readonly status: 'active' | 'revoked' | 'failed' | string;
  readonly revokeReason: string | null;
  readonly immediateLockout: boolean;
  readonly lastPushAtMs?: number | null;
  readonly lastAckedSeq?: number;
  readonly outboxPendingCount?: number;
  readonly clockSkew?: boolean;
  readonly updatedAtMs?: number | null;
  readonly revision: number;
}

export interface ActivateDeviceRequest {
  readonly branchId: string;
  readonly label: string;
  readonly serialNo?: string;
  readonly activationCode?: string;
}

export interface ActivateDeviceResult {
  readonly deviceId: string;
  readonly deviceUid: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly invoicePrefix: string;
  readonly activationCode: string;
}

export interface RevokeDeviceRequest {
  readonly deviceId: string;
  readonly reason: string;
  readonly immediateLockout: boolean;
}

export interface RevokeDeviceResult {
  readonly deviceId: string;
  readonly companyId: string;
  readonly status: string;
  readonly immediateLockout: boolean;
}

export interface ProductBarcodeSummary {
  readonly barcode: string;
  readonly productId: string;
  readonly productUnitId: string | null;
  readonly revision: number;
}

export interface ProductBranchPriceSummary {
  readonly id: string;
  readonly branchId: string;
  readonly productId: string;
  readonly productUnitId: string | null;
  readonly sellingPrice: number;
  readonly revision: number;
}

export interface StockLevelRecord {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly productId: string;
  readonly quantityMilli: number;
  readonly lastSaleAtMs: number | null;
  readonly oversold: boolean;
  readonly revision: number;
}

export interface DailyPaymentBreakdown {
  readonly cash: number;
  readonly card: number;
  readonly wallet: number;
  readonly credit: number;
}

/**
 * Server-projected daily sales summary (`companies/{cid}/dailySummaries/{branchId}_{yyyyMMdd}`).
 * Note: `returnsCount` and `returnsTotal` include both full voids (`voidsCount`/`voidsTotal`)
 * and partial returns (`partialReturnsCount`/`partialReturnsTotal`); never double-subtract.
 */
export interface DailySummaryRecord {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly businessDay: string;
  readonly day: string;
  readonly salesCount: number;
  readonly returnsCount: number;
  readonly voidsCount: number;
  readonly partialReturnsCount: number;
  readonly grossTotal: number;
  readonly discountsTotal: number;
  readonly taxTotal: number;
  readonly salesTotal: number;
  readonly returnsTotal: number;
  readonly voidsTotal: number;
  readonly partialReturnsTotal: number;
  readonly netSalesTotal: number;
  readonly netRevenueExVat: number;
  readonly costTotal: number;
  readonly grossProfit: number;
  readonly expensesTotal: number;
  readonly netProfit: number;
  readonly byPayment: DailyPaymentBreakdown;
  readonly revision: number;
}

export interface DailyProductSalesRecord {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly businessDay: string;
  readonly day: string;
  readonly productId: string;
  readonly productName: string;
  readonly soldQuantityMilli: number;
  readonly returnedQuantityMilli: number;
  readonly netQuantityMilli: number;
  readonly salesLineCount: number;
  readonly returnsLineCount: number;
  readonly salesTotal: number;
  readonly returnsTotal: number;
  readonly netSalesTotal: number;
  readonly taxTotal: number;
  readonly netRevenueExVat: number;
  readonly costTotal: number;
  readonly grossProfit: number;
  readonly revision: number;
}

export interface ExpenseCategorySummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly isActive: boolean;
  readonly revision: number;
}

export interface ExpenseRecordSummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly expenseNo: string;
  readonly businessDay: string;
  readonly day: string;
  readonly categoryId: string;
  readonly categoryName: string;
  readonly source: 'drawer' | 'safe' | string;
  readonly shiftId: string | null;
  readonly amount: number;
  readonly note: string | null;
  readonly voidOfId: string | null;
  readonly cashierName: string;
  readonly deviceTime: number;
}

export interface CompanyModuleRecord {
  readonly id: string;
  readonly companyId: string;
  readonly enabled: boolean;
  readonly revision: number;
  readonly updatedAtMs: number | null;
}

export interface ModuleDefinition {
  readonly id: string;
  readonly label: string;
  readonly description: string;
  readonly alwaysEnabled: boolean;
  readonly dependencies: readonly string[];
}

export const MODULE_CATALOG: readonly ModuleDefinition[] = [
  {
    id: 'core',
    label: 'النواة الأساسية',
    description: 'الشركة والفروع والأدوار والمستخدمين',
    alwaysEnabled: true,
    dependencies: [],
  },
  {
    id: 'sync_admin',
    label: 'المزامنة والإدارة',
    description: 'إدارة الأجهزة وسجلات المزامنة',
    alwaysEnabled: true,
    dependencies: [],
  },
  {
    id: 'products',
    label: 'المنتجات والأسعار',
    description: 'الأصناف والباركود وأسعار الفروع',
    alwaysEnabled: false,
    dependencies: [],
  },
  {
    id: 'inventory',
    label: 'المخزون',
    description: 'الأرصدة والتسويات والتحويلات والجرد',
    alwaysEnabled: false,
    dependencies: ['products'],
  },
  {
    id: 'cash_shifts',
    label: 'الورديات والخزنة',
    description: 'فتح وإغلاق الوردية وحركات النقدية',
    alwaysEnabled: false,
    dependencies: [],
  },
  {
    id: 'pos',
    label: 'نقطة البيع (POS)',
    description: 'فواتير البيع والمرتجعات والعروض',
    alwaysEnabled: false,
    dependencies: ['products', 'inventory', 'cash_shifts'],
  },
  {
    id: 'parties',
    label: 'العملاء والموردون',
    description: 'دليل العملاء والموردين وأرصدتهم',
    alwaysEnabled: false,
    dependencies: [],
  },
  {
    id: 'receiving',
    label: 'المشتريات والاستلام',
    description: 'فواتير الشراء ومرتجعات الموردين',
    alwaysEnabled: false,
    dependencies: ['products', 'inventory', 'parties'],
  },
  {
    id: 'credit',
    label: 'الآجل والتحصيل',
    description: 'سندات القبض والصرف وكشوف الحساب',
    alwaysEnabled: false,
    dependencies: ['parties'],
  },
  {
    id: 'expenses',
    label: 'المصروفات',
    description: 'تصنيفات وتسجيل المصروفات اليومية',
    alwaysEnabled: false,
    dependencies: [],
  },
  {
    id: 'reports',
    label: 'التقارير والتحليلات',
    description: 'ملخصات المبيعات والأرباح والأكثر مبيعًا',
    alwaysEnabled: false,
    dependencies: [],
  },
  {
    id: 'eta',
    label: 'الإيصال الإلكتروني (ETA)',
    description: 'الربط مع منظومة الضرائب المصرية',
    alwaysEnabled: false,
    dependencies: ['pos'],
  },
];

export interface SetCompanyModulesRequest {
  readonly companyId: string;
  readonly modules: readonly string[];
}

export interface SetCompanyModulesResult {
  readonly companyId: string;
  readonly modules: readonly string[];
  readonly permissionsVersion: number;
  readonly refreshedUsers: number;
}

export interface StockAlertSummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly productId: string;
  readonly kind: string;
  readonly quantityMilli: number;
  readonly status: 'open' | 'resolved' | string;
  readonly triggeredAtMs: number | null;
  readonly resolvedAtMs: number | null;
}

export interface CustomerSummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly phone: string | null;
  readonly creditLimit: number;
  readonly isActive: boolean;
  readonly isDefaultCash: boolean;
  readonly revision: number;
}

export interface SupplierSummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly phone: string | null;
  readonly isActive: boolean;
  readonly revision: number;
}

export interface PartyBalanceSummary {
  readonly id: string;
  readonly companyId: string;
  readonly partyType: 'customer' | 'supplier';
  readonly partyId: string;
  readonly balance: number;
  readonly revision: number;
  readonly updatedAtMs: number | null;
}

export interface VoucherSummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string | null;
  readonly voucherNo: string;
  readonly voucherType: 'receipt' | 'payment' | string;
  readonly partyType: 'customer' | 'supplier' | string;
  readonly partyId: string;
  readonly partyName: string;
  readonly method: string;
  readonly amount: number;
  readonly businessDay: string;
  readonly day: string;
  readonly note: string | null;
  readonly voidOfId: string | null;
  readonly deviceTime: number;
}

export interface AccountEntrySummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string | null;
  readonly partyType: 'customer' | 'supplier';
  readonly partyId: string;
  readonly debit: number;
  readonly credit: number;
  readonly sourceType: string;
  readonly sourceId: string;
  readonly businessDay: string;
  readonly occurredAtMs: number;
}

export interface AuditLogSummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string | null;
  readonly action: string;
  readonly targetType: string;
  readonly targetId: string;
  readonly actorMemberId: string;
  readonly details: Readonly<Record<string, unknown>> | null;
  readonly createdAtMs: number | null;
}

export interface DeadLetterSummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string | null;
  readonly deviceId: string;
  readonly seq: number;
  readonly collection: string;
  readonly docId: string;
  readonly reason: string;
  readonly status: 'open' | 'resolved';
  readonly resolutionNote: string | null;
  readonly resolvedBy: string | null;
  readonly deviceTimeMs: number | null;
  readonly createdAtMs: number | null;
  readonly resolvedAtMs: number | null;
}

export interface ProjectionFailureSummary {
  readonly id: string;
  readonly companyId: string;
  readonly branchId: string | null;
  readonly collection: string;
  readonly docId: string;
  readonly deviceId: string | null;
  readonly deviceSeq: number | null;
  readonly errorKind: string;
  readonly errorMessage: string;
  readonly status: 'failed' | 'resolved';
  readonly attempts: number;
  readonly manualRetries: number;
  readonly resolutionNote: string | null;
  readonly firstFailedAtMs: number | null;
  readonly lastFailedAtMs: number | null;
  readonly resolvedAtMs: number | null;
}

export interface ResolveDeadLetterRequest {
  readonly companyId?: string;
  readonly deadLetterId: string;
  readonly resolutionNote?: string;
}

export interface ResolveDeadLetterResult {
  readonly companyId: string;
  readonly deadLetterId: string;
  readonly status: 'resolved';
  readonly alreadyResolved: boolean;
}

export interface RetryProjectionFailureRequest {
  readonly companyId?: string;
  readonly failureId: string;
  readonly action: 'retry' | 'dismiss';
  readonly note?: string;
}

export interface RetryProjectionFailureResult {
  readonly companyId: string;
  readonly failureId: string;
  readonly status: 'resolved' | 'failed';
  readonly resolved: boolean;
  readonly outcome: string;
  readonly errorMessage: string | null;
}

export interface EtaPosSerialConfig {
  readonly serialNo: string;
  readonly osVersion: string;
  readonly modelFramework: string;
  readonly presharedKeyRef: string;
  readonly lastSubmittedUuid: string;
  readonly lastSubmittedSeq: number;
}

export interface EtaSettingsSummary {
  readonly companyId: string;
  readonly enabled: boolean;
  readonly environment: 'preprod' | 'prod';
  readonly taxpayerRin: string;
  readonly activityCode: string;
  readonly clientId: string;
  readonly clientSecretRef: string;
  readonly defaultItemType: 'EGS' | 'GS1';
  readonly defaultTaxType: string;
  readonly defaultTaxSubtype: string;
  readonly defaultUnitCode: string;
  readonly submissionDeadlineHours: number;
  readonly offlineWarningHours: number;
  readonly posSerials: Readonly<Record<string, EtaPosSerialConfig>>;
  readonly revision: number;
  readonly updatedAtMs: number | null;
}

export interface EtaDocumentError {
  readonly code: string;
  readonly message: string;
  readonly target: string;
}

export interface EtaDocumentSummary {
  readonly id: string;
  readonly internalId: string;
  readonly companyId: string;
  readonly branchId: string;
  readonly deviceId: string;
  readonly deviceSeq: number;
  readonly receiptNumber: string;
  readonly docType: 'receipt' | 'return_receipt' | string;
  readonly etaReceiptType: 's' | 'r' | 'RWR' | string;
  readonly dateTimeIssuedUtc: string;
  readonly issuedAtMs: number | null;
  readonly etaUuid: string | null;
  readonly qrUrl: string | null;
  readonly submissionId: string | null;
  readonly status: 'queued' | 'submitting' | 'submitted' | 'valid' | 'invalid' | string;
  readonly errors: readonly EtaDocumentError[];
  readonly attempts: number;
  readonly updatedAtMs: number | null;
}

export interface UpsertEtaSettingsRequest {
  readonly companyId?: string;
  readonly enabled: boolean;
  readonly environment: 'preprod' | 'prod';
  readonly taxpayerRin: string;
  readonly activityCode: string;
  readonly clientId: string;
  readonly clientSecretRef: string;
  readonly defaultItemType: 'EGS' | 'GS1';
  readonly defaultTaxType: string;
  readonly defaultTaxSubtype: string;
  readonly defaultUnitCode: string;
  readonly submissionDeadlineHours: number;
  readonly offlineWarningHours: number;
  readonly posSerials: Readonly<
    Record<
      string,
      {
        readonly serialNo: string;
        readonly osVersion: string;
        readonly modelFramework: string;
        readonly presharedKeyRef: string;
      }
    >
  >;
}

export interface UpsertEtaSettingsResult {
  readonly companyId: string;
  readonly revision: number;
  readonly enabled: boolean;
}

export interface RetryEtaDocumentRequest {
  readonly companyId?: string;
  readonly internalId: string;
  readonly forceTokenRefresh?: boolean;
}

export interface RetryEtaDocumentResult {
  readonly companyId: string;
  readonly internalId: string;
  readonly status: string;
  readonly etaUuid: string | null;
  readonly qrUrl: string | null;
}

export type MasterCollectionName =
  | 'company'
  | 'branches'
  | 'categories'
  | 'units'
  | 'products'
  | 'productBarcodes'
  | 'productBranchPrices'
  | 'expenseCategories';

export interface UpsertMasterRequest {
  readonly collection: MasterCollectionName;
  readonly id: string;
  readonly data?: Readonly<Record<string, unknown>>;
  readonly expectedRevision?: number;
  readonly delete?: boolean;
}

export interface UpsertMasterResult {
  readonly collection: MasterCollectionName;
  readonly id: string;
  readonly revision: number;
  readonly deleted: boolean;
}

export interface UpsertMemberRequest {
  readonly memberId?: string;
  readonly displayName: string;
  readonly phone?: string | null;
  readonly uid?: string | null;
  readonly roleId: string;
  readonly branchIds: readonly string[];
  readonly pin?: string;
  readonly status: 'invited' | 'active' | 'disabled';
}

export interface UpsertMemberResult {
  readonly memberId: string;
  readonly companyId: string;
  readonly roleId: string;
  readonly status: string;
  readonly permissionsVersion: number;
  readonly claimsApplied: boolean;
}

export interface UpsertRoleRequest {
  readonly roleId?: string;
  readonly name: string;
  readonly nameEn?: string | null;
  readonly permissions?: readonly string[];
  readonly maxDiscountBp?: number;
}

export interface UpsertRoleResult {
  readonly roleId: string;
  readonly name: string;
  readonly isSystem: boolean;
  readonly permissions: readonly string[];
  readonly maxDiscountBp: number;
  readonly revision: number;
  readonly permissionsVersion: number;
}

export interface PermissionDefinition {
  readonly id: string;
  readonly label: string;
  readonly group: string;
}

export const PERMISSION_CATALOG: readonly PermissionDefinition[] = [
  { id: 'admin.settings', label: 'إعدادات الشركة', group: 'الإدارة' },
  { id: 'admin.members', label: 'إدارة المستخدمين', group: 'الإدارة' },
  { id: 'admin.roles', label: 'إدارة الأدوار والصلاحيات', group: 'الإدارة' },
  { id: 'admin.branches', label: 'إدارة الفروع', group: 'الإدارة' },
  { id: 'admin.devices', label: 'إدارة الأجهزة', group: 'الإدارة' },
  { id: 'products.view', label: 'عرض المنتجات', group: 'المنتجات' },
  { id: 'products.edit', label: 'إضافة وتعديل المنتجات والتصنيفات والوحدات', group: 'المنتجات' },
  { id: 'products.price_change', label: 'تعديل أسعار الفروع', group: 'المنتجات' },
  { id: 'inventory.view', label: 'عرض المخزون', group: 'المخزون' },
  { id: 'inventory.adjust', label: 'تسوية المخزون', group: 'المخزون' },
  { id: 'inventory.transfer', label: 'التحويل بين الفروع', group: 'المخزون' },
  { id: 'inventory.count', label: 'جرد المخزون', group: 'المخزون' },
  { id: 'receiving.view', label: 'عرض فواتير المشتريات', group: 'المشتريات' },
  { id: 'receiving.create', label: 'تسجيل المشتريات', group: 'المشتريات' },
  { id: 'receiving.void', label: 'إلغاء فواتير المشتريات', group: 'المخزون' },
  { id: 'pos.sell', label: 'البيع في نقطة البيع', group: 'نقطة البيع' },
  { id: 'pos.discount', label: 'تطبيق الخصم', group: 'نقطة البيع' },
  { id: 'pos.price_override', label: 'تعديل السعر أثناء البيع', group: 'نقطة البيع' },
  { id: 'pos.refund', label: 'المرتجعات', group: 'نقطة البيع' },
  { id: 'pos.cancel', label: 'إلغاء الفواتير', group: 'نقطة البيع' },
  { id: 'shifts.open_close', label: 'فتح وإغلاق الوردية', group: 'الورديات' },
  { id: 'shifts.cash_in', label: 'توريد نقدية', group: 'الورديات' },
  { id: 'shifts.cash_out', label: 'صرف نقدية', group: 'الورديات' },
  { id: 'parties.view', label: 'عرض العملاء والموردين', group: 'الأطراف' },
  { id: 'parties.edit', label: 'تعديل العملاء والموردين', group: 'الأطراف' },
  { id: 'credit.sell_on_credit', label: 'البيع الآجل', group: 'الآجل' },
  { id: 'credit.collect', label: 'تحصيل الآجل', group: 'الآجل' },
  { id: 'credit.adjust_limit', label: 'تعديل حد الائتمان', group: 'الآجل' },
  { id: 'expenses.view', label: 'عرض المصروفات', group: 'المصروفات' },
  { id: 'expenses.create', label: 'تسجيل المصروفات', group: 'المصروفات' },
  { id: 'reports.view_sales', label: 'تقارير المبيعات', group: 'التقارير' },
  { id: 'reports.view_profit', label: 'تقارير الأرباح', group: 'التقارير' },
  { id: 'reports.export', label: 'تصدير التقارير', group: 'التقارير' },
  { id: 'eta.view', label: 'عرض الفواتير الإلكترونية', group: 'الفاتورة الإلكترونية' },
  { id: 'eta.submit', label: 'إرسال الفواتير لمصلحة الضرائب', group: 'الفاتورة الإلكترونية' },
];

function asOptionalString(value: unknown): string | undefined {
  return typeof value === 'string' && value.length > 0 ? value : undefined;
}

function asStringArray(value: unknown): readonly string[] {
  if (!Array.isArray(value)) {
    return [];
  }
  return value.filter((item): item is string => typeof item === 'string');
}

export function parseAdminClaims(raw: Record<string, unknown>): AdminClaims {
  const role = asOptionalString(raw['role']);
  const bids = Array.isArray(raw['bids']) ? asStringArray(raw['bids']) : undefined;

  return {
    cid: asOptionalString(raw['cid']),
    mid: asOptionalString(raw['mid']),
    role,
    bids,
    mods: asStringArray(raw['mods']),
    pv: typeof raw['pv'] === 'number' ? raw['pv'] : undefined,
    sa: raw['sa'] === true,
    isDevice: role === 'device',
  };
}

export const ROLE_LABELS_AR: Readonly<Record<string, string>> = {
  owner: 'مالك الشركة',
  manager: 'مدير',
  accountant: 'محاسب',
  cashier: 'كاشير',
  storekeeper: 'أمين مخزن',
};

export function formatRoleLabel(roleId: string | undefined): string {
  if (!roleId) {
    return 'عضو فريق';
  }
  return ROLE_LABELS_AR[roleId] ?? roleId;
}
