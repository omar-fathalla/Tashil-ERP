import { inject, InjectionToken } from '@angular/core';
import {
  Auth,
  getIdTokenResult,
  onIdTokenChanged,
  signInWithEmailAndPassword,
  signOut as firebaseSignOut,
  User,
} from '@angular/fire/auth';
import {
  collection,
  doc,
  Firestore,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  QueryConstraint,
  QueryDocumentSnapshot,
  startAfter,
  where,
} from '@angular/fire/firestore';
import { Functions, httpsCallable } from '@angular/fire/functions';
import {
  AccountEntrySummary,
  ActivateDeviceRequest,
  ActivateDeviceResult,
  AddressData,
  AdminClaims,
  AdminUserSession,
  AuditLogSummary,
  BranchSummary,
  CategorySummary,
  CompanyMembership,
  CompanyModuleRecord,
  CompanySummary,
  CustomerSummary,
  DailyPaymentBreakdown,
  DailyProductSalesRecord,
  DailySummaryRecord,
  DeadLetterSummary,
  DeviceSummary,
  EtaDocumentError,
  EtaDocumentSummary,
  EtaPosSerialConfig,
  EtaSettingsSummary,
  ExpenseCategorySummary,
  ExpenseRecordSummary,
  MemberSummary,
  parseAdminClaims,
  PartyBalanceSummary,
  ProductBarcodeSummary,
  ProductBranchPriceSummary,
  ProductSummary,
  ProductUnitOption,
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
} from '../models/admin.models';

export interface DailySummariesQueryOptions {
  /** Inclusive lower bound `yyyyMMdd` (Africa/Cairo). */
  readonly fromBusinessDay: string;
  /** Inclusive upper bound `yyyyMMdd` (Africa/Cairo). */
  readonly toBusinessDay: string;
  /** Upper limit per Firestore query (defaults to 300). */
  readonly maxDocs?: number;
}

export interface DailyProductSalesPageResult {
  readonly items: readonly DailyProductSalesRecord[];
  /** True when the range exceeded the hard query safety cap and results are partial. */
  readonly truncated: boolean;
}

export interface PagedListResult<T> {
  readonly items: readonly T[];
  readonly truncated: boolean;
}

export interface FirebaseGateway {
  observeSession(onSession: (session: AdminUserSession | null) => void): () => void;
  signInWithEmail(email: string, password: string): Promise<AdminUserSession>;
  signOut(): Promise<void>;
  refreshSessionClaims(forceRefresh: boolean): Promise<AdminClaims | null>;
  getUserProfile(uid: string): Promise<UserProfileDoc | null>;
  listUserMemberships(uid: string): Promise<readonly CompanyMembership[]>;
  listAllCompanies(): Promise<readonly CompanySummary[]>;
  getCompany(companyId: string): Promise<CompanySummary | null>;
  listCompanyModules(companyId: string): Promise<readonly CompanyModuleRecord[]>;
  getRole(companyId: string, roleId: string): Promise<RoleSummary | null>;
  getMemberBranchIds(companyId: string, memberId: string): Promise<readonly string[] | null>;
  listAccessibleBranches(
    companyId: string,
    branchScope: readonly string[],
  ): Promise<readonly BranchSummary[]>;
  callRefreshClaims(companyId?: string): Promise<AdminClaims>;

