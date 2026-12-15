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
}

export interface BranchSummary {
  readonly id: string;
  readonly companyId: string;
  readonly name: string;
  readonly code: string;
  readonly kind: string;
  readonly isActive: boolean;
}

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
};

export function formatRoleLabel(roleId: string | undefined): string {
  if (!roleId) {
    return 'عضو فريق';
  }
  return ROLE_LABELS_AR[roleId] ?? roleId;
}