  listMembers(
    companyId: string,
    branchScope: readonly string[] | null,
    isPrivilegedCompanyWide: boolean,
  ): Promise<readonly MemberSummary[]>;
  listRoles(companyId: string): Promise<readonly RoleSummary[]>;
  listCategories(companyId: string): Promise<readonly CategorySummary[]>;
  listUnits(companyId: string): Promise<readonly UnitSummary[]>;
  listProducts(companyId: string): Promise<readonly ProductSummary[]>;
  listProductBarcodes(companyId: string): Promise<readonly ProductBarcodeSummary[]>;
  listBranchProductPrices(
    companyId: string,
    branchScope: readonly string[] | null,
  ): Promise<readonly ProductBranchPriceSummary[]>;
  listDevices(
    companyId: string,
    branchScope: readonly string[] | null,
  ): Promise<readonly DeviceSummary[]>;
  listStockLevels(
    companyId: string,
    branchScope: readonly string[] | null,
  ): Promise<readonly StockLevelRecord[]>;
  listStockAlerts(
    companyId: string,
    branchScope: readonly string[] | null,
  ): Promise<readonly StockAlertSummary[]>;
  listDailySummaries(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<readonly DailySummaryRecord[]>;
  listDailyProductSales(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<DailyProductSalesPageResult>;
  listExpenseCategories(companyId: string): Promise<readonly ExpenseCategorySummary[]>;
  listExpenses(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<readonly ExpenseRecordSummary[]>;
  listCustomers(companyId: string): Promise<readonly CustomerSummary[]>;
  listSuppliers(companyId: string): Promise<readonly SupplierSummary[]>;
  listPartyBalances(companyId: string): Promise<readonly PartyBalanceSummary[]>;
  listVouchers(
    companyId: string,
    branchScope: readonly string[] | null,
    options: DailySummariesQueryOptions,
  ): Promise<PagedListResult<VoucherSummary>>;
  listAccountEntries(
    companyId: string,
    branchScope: readonly string[] | null,
    maxDocs?: number,
  ): Promise<PagedListResult<AccountEntrySummary>>;
  listAuditLogs(companyId: string, maxDocs?: number): Promise<PagedListResult<AuditLogSummary>>;
  listDeadLetters(
    companyId: string,
    maxDocs?: number,
  ): Promise<PagedListResult<DeadLetterSummary>>;
  listProjectionFailures(
    companyId: string,
    maxDocs?: number,
  ): Promise<PagedListResult<ProjectionFailureSummary>>;
  getEtaSettings(companyId: string): Promise<EtaSettingsSummary | null>;
  listEtaDocuments(
    companyId: string,
    branchScope: readonly string[] | null,
    maxDocs?: number,
  ): Promise<PagedListResult<EtaDocumentSummary>>;

  upsertMaster(request: UpsertMasterRequest): Promise<UpsertMasterResult>;
  upsertMember(request: UpsertMemberRequest): Promise<UpsertMemberResult>;
  upsertRole(request: UpsertRoleRequest): Promise<UpsertRoleResult>;
  activateDevice(request: ActivateDeviceRequest): Promise<ActivateDeviceResult>;
  revokeDevice(request: RevokeDeviceRequest): Promise<RevokeDeviceResult>;
  setCompanyModules(request: SetCompanyModulesRequest): Promise<SetCompanyModulesResult>;
  resolveDeadLetter(request: ResolveDeadLetterRequest): Promise<ResolveDeadLetterResult>;
  retryProjectionFailure(
    request: RetryProjectionFailureRequest,
  ): Promise<RetryProjectionFailureResult>;
  upsertEtaSettings(request: UpsertEtaSettingsRequest): Promise<UpsertEtaSettingsResult>;
  retryEtaDocument(request: RetryEtaDocumentRequest): Promise<RetryEtaDocumentResult>;
}

async function toSession(user: User, forceRefresh = false): Promise<AdminUserSession> {
  const tokenResult = await getIdTokenResult(user, forceRefresh);
  return {
    uid: user.uid,
    email: user.email,
    displayName: user.displayName,
    claims: parseAdminClaims(tokenResult.claims),
  };
}

function asString(value: unknown, fallback = ''): string {
  return typeof value === 'string' ? value : fallback;
}

function asNullableString(value: unknown): string | null {
  return typeof value === 'string' && value.length > 0 ? value : null;
}

function asNumber(value: unknown, fallback = 0): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback;
}

function asTimestampMs(value: unknown): number | null {
  if (typeof value === 'number' && Number.isFinite(value)) {
    return Math.trunc(value);
  }
  if (typeof value === 'object' && value !== null) {
    const obj = value as { toMillis?: () => number; seconds?: number; nanoseconds?: number };
    if (typeof obj.toMillis === 'function') {
      const ms = obj.toMillis();
      return Number.isFinite(ms) ? Math.trunc(ms) : null;
    }
    if (typeof obj.seconds === 'number' && Number.isFinite(obj.seconds)) {
      const nanos = typeof obj.nanoseconds === 'number' ? obj.nanoseconds : 0;
      return Math.trunc(obj.seconds * 1000 + nanos / 1_000_000);
    }
  }
  return null;
}

function asStringArray(value: unknown): readonly string[] {
  if (!Array.isArray(value)) {
    return [];
  }
  return value.filter((item): item is string => typeof item === 'string');
}

function mapAddressDoc(raw: unknown): AddressData | null {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return null;
  }
  const obj = raw as Record<string, unknown>;
  const country = typeof obj['country'] === 'string' ? obj['country'] : undefined;
  const governorate = typeof obj['governorate'] === 'string' ? obj['governorate'] : undefined;
  const regionCity = typeof obj['regionCity'] === 'string' ? obj['regionCity'] : undefined;
  const street = typeof obj['street'] === 'string' ? obj['street'] : undefined;
  const buildingNumber =
    typeof obj['buildingNumber'] === 'string' ? obj['buildingNumber'] : undefined;

  if (!country && !governorate && !regionCity && !street && !buildingNumber) {
    return null;
  }

  return {
    ...(country !== undefined ? { country } : {}),
    ...(governorate !== undefined ? { governorate } : {}),
    ...(regionCity !== undefined ? { regionCity } : {}),
    ...(street !== undefined ? { street } : {}),
    ...(buildingNumber !== undefined ? { buildingNumber } : {}),
  };
}

function mapCompanyDoc(id: string, data: Record<string, unknown>): CompanySummary {
  return {
    id,
    code: asString(data['code']),
    legalName: asString(data['legalName']),
    tradeName: asString(data['tradeName'], asString(data['legalName'], id)),
    status: asString(data['status'], 'active'),
    pricesIncludeVat: data['pricesIncludeVat'] !== false,
    defaultVatRateBp: asNumber(data['defaultVatRateBp'], 1400),
    maxOfflineHours: asNumber(data['maxOfflineHours'], 24),
    permissionsVersion: asNumber(data['permissionsVersion'], 1),
    taxRegistrationNo: asNullableString(data['taxRegistrationNo']),
    commercialRegisterNo: asNullableString(data['commercialRegisterNo']),
    receiptHeader: asNullableString(data['receiptHeader']),
    receiptFooter: asNullableString(data['receiptFooter']),
    revision: asNumber(data['revision'], 1),
  };
}

function mapBranchDoc(
  id: string,
  companyId: string,
  data: Record<string, unknown>,
): BranchSummary | null {
  if (data['deletedAt'] != null) {
    return null;
  }
  return {
    id,
    companyId,
    name: asString(data['name'], id),
    code: asString(data['code']),
    kind: asString(data['kind'], 'store'),
    isActive: data['isActive'] !== false,
    address: mapAddressDoc(data['address']),
    phone: asNullableString(data['phone']),
    etaBranchId: asNullableString(data['etaBranchId']),
    revision: asNumber(data['revision'], 1),
  };
}

function mapMemberDoc(
  id: string,
  companyId: string,
  data: Record<string, unknown>,
): MemberSummary | null {
  if (data['deletedAt'] != null) {
    return null;
  }
  return {
    id,
    companyId,
    uid: asNullableString(data['uid']),
    displayName: asString(data['displayName'], id),
    phone: asNullableString(data['phone']),
    roleId: asString(data['roleId'], 'cashier'),
    branchIds: asStringArray(data['branchIds']),
    status: asString(data['status'], 'active'),
    hasPin: typeof data['pinHash'] === 'string' && data['pinHash'].length > 0,
    revision: asNumber(data['revision'], 1),
  };
}

function mapRoleDoc(
  id: string,
  companyId: string,
  data: Record<string, unknown>,
): RoleSummary | null {
  if (data['deletedAt'] != null) {
    return null;
  }
  return {
    id,
    companyId,
    name: asString(data['name'], id),
    nameEn: asNullableString(data['nameEn']),
    isSystem: data['isSystem'] === true,
    permissions: asStringArray(data['permissions']),
    maxDiscountBp: asNumber(data['maxDiscountBp'], 0),
    revision: asNumber(data['revision'], 1),
  };
}

function mapCategoryDoc(
  id: string,
  companyId: string,
  data: Record<string, unknown>,
): CategorySummary | null {
  if (data['deletedAt'] != null) {
    return null;
  }
  return {
    id,
    companyId,
    name: asString(data['name'], id),
    parentId: asNullableString(data['parentId']),
    sortOrder: asNumber(data['sortOrder'], 0),
    isActive: data['isActive'] !== false,
    revision: asNumber(data['revision'], 1),
  };
}

function mapUnitDoc(
  id: string,
  companyId: string,
  data: Record<string, unknown>,
): UnitSummary | null {
  if (data['deletedAt'] != null) {
    return null;
  }
  return {
    id,
    companyId,
    name: asString(data['name'], id),
    etaUnitCode: asNullableString(data['etaUnitCode']),
    decimals: asNumber(data['decimals'], 0),
    revision: asNumber(data['revision'], 1),
  };
}

function mapProductUnits(raw: unknown): readonly ProductUnitOption[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  return raw
    .filter((item): item is Record<string, unknown> => typeof item === 'object' && item !== null)
    .map((item) => ({
      id: asString(item['id']),
      name: asString(item['name']),
      factorMilli: asNumber(item['factorMilli'], 1000),
      sellingPrice: typeof item['sellingPrice'] === 'number' ? item['sellingPrice'] : null,
      isDefaultSale: item['isDefaultSale'] === true,
      isDefaultPurchase: item['isDefaultPurchase'] === true,
    }));
}

function mapProductDoc(
  id: string,
  companyId: string,
  data: Record<string, unknown>,
): ProductSummary | null {
  if (data['deletedAt'] != null) {
    return null;
  }
  return {
    id,
    companyId,
    name: asString(data['name'], id),
    nameEn: asNullableString(data['nameEn']),
    categoryId: asNullableString(data['categoryId']),
    baseUnitId: asString(data['baseUnitId']),
    sku: asNullableString(data['sku']),
    sellingPrice: asNumber(data['sellingPrice'], 0),
    costPrice: asNumber(data['costPrice'], 0),
    createdAtMs: asTimestampMs(data['createdAt']) ?? undefined,
    vatRateBp: typeof data['vatRateBp'] === 'number' ? data['vatRateBp'] : null,
    etaItemType: asNullableString(data['etaItemType']),
    etaItemCode: asNullableString(data['etaItemCode']),
    etaTaxType: asNullableString(data['etaTaxType']),
    etaTaxSubtype: asNullableString(data['etaTaxSubtype']),
    minStockMilli: asNumber(data['minStockMilli'], 0),
    trackStock: data['trackStock'] !== false,
    allowNegativeStock: data['allowNegativeStock'] !== false,
    isWeighed: data['isWeighed'] === true,
    isActive: data['isActive'] !== false,
    units: mapProductUnits(data['units']),
    revision: asNumber(data['revision'], 1),
  };
}

function mapDeviceDoc(
  id: string,
  companyId: string,
  data: Record<string, unknown>,
): DeviceSummary {
  return {
    id,
    companyId,
    branchId: asString(data['branchId']),
    label: asString(data['label'], id),
    serialNo: asNullableString(data['serialNo']),
    invoicePrefix: asString(data['invoicePrefix']),
    status: asString(data['status'], 'active'),
    revokeReason: asNullableString(data['revokeReason']),
    immediateLockout: data['immediateLockout'] === true,
    lastPushAtMs: asTimestampMs(data['lastPushAt']),
    lastAckedSeq: Math.trunc(asNumber(data['lastAckedSeq'], 0)),
    outboxPendingCount: Math.trunc(asNumber(data['outboxPendingCount'], 0)),
    clockSkew: data['clockSkew'] === true,
    updatedAtMs: asTimestampMs(data['updatedAt']),
    revision: asNumber(data['revision'], 1),
  };
}

function chunkArray<T>(items: readonly T[], size: number): T[][] {
  const chunks: T[][] = [];
  for (let i = 0; i < items.length; i += size) {
    chunks.push(items.slice(i, i + size));
  }
  return chunks;
}

function createAngularFireGateway(): FirebaseGateway {
  const auth = inject(Auth);
  const firestore = inject(Firestore);
  const functions = inject(Functions);

  return {
    observeSession(onSession) {
      return onIdTokenChanged(auth, (user) => {
        if (!user) {
          onSession(null);
          return;
        }
        void toSession(user).then(onSession).catch(() => onSession(null));
      });
    },

    async signInWithEmail(email, password) {
      const credential = await signInWithEmailAndPassword(auth, email, password);
      return toSession(credential.user);
    },

    async signOut() {
      await firebaseSignOut(auth);
    },

    async refreshSessionClaims(forceRefresh) {
      const user = auth.currentUser;
      if (!user) {
        return null;
      }
      const tokenResult = await getIdTokenResult(user, forceRefresh);
      return parseAdminClaims(tokenResult.claims);
    },

    async getUserProfile(uid) {
      const snap = await getDoc(doc(firestore, 'users', uid));
      if (!snap.exists()) {
        return null;
      }
      const data = snap.data();
      return {
        displayName: typeof data['displayName'] === 'string' ? data['displayName'] : undefined,
        email: typeof data['email'] === 'string' ? data['email'] : null,
        defaultCompanyId:
          typeof data['defaultCompanyId'] === 'string' ? data['defaultCompanyId'] : undefined,
      };
    },

    async listUserMemberships(uid) {
      const snapshot = await getDocs(collection(firestore, 'users', uid, 'companies'));
      return snapshot.docs.map((item) => {
        const data = item.data();
        return {
          companyId: asString(data['companyId'], item.id),
          memberId: asString(data['memberId']),
          companyName: asString(data['companyName'], item.id),
          roleId: asString(data['roleId'], 'cashier'),
          status: asString(data['status'], 'active'),
        };
      });
    },

    async listAllCompanies() {
      const snapshot = await getDocs(query(collection(firestore, 'companies'), limit(200)));
      return snapshot.docs
        .map((snap) => mapCompanyDoc(snap.id, snap.data()))
        .sort((a, b) => a.tradeName.localeCompare(b.tradeName, 'ar'));
    },

    async getCompany(companyId) {
      const snap = await getDoc(doc(firestore, 'companies', companyId));
      if (!snap.exists()) {
        return null;
      }
      return mapCompanyDoc(snap.id, snap.data());
    },

    async listCompanyModules(companyId) {
      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'modules'));
      return snapshot.docs.map((snap) => {
        const data = snap.data();
        return {
          id: asString(data['id'], snap.id),
          companyId,
          enabled: data['enabled'] === true,
          revision: Math.trunc(asNumber(data['revision'], 1)),
          updatedAtMs: asTimestampMs(data['updatedAt']),
        };
      });
    },

    async getRole(companyId, roleId) {
      const snap = await getDoc(doc(firestore, 'companies', companyId, 'roles', roleId));
      if (!snap.exists()) {
        return null;
      }
      return mapRoleDoc(snap.id, companyId, snap.data());
    },

    async getMemberBranchIds(companyId, memberId) {
      const snap = await getDoc(doc(firestore, 'companies', companyId, 'members', memberId));
      if (!snap.exists()) {
        return null;
      }
      return asStringArray(snap.data()['branchIds']);
    },

    async listAccessibleBranches(companyId, branchScope) {
      if (branchScope.length > 0) {
        const snaps = await Promise.all(
          branchScope.map((branchId) =>
            getDoc(doc(firestore, 'companies', companyId, 'branches', branchId)),
          ),
        );
        return snaps
          .filter((snap) => snap.exists())
          .map((snap) => mapBranchDoc(snap.id, companyId, snap.data()))
          .filter((branch): branch is BranchSummary => branch !== null);
      }

      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'branches'));
      return snapshot.docs
        .map((snap) => mapBranchDoc(snap.id, companyId, snap.data()))
        .filter((branch): branch is BranchSummary => branch !== null);
    },

    async callRefreshClaims(companyId) {
      const callable = httpsCallable<
        { companyId?: string },
        { claims: Record<string, unknown> }
      >(functions, 'refreshClaims');
      const response = await callable(companyId ? { companyId } : {});
      return parseAdminClaims(response.data.claims);
    },

    async listMembers(companyId, branchScope, isPrivilegedCompanyWide) {
      const membersRef = collection(firestore, 'companies', companyId, 'members');
      if (isPrivilegedCompanyWide || !branchScope || branchScope.length === 0) {
        const snapshot = await getDocs(membersRef);
        return snapshot.docs
          .map((snap) => mapMemberDoc(snap.id, companyId, snap.data()))
          .filter((m): m is MemberSummary => m !== null);
      }

      const byId = new Map<string, MemberSummary>();
      for (const chunk of chunkArray(branchScope, 10)) {
        const snapshot = await getDocs(
          query(membersRef, where('branchIds', 'array-contains-any', chunk)),
        );
        for (const snap of snapshot.docs) {
          const mapped = mapMemberDoc(snap.id, companyId, snap.data());
          if (mapped) {
            byId.set(mapped.id, mapped);
          }
        }
      }
      return Array.from(byId.values());
    },

    async listRoles(companyId) {
      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'roles'));
      return snapshot.docs
        .map((snap) => mapRoleDoc(snap.id, companyId, snap.data()))
        .filter((role): role is RoleSummary => role !== null);
    },

    async listCategories(companyId) {
      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'categories'));
      return snapshot.docs
        .map((snap) => mapCategoryDoc(snap.id, companyId, snap.data()))
        .filter((cat): cat is CategorySummary => cat !== null)
        .sort((a, b) => a.sortOrder - b.sortOrder || a.name.localeCompare(b.name, 'ar'));
    },

    async listUnits(companyId) {
      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'units'));
      return snapshot.docs
        .map((snap) => mapUnitDoc(snap.id, companyId, snap.data()))
        .filter((unit): unit is UnitSummary => unit !== null);
    },

    async listProducts(companyId) {
      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'products'));
      return snapshot.docs
        .map((snap) => mapProductDoc(snap.id, companyId, snap.data()))
        .filter((product): product is ProductSummary => product !== null);
    },

    async listProductBarcodes(companyId) {
      const snapshot = await getDocs(
        collection(firestore, 'companies', companyId, 'productBarcodes'),
      );
      return snapshot.docs
        .filter((snap) => snap.data()['deletedAt'] == null)
        .map((snap) => {
          const data = snap.data();
          return {
            barcode: snap.id,
            productId: asString(data['productId']),
            productUnitId: asNullableString(data['productUnitId']),
            revision: asNumber(data['revision'], 1),
          };
        });
    },

    async listBranchProductPrices(companyId, branchScope) {
      const colRef = collection(firestore, 'companies', companyId, 'productBranchPrices');
      const mapSnap = (
        snap: { id: string; data: () => Record<string, unknown> },
      ): ProductBranchPriceSummary | null => {
        const data = snap.data();
        if (data['deletedAt'] != null) {
          return null;
        }
        return {
          id: snap.id,
          branchId: asString(data['branchId']),
          productId: asString(data['productId']),
          productUnitId: asNullableString(data['productUnitId']),
          sellingPrice: asNumber(data['sellingPrice'], 0),
          revision: asNumber(data['revision'], 1),
        };
      };

      if (!branchScope || branchScope.length === 0) {
        const snapshot = await getDocs(colRef);
        return snapshot.docs
          .map(mapSnap)
          .filter((item): item is ProductBranchPriceSummary => item !== null);
      }

      const byId = new Map<string, ProductBranchPriceSummary>();
      for (const chunk of chunkArray(branchScope, 10)) {
        const snapshot = await getDocs(query(colRef, where('branchId', 'in', chunk)));
        for (const snap of snapshot.docs) {
          const mapped = mapSnap(snap);
          if (mapped) {
            byId.set(mapped.id, mapped);
          }
        }
      }
      return Array.from(byId.values());
    },

    async listDevices(companyId, branchScope) {
      const colRef = collection(firestore, 'companies', companyId, 'devices');
      if (!branchScope || branchScope.length === 0) {
        const snapshot = await getDocs(colRef);
        return snapshot.docs.map((snap) => mapDeviceDoc(snap.id, companyId, snap.data()));
      }

      const byId = new Map<string, DeviceSummary>();
      for (const chunk of chunkArray(branchScope, 10)) {
        const snapshot = await getDocs(query(colRef, where('branchId', 'in', chunk)));
        for (const snap of snapshot.docs) {
          byId.set(snap.id, mapDeviceDoc(snap.id, companyId, snap.data()));
        }
      }
      return Array.from(byId.values());
    },

    async listStockLevels(companyId, branchScope) {
      const colRef = collection(firestore, 'companies', companyId, 'stockLevels');
      const mapStockDoc = (
        id: string,
        data: Record<string, unknown>,
      ): StockLevelRecord => ({
        id,
        companyId,
        branchId: asString(data['branchId']),
        productId: asString(data['productId']),
        quantityMilli: Math.trunc(asNumber(data['quantityMilli'], 0)),
        lastSaleAtMs: asTimestampMs(data['lastSaleAt']),
        oversold: data['oversold'] === true,
        revision: Math.trunc(asNumber(data['revision'], 1)),
      });

      if (!branchScope || branchScope.length === 0) {
        const snapshot = await getDocs(colRef);
        return snapshot.docs.map((snap) => mapStockDoc(snap.id, snap.data()));
      }

      const byId = new Map<string, StockLevelRecord>();
      for (const chunk of chunkArray(branchScope, 10)) {
        const snapshot = await getDocs(query(colRef, where('branchId', 'in', chunk)));
        for (const snap of snapshot.docs) {
          byId.set(snap.id, mapStockDoc(snap.id, snap.data()));
        }
      }
      return Array.from(byId.values());
    },

    async listStockAlerts(companyId, branchScope) {
      const colRef = collection(firestore, 'companies', companyId, 'stockAlerts');
      const mapAlertDoc = (
        id: string,
        data: Record<string, unknown>,
      ): StockAlertSummary => ({
        id,
        companyId,
        branchId: asString(data['branchId']),
        productId: asString(data['productId']),
        kind: asString(data['kind'], 'negative_stock'),
        quantityMilli: Math.trunc(asNumber(data['quantityMilli'], 0)),
        status: asString(data['status'], 'open'),
        triggeredAtMs: asTimestampMs(data['triggeredAt'] ?? data['updatedAt']),
        resolvedAtMs: asTimestampMs(data['resolvedAt']),
      });

      if (!branchScope || branchScope.length === 0) {
        const snapshot = await getDocs(query(colRef, limit(500)));
        return snapshot.docs.map((snap) => mapAlertDoc(snap.id, snap.data()));
      }

      const byId = new Map<string, StockAlertSummary>();
      for (const chunk of chunkArray(branchScope, 10)) {
        const snapshot = await getDocs(
          query(colRef, where('branchId', 'in', chunk), limit(500)),
        );
        for (const snap of snapshot.docs) {
          byId.set(snap.id, mapAlertDoc(snap.id, snap.data()));
        }
      }
      return Array.from(byId.values());
    },

    async listDailySummaries(companyId, branchScope, options) {
      const colRef = collection(firestore, 'companies', companyId, 'dailySummaries');
      const maxDocs = Math.max(1, Math.min(500, Math.trunc(options.maxDocs ?? 300)));
      const fromDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.fromBusinessDay
          : options.toBusinessDay;
      const toDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.toBusinessDay
          : options.fromBusinessDay;

      const mapPayment = (raw: unknown): DailyPaymentBreakdown => {
        if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
          return { cash: 0, card: 0, wallet: 0, credit: 0 };
        }
        const obj = raw as Record<string, unknown>;
        return {
          cash: Math.trunc(asNumber(obj['cash'], 0)),
          card: Math.trunc(asNumber(obj['card'], 0)),
          wallet: Math.trunc(asNumber(obj['wallet'], 0)),
          credit: Math.trunc(asNumber(obj['credit'], 0)),
        };
      };
      const mapSummaryDoc = (
        id: string,
        data: Record<string, unknown>,
      ): DailySummaryRecord => {
        const businessDay = asString(data['businessDay']);
        const fallbackDay =
          businessDay.length === 8
            ? `${businessDay.slice(0, 4)}-${businessDay.slice(4, 6)}-${businessDay.slice(6, 8)}`
            : businessDay;
        const salesTotal = Math.trunc(asNumber(data['salesTotal'], 0));
        const returnsTotal = Math.trunc(asNumber(data['returnsTotal'], 0));
        const taxTotal = Math.trunc(asNumber(data['taxTotal'], 0));
        const netSalesTotal = Math.trunc(
          asNumber(data['netSalesTotal'], salesTotal - returnsTotal),
        );
        const netRevenueExVat = Math.trunc(
          asNumber(data['netRevenueExVat'], netSalesTotal - taxTotal),
        );
        const costTotal = Math.trunc(asNumber(data['costTotal'], 0));
        return {
          id,
          companyId,
          branchId: asString(data['branchId']),
          businessDay,
          day: asString(data['day'], fallbackDay),
          salesCount: Math.trunc(asNumber(data['salesCount'], 0)),
          returnsCount: Math.trunc(asNumber(data['returnsCount'], 0)),
          voidsCount: Math.trunc(asNumber(data['voidsCount'], 0)),
          partialReturnsCount: Math.trunc(asNumber(data['partialReturnsCount'], 0)),
          grossTotal: Math.trunc(asNumber(data['grossTotal'], 0)),
          discountsTotal: Math.trunc(asNumber(data['discountsTotal'], 0)),
          taxTotal,
          salesTotal,
          returnsTotal,
          voidsTotal: Math.trunc(asNumber(data['voidsTotal'], 0)),
          partialReturnsTotal: Math.trunc(asNumber(data['partialReturnsTotal'], 0)),
          netSalesTotal,
          netRevenueExVat,
          costTotal,
          grossProfit: Math.trunc(asNumber(data['grossProfit'], netRevenueExVat - costTotal)),
          expensesTotal: Math.trunc(asNumber(data['expensesTotal'], 0)),
          netProfit: Math.trunc(
            asNumber(
              data['netProfit'],
              Math.trunc(asNumber(data['grossProfit'], netRevenueExVat - costTotal)) -
                Math.trunc(asNumber(data['expensesTotal'], 0)),
            ),
          ),
          byPayment: mapPayment(data['byPayment']),
          revision: Math.trunc(asNumber(data['revision'], 1)),
        };
      };

      const sortSummaries = (items: DailySummaryRecord[]): readonly DailySummaryRecord[] =>
        items.sort(
          (a, b) =>
            b.businessDay.localeCompare(a.businessDay) ||
            a.branchId.localeCompare(b.branchId),
        );

      if (!branchScope || branchScope.length === 0) {
        const snapshot = await getDocs(
          query(
            colRef,
            where('businessDay', '>=', fromDay),
            where('businessDay', '<=', toDay),
            orderBy('businessDay', 'desc'),
            limit(maxDocs),
          ),
        );
        return sortSummaries(
          snapshot.docs.map((snap) => mapSummaryDoc(snap.id, snap.data())),
        );
      }

      const byId = new Map<string, DailySummaryRecord>();
      for (const chunk of chunkArray(branchScope, 10)) {
        const snapshot = await getDocs(
          query(
            colRef,
            where('branchId', 'in', chunk),
            where('businessDay', '>=', fromDay),
            where('businessDay', '<=', toDay),
            orderBy('businessDay', 'desc'),
            limit(maxDocs),
          ),
        );
        for (const snap of snapshot.docs) {
          byId.set(snap.id, mapSummaryDoc(snap.id, snap.data()));
        }
      }
      return sortSummaries(Array.from(byId.values())).slice(0, maxDocs);
    },

    async listDailyProductSales(companyId, branchScope, options) {
      const colRef = collection(firestore, 'companies', companyId, 'dailyProductSales');
      const hardCap = Math.max(1, Math.min(20_000, Math.trunc(options.maxDocs ?? 10_000)));
      const pageSize = 500;
      const fromDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.fromBusinessDay
          : options.toBusinessDay;
      const toDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.toBusinessDay
          : options.fromBusinessDay;

      const mapDoc = (
        id: string,
        data: Record<string, unknown>,
      ): DailyProductSalesRecord => {
        const businessDay = asString(data['businessDay']);
        const fallbackDay =
          businessDay.length === 8
            ? `${businessDay.slice(0, 4)}-${businessDay.slice(4, 6)}-${businessDay.slice(6, 8)}`
            : businessDay;
        const soldQuantityMilli = Math.trunc(asNumber(data['soldQuantityMilli'], 0));
        const returnedQuantityMilli = Math.trunc(
          asNumber(data['returnedQuantityMilli'], 0),
        );
        const salesTotal = Math.trunc(asNumber(data['salesTotal'], 0));
        const returnsTotal = Math.trunc(asNumber(data['returnsTotal'], 0));
        const netSalesTotal = Math.trunc(
          asNumber(data['netSalesTotal'], salesTotal - returnsTotal),
        );
        const taxTotal = Math.trunc(asNumber(data['taxTotal'], 0));
        const netRevenueExVat = Math.trunc(
          asNumber(data['netRevenueExVat'], netSalesTotal - taxTotal),
        );
        const costTotal = Math.trunc(asNumber(data['costTotal'], 0));
        return {
          id,
          companyId,
          branchId: asString(data['branchId']),
          businessDay,
          day: asString(data['day'], fallbackDay),
          productId: asString(data['productId']),
          productName: asString(data['productName'], asString(data['productId'])),
          soldQuantityMilli,
          returnedQuantityMilli,
          netQuantityMilli: Math.trunc(
            asNumber(
              data['netQuantityMilli'],
              soldQuantityMilli - returnedQuantityMilli,
            ),
          ),
          salesLineCount: Math.trunc(asNumber(data['salesLineCount'], 0)),
          returnsLineCount: Math.trunc(asNumber(data['returnsLineCount'], 0)),
          salesTotal,
          returnsTotal,
          netSalesTotal,
          taxTotal,
          netRevenueExVat,
          costTotal,
          grossProfit: Math.trunc(
            asNumber(data['grossProfit'], netRevenueExVat - costTotal),
          ),
          revision: Math.trunc(asNumber(data['revision'], 1)),
        };
      };

      const byId = new Map<string, DailyProductSalesRecord>();
      let truncated = false;

      const drainRange = async (baseConstraints: readonly QueryConstraint[]): Promise<void> => {
        let cursor: QueryDocumentSnapshot | null = null;
        while (!truncated) {
          const remaining = hardCap - byId.size;
          // Fetch 1 extra doc when at cap boundary so we detect truncation accurately.
          const fetchLimit = Math.min(pageSize, remaining + 1);
          const constraints: QueryConstraint[] = [
            ...baseConstraints,
            orderBy('businessDay', 'desc'),
            ...(cursor ? [startAfter(cursor)] : []),
            limit(fetchLimit),
          ];
          const snapshot = await getDocs(query(colRef, ...constraints));
          if (snapshot.empty) {
            break;
          }
          for (const snap of snapshot.docs) {
            if (!byId.has(snap.id)) {
              if (byId.size >= hardCap) {
                truncated = true;
                break;
              }
              byId.set(snap.id, mapDoc(snap.id, snap.data()));
            }
          }
          if (truncated || snapshot.docs.length < fetchLimit) {
            break;
          }
          cursor = snapshot.docs[snapshot.docs.length - 1] ?? null;
          if (!cursor) {
            break;
          }
        }
      };

      if (!branchScope || branchScope.length === 0) {
        await drainRange([
          where('businessDay', '>=', fromDay),
          where('businessDay', '<=', toDay),
        ]);
        return { items: Array.from(byId.values()), truncated };
      }

      for (const chunk of chunkArray(branchScope, 10)) {
        if (truncated) break;
        await drainRange([
          where('branchId', 'in', chunk),
          where('businessDay', '>=', fromDay),
          where('businessDay', '<=', toDay),
        ]);
      }
      return { items: Array.from(byId.values()), truncated };
    },

    async listExpenseCategories(companyId) {
      const snapshot = await getDocs(
        collection(firestore, 'companies', companyId, 'expenseCategories'),
      );
      return snapshot.docs
        .filter((snap) => snap.data()['deletedAt'] == null)
        .map((snap) => {
          const data = snap.data();
          return {
            id: snap.id,
            companyId,
            name: asString(data['name'], snap.id),
            isActive: data['isActive'] !== false,
            revision: Math.trunc(asNumber(data['revision'], 1)),
          };
        })
        .sort((a, b) => Number(b.isActive) - Number(a.isActive) || a.name.localeCompare(b.name, 'ar'));
    },

    async listExpenses(companyId, branchScope, options) {
      const colRef = collection(firestore, 'companies', companyId, 'expenses');
      const maxDocs = Math.max(1, Math.min(500, Math.trunc(options.maxDocs ?? 300)));
      const fromDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.fromBusinessDay
          : options.toBusinessDay;
      const toDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.toBusinessDay
          : options.fromBusinessDay;

      const mapExpenseDoc = (
        id: string,
        data: Record<string, unknown>,
      ): ExpenseRecordSummary => {
        const businessDay = asString(data['businessDay']);
        const fallbackDay =
          businessDay.length === 8
            ? `${businessDay.slice(0, 4)}-${businessDay.slice(4, 6)}-${businessDay.slice(6, 8)}`
            : businessDay;
        return {
          id,
          companyId,
          branchId: asString(data['branchId']),
          expenseNo: asString(data['expenseNo'], id),
          businessDay,
          day: fallbackDay,
          categoryId: asString(data['categoryId']),
          categoryName: asString(data['categoryName'], asString(data['categoryId'])),
          source: asString(data['source'], 'safe'),
          shiftId: asNullableString(data['shiftId']),
          amount: Math.trunc(asNumber(data['amount'], 0)),
          note: asNullableString(data['note']),
          voidOfId: asNullableString(data['voidOfId']),
          cashierName: asString(data['cashierName']),
          deviceTime: Math.trunc(asNumber(data['deviceTime'], 0)),
        };
      };

      const sortExpenses = (items: ExpenseRecordSummary[]): readonly ExpenseRecordSummary[] =>
        items.sort(
          (a, b) =>
            b.businessDay.localeCompare(a.businessDay) ||
            b.deviceTime - a.deviceTime ||
            b.id.localeCompare(a.id),
        );

      if (!branchScope || branchScope.length === 0) {
        const snapshot = await getDocs(
          query(
            colRef,
            where('businessDay', '>=', fromDay),
            where('businessDay', '<=', toDay),
            orderBy('businessDay', 'desc'),
            limit(maxDocs),
          ),
        );
        return sortExpenses(
          snapshot.docs.map((snap) => mapExpenseDoc(snap.id, snap.data())),
        );
      }

      const byId = new Map<string, ExpenseRecordSummary>();
      for (const chunk of chunkArray(branchScope, 10)) {
        const snapshot = await getDocs(
          query(
            colRef,
            where('branchId', 'in', chunk),
            where('businessDay', '>=', fromDay),
            where('businessDay', '<=', toDay),
            orderBy('businessDay', 'desc'),
            limit(maxDocs),
          ),
        );
        for (const snap of snapshot.docs) {
          byId.set(snap.id, mapExpenseDoc(snap.id, snap.data()));
        }
      }
      return sortExpenses(Array.from(byId.values())).slice(0, maxDocs);
    },

    async listCustomers(companyId) {
      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'customers'));
      return snapshot.docs
        .filter((snap) => snap.data()['deletedAt'] == null)
        .map((snap) => {
          const data = snap.data();
          return {
            id: snap.id,
            companyId,
            name: asString(data['name'], snap.id),
            phone: asNullableString(data['phone']),
            creditLimit: Math.trunc(asNumber(data['creditLimit'], 0)),
            isActive: data['isActive'] !== false,
            isDefaultCash: data['isDefaultCash'] === true,
            revision: Math.trunc(asNumber(data['revision'], 1)),
          };
        })
        .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
    },

    async listSuppliers(companyId) {
      const snapshot = await getDocs(collection(firestore, 'companies', companyId, 'suppliers'));
      return snapshot.docs
        .filter((snap) => snap.data()['deletedAt'] == null)
        .map((snap) => {
          const data = snap.data();
          return {
            id: snap.id,
            companyId,
            name: asString(data['name'], snap.id),
            phone: asNullableString(data['phone']),
            isActive: data['isActive'] !== false,
            revision: Math.trunc(asNumber(data['revision'], 1)),
          };
        })
        .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
    },

    async listPartyBalances(companyId) {
      const snapshot = await getDocs(
        collection(firestore, 'companies', companyId, 'partyBalances'),
      );
      return snapshot.docs.map((snap) => {
        const data = snap.data();
        const rawType = asString(data['partyType'], 'customer');
        return {
          id: snap.id,
          companyId,
          partyType: rawType === 'supplier' ? 'supplier' : 'customer',
          partyId: asString(
            data['partyId'],
            asString(data['customerId'], asString(data['supplierId'])),
          ),
          balance: Math.trunc(asNumber(data['balance'], 0)),
          revision: Math.trunc(asNumber(data['revision'], 1)),
          updatedAtMs: asTimestampMs(data['updatedAt']),
        };
      });
    },

    async listVouchers(companyId, branchScope, options) {
      const colRef = collection(firestore, 'companies', companyId, 'vouchers');
      const hardCap = Math.max(1, Math.min(5000, Math.trunc(options.maxDocs ?? 2000)));
      const pageSize = 500;
      const fromDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.fromBusinessDay
          : options.toBusinessDay;
      const toDay =
        options.fromBusinessDay <= options.toBusinessDay
          ? options.toBusinessDay
          : options.fromBusinessDay;

      const mapVoucher = (id: string, data: Record<string, unknown>): VoucherSummary => {
        const businessDay = asString(data['businessDay']);
        const fallbackDay =
          businessDay.length === 8
            ? `${businessDay.slice(0, 4)}-${businessDay.slice(4, 6)}-${businessDay.slice(6, 8)}`
            : businessDay;
        const voucherType = asString(data['kind'], asString(data['voucherType'], 'receipt'));
        const customerId = asNullableString(data['customerId']);
        const supplierId = asNullableString(data['supplierId']);
        const partyType =
          asNullableString(data['partyType']) ??
          (voucherType === 'payment' || supplierId ? 'supplier' : 'customer');
        const partyId =
          asNullableString(data['partyId']) ??
          (partyType === 'supplier' ? (supplierId ?? '') : (customerId ?? ''));
        return {
          id,
          companyId,
          branchId: asNullableString(data['branchId']),
          voucherNo: asString(data['voucherNo'], id),
          voucherType,
          partyType,
          partyId,
          partyName: asString(
            data['partyName'],
            asString(data['customerName'], asString(data['supplierName'], partyId)),
          ),
          method: asString(data['method'], 'cash'),
          amount: Math.trunc(asNumber(data['amount'], 0)),
          businessDay,
          day: fallbackDay,
          note: asNullableString(data['note']),
          voidOfId: asNullableString(data['voidOfId']),
          deviceTime: Math.trunc(asNumber(data['deviceTime'], 0)),
        };
      };

      const byId = new Map<string, VoucherSummary>();
      let truncated = false;

      const drainRange = async (baseConstraints: readonly QueryConstraint[]): Promise<void> => {
        let cursor: QueryDocumentSnapshot | null = null;
        while (!truncated) {
          const remaining = hardCap - byId.size;
          const fetchLimit = Math.min(pageSize, remaining + 1);
          const constraints: QueryConstraint[] = [
            ...baseConstraints,
            orderBy('businessDay', 'desc'),
            ...(cursor ? [startAfter(cursor)] : []),
            limit(fetchLimit),
          ];
          const snapshot = await getDocs(query(colRef, ...constraints));
          if (snapshot.empty) break;
          for (const snap of snapshot.docs) {
            if (!byId.has(snap.id)) {
              if (byId.size >= hardCap) {
                truncated = true;
                break;
              }
              byId.set(snap.id, mapVoucher(snap.id, snap.data()));
            }
          }
          if (truncated || snapshot.docs.length < fetchLimit) break;
          cursor = snapshot.docs[snapshot.docs.length - 1] ?? null;
          if (!cursor) break;
        }
      };

      if (!branchScope || branchScope.length === 0) {
        await drainRange([
          where('businessDay', '>=', fromDay),
          where('businessDay', '<=', toDay),
        ]);
      } else {
        for (const chunk of chunkArray(branchScope, 10)) {
          if (truncated) break;
          await drainRange([
            where('branchId', 'in', chunk),
            where('businessDay', '>=', fromDay),
            where('businessDay', '<=', toDay),
          ]);
        }
      }

      const sorted = Array.from(byId.values()).sort(
        (a, b) =>
          b.businessDay.localeCompare(a.businessDay) ||
          b.deviceTime - a.deviceTime ||
          b.id.localeCompare(a.id),
      );
      return { items: sorted, truncated };
    },

    async listAccountEntries(companyId, branchScope, maxDocs = 5000) {
      const colRef = collection(firestore, 'companies', companyId, 'accountEntries');
      const hardCap = Math.max(1, Math.min(10_000, Math.trunc(maxDocs)));
      const pageSize = 500;

      const mapEntry = (id: string, data: Record<string, unknown>): AccountEntrySummary => {
        const rawType = asString(data['partyType'], 'customer');
        return {
          id,
          companyId,
          branchId: asNullableString(data['branchId']),
          partyType: rawType === 'supplier' ? 'supplier' : 'customer',
          partyId: asString(data['partyId']),
          debit: Math.trunc(asNumber(data['debit'], 0)),
          credit: Math.trunc(asNumber(data['credit'], 0)),
          sourceType: asString(data['sourceType']),
          sourceId: asString(data['sourceId']),
          businessDay: asString(data['businessDay']),
          occurredAtMs: asTimestampMs(data['occurredAt']) ?? 0,
        };
      };

      const byId = new Map<string, AccountEntrySummary>();
      let truncated = false;

      const drainRange = async (baseConstraints: readonly QueryConstraint[]): Promise<void> => {
        let cursor: QueryDocumentSnapshot | null = null;
        while (!truncated) {
          const remaining = hardCap - byId.size;
          const fetchLimit = Math.min(pageSize, remaining + 1);
          const constraints: QueryConstraint[] = [
            ...baseConstraints,
            orderBy('occurredAt', 'desc'),
            ...(cursor ? [startAfter(cursor)] : []),
            limit(fetchLimit),
          ];
          const snapshot = await getDocs(query(colRef, ...constraints));
          if (snapshot.empty) break;
          for (const snap of snapshot.docs) {
            if (!byId.has(snap.id)) {
              if (byId.size >= hardCap) {
                truncated = true;
                break;
              }
              byId.set(snap.id, mapEntry(snap.id, snap.data()));
            }
          }
          if (truncated || snapshot.docs.length < fetchLimit) break;
          cursor = snapshot.docs[snapshot.docs.length - 1] ?? null;
          if (!cursor) break;
        }
      };

      if (!branchScope || branchScope.length === 0) {
        await drainRange([]);
      } else {
        for (const chunk of chunkArray(branchScope, 10)) {
          if (truncated) break;
          await drainRange([where('branchId', 'in', chunk)]);
        }
      }

      return { items: Array.from(byId.values()), truncated };
    },

    async listAuditLogs(companyId, maxDocs = 200) {
      const hardCap = Math.max(1, Math.min(1000, Math.trunc(maxDocs)));
      const colRef = collection(firestore, 'companies', companyId, 'auditLogs');
      const snapshot = await getDocs(
        query(colRef, orderBy('createdAt', 'desc'), limit(hardCap + 1)),
      );
      const truncated = snapshot.docs.length > hardCap;
      const items: AuditLogSummary[] = snapshot.docs.slice(0, hardCap).map((snap) => {
        const data = snap.data();
        const rawDetails = data['details'];
        const details =
          typeof rawDetails === 'object' && rawDetails !== null && !Array.isArray(rawDetails)
            ? (rawDetails as Readonly<Record<string, unknown>>)
            : null;
        return {
          id: snap.id,
          companyId,
          branchId: asNullableString(data['branchId']),
          action: asString(data['action']),
          targetType: asString(data['targetType']),
          targetId: asString(data['targetId']),
          actorMemberId: asString(data['actorMemberId']),
          details,
          createdAtMs: asTimestampMs(data['createdAt']),
        };
      });
      return { items, truncated };
    },

    async listDeadLetters(companyId, maxDocs = 200) {
      const hardCap = Math.max(1, Math.min(1000, Math.trunc(maxDocs)));
      const colRef = collection(firestore, 'companies', companyId, 'syncDeadLetters');
      const snapshot = await getDocs(
        query(colRef, orderBy('createdAt', 'desc'), limit(hardCap + 1)),
      );
      const truncated = snapshot.docs.length > hardCap;
      const items: DeadLetterSummary[] = snapshot.docs.slice(0, hardCap).map((snap) => {
        const data = snap.data();
        return {
          id: snap.id,
          companyId,
          branchId: asNullableString(data['branchId']),
          deviceId: asString(data['deviceId']),
          seq: Math.trunc(asNumber(data['seq'], 0)),
          collection: asString(data['collection']),
          docId: asString(data['docId']),
          reason: asString(data['reason'], 'unknown'),
          status: data['status'] === 'resolved' ? 'resolved' : 'open',
          resolutionNote: asNullableString(data['resolutionNote']),
          resolvedBy: asNullableString(data['resolvedBy']),
          deviceTimeMs: asTimestampMs(data['deviceTimeMs'] ?? data['deviceTime']),
          createdAtMs: asTimestampMs(data['createdAt']),
          resolvedAtMs: asTimestampMs(data['resolvedAt']),
        };
      });
      return { items, truncated };
    },

    async listProjectionFailures(companyId, maxDocs = 200) {
      const hardCap = Math.max(1, Math.min(1000, Math.trunc(maxDocs)));
      const colRef = collection(firestore, 'companies', companyId, 'projectionFailures');
      const snapshot = await getDocs(
        query(colRef, orderBy('lastFailedAt', 'desc'), limit(hardCap + 1)),
      );
      const truncated = snapshot.docs.length > hardCap;
      const items: ProjectionFailureSummary[] = snapshot.docs.slice(0, hardCap).map((snap) => {
        const data = snap.data();
        return {
          id: snap.id,
          companyId,
          branchId: asNullableString(data['branchId']),
          collection: asString(data['collection']),
          docId: asString(data['docId']),
          deviceId: asNullableString(data['deviceId']),
          deviceSeq:
            typeof data['deviceSeq'] === 'number' && Number.isFinite(data['deviceSeq'])
              ? Math.trunc(data['deviceSeq'])
              : null,
          errorKind: asString(data['errorKind'], 'unknown'),
          errorMessage: asString(data['errorMessage']),
          status: data['status'] === 'resolved' ? 'resolved' : 'failed',
          attempts: Math.trunc(asNumber(data['attempts'], 1)),
          manualRetries: Math.trunc(asNumber(data['manualRetries'], 0)),
          resolutionNote: asNullableString(data['resolutionNote']),
          firstFailedAtMs: asTimestampMs(data['firstFailedAt']),
          lastFailedAtMs: asTimestampMs(data['lastFailedAt']),
          resolvedAtMs: asTimestampMs(data['resolvedAt']),
        };
      });
      return { items, truncated };
    },

    async upsertMaster(request) {
      const callable = httpsCallable<UpsertMasterRequest, UpsertMasterResult>(
        functions,
        'upsertMaster',
      );
      const response = await callable(request);
      return response.data;
    },

    async upsertMember(request) {
      const callable = httpsCallable<UpsertMemberRequest, UpsertMemberResult>(
        functions,
        'upsertMember',
      );
      const response = await callable(request);
      return response.data;
    },

    async upsertRole(request) {
      const callable = httpsCallable<UpsertRoleRequest, UpsertRoleResult>(
        functions,
        'upsertRole',
      );
      const response = await callable(request);
      return response.data;
    },

    async activateDevice(request) {
      const callable = httpsCallable<ActivateDeviceRequest, ActivateDeviceResult>(
        functions,
        'activateDevice',
      );
      const response = await callable(request);
      return response.data;
    },

    async revokeDevice(request) {
      const callable = httpsCallable<RevokeDeviceRequest, RevokeDeviceResult>(
        functions,
        'revokeDevice',
      );
      const response = await callable(request);
      return response.data;
    },

    async setCompanyModules(request) {
      const callable = httpsCallable<SetCompanyModulesRequest, SetCompanyModulesResult>(
        functions,
        'setCompanyModules',
      );
      const response = await callable(request);
      return response.data;
    },

    async resolveDeadLetter(request) {
      const callable = httpsCallable<ResolveDeadLetterRequest, ResolveDeadLetterResult>(
        functions,
        'resolveDeadLetter',
      );
      const response = await callable(request);
      return response.data;
    },

    async retryProjectionFailure(request) {
      const callable = httpsCallable<
        RetryProjectionFailureRequest,
        RetryProjectionFailureResult
      >(functions, 'retryProjectionFailure');
      const response = await callable(request);
      return response.data;
    },

    async getEtaSettings(companyId) {
      const ref = doc(firestore, `companies/${companyId}/eta/settings`);
      const snap = await getDoc(ref);
      if (!snap.exists()) {
        return null;
      }
      const data = snap.data() as Record<string, unknown>;
      const rawSerials =
        typeof data['posSerials'] === 'object' &&
        data['posSerials'] !== null &&
        !Array.isArray(data['posSerials'])
          ? (data['posSerials'] as Record<string, unknown>)
          : {};
      const posSerials: Record<string, EtaPosSerialConfig> = {};
      for (const [devId, val] of Object.entries(rawSerials)) {
        if (typeof val !== 'object' || val === null) continue;
        const entry = val as Record<string, unknown>;
        posSerials[devId] = {
          serialNo: asString(entry['serialNo']),
          osVersion: asString(entry['osVersion'], 'Android 13'),
          modelFramework: asString(entry['modelFramework'], '1'),
          presharedKeyRef: asString(entry['presharedKeyRef']),
          lastSubmittedUuid: asString(entry['lastSubmittedUuid']),
          lastSubmittedSeq: Math.trunc(asNumber(entry['lastSubmittedSeq'], 0)),
        };
      }
      return {
        companyId,
        enabled: data['enabled'] === true,
        environment: data['environment'] === 'prod' ? 'prod' : 'preprod',
        taxpayerRin: asString(data['taxpayerRin']),
        activityCode: asString(data['activityCode']),
        clientId: asString(data['clientId']),
        clientSecretRef: asString(data['clientSecretRef']),
        defaultItemType: data['defaultItemType'] === 'GS1' ? 'GS1' : 'EGS',
        defaultTaxType: asString(data['defaultTaxType'], 'T1'),
        defaultTaxSubtype: asString(data['defaultTaxSubtype'], 'V009'),
        defaultUnitCode: asString(data['defaultUnitCode'], 'EA'),
        submissionDeadlineHours: Math.max(
          1,
          Math.trunc(asNumber(data['submissionDeadlineHours'], 24)),
        ),
        offlineWarningHours: Math.max(
          1,
          Math.trunc(asNumber(data['offlineWarningHours'], 18)),
        ),
        posSerials,
        revision: Math.max(1, Math.trunc(asNumber(data['revision'], 1))),
        updatedAtMs: asTimestampMs(data['updatedAt']),
      };
    },

    async listEtaDocuments(companyId, branchScope, maxDocs = 200) {
      const cap = Math.max(1, Math.min(500, Math.trunc(maxDocs)));
      const colRef = collection(firestore, `companies/${companyId}/etaDocuments`);
      const mapDoc = (d: QueryDocumentSnapshot): EtaDocumentSummary => {
        const data = d.data() as Record<string, unknown>;
        const rawErrors = Array.isArray(data['errors']) ? data['errors'] : [];
        const errors: EtaDocumentError[] = rawErrors
          .filter((e): e is Record<string, unknown> => typeof e === 'object' && e !== null)
          .map((e) => ({
            code: asString(e['code'], 'ETA_ERROR'),
            message: asString(e['message']),
            target: asString(e['target']),
          }));
        return {
          id: d.id,
          internalId: asString(data['internalId'], d.id),
          companyId,
          branchId: asString(data['branchId']),
          deviceId: asString(data['deviceId']),
          deviceSeq: Math.trunc(asNumber(data['deviceSeq'], 0)),
          receiptNumber: asString(data['receiptNumber'], d.id),
          docType: asString(data['docType'], 'receipt'),
          etaReceiptType: asString(data['etaReceiptType'], 's'),
          dateTimeIssuedUtc: asString(data['dateTimeIssuedUtc']),
          issuedAtMs: asTimestampMs(data['issuedAtMs']),
          etaUuid: asNullableString(data['etaUuid']),
          qrUrl: asNullableString(data['qrUrl']),
          submissionId: asNullableString(data['submissionId']),
          status: asString(data['status'], 'queued'),
          errors,
          attempts: Math.trunc(asNumber(data['attempts'], 0)),
          updatedAtMs: asTimestampMs(data['updatedAt']),
        };
      };

      if (branchScope && branchScope.length > 0) {
        const results: EtaDocumentSummary[] = [];
        let truncated = false;
        for (const bid of branchScope) {
          const constraints: QueryConstraint[] = [
            where('branchId', '==', bid),
            orderBy('updatedAt', 'desc'),
            limit(cap + 1),
          ];
          const snap = await getDocs(query(colRef, ...constraints));
          if (snap.docs.length > cap) truncated = true;
          for (const d of snap.docs.slice(0, cap)) {
            results.push(mapDoc(d));
          }
        }
        results.sort((a, b) => (b.updatedAtMs ?? 0) - (a.updatedAtMs ?? 0));
        return {
          items: results.slice(0, cap),
          truncated: truncated || results.length > cap,
        };
      }

      const constraints: QueryConstraint[] = [
        orderBy('updatedAt', 'desc'),
        limit(cap + 1),
      ];
      const snap = await getDocs(query(colRef, ...constraints));
      const truncated = snap.docs.length > cap;
      return {
        items: snap.docs.slice(0, cap).map(mapDoc),
        truncated,
      };
    },

    async upsertEtaSettings(request) {
      const callable = httpsCallable<UpsertEtaSettingsRequest, UpsertEtaSettingsResult>(
        functions,
        'upsertEtaSettings',
      );
      const response = await callable(request);
      return response.data;
    },

    async retryEtaDocument(request) {
      const callable = httpsCallable<RetryEtaDocumentRequest, RetryEtaDocumentResult>(
        functions,
        'retryEtaDocument',
      );
      const response = await callable(request);
      return response.data;
    },
  };
}

export const FIREBASE_GATEWAY = new InjectionToken<FirebaseGateway>('FIREBASE_GATEWAY', {
  providedIn: 'root',
  factory: createAngularFireGateway,
});
