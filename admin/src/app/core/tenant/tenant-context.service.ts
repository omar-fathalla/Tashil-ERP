import { computed, effect, inject, Injectable, signal, untracked } from '@angular/core';
import { AuthService } from '../auth/auth.service';
import { FIREBASE_GATEWAY } from '../firebase/firebase-gateway';
import {
  AdminClaims,
  BranchSummary,
  CompanyMembership,
  CompanySummary,
  RoleSummary,
  UserProfileDoc,
} from '../models/admin.models';

export const ALL_BRANCHES_VALUE = 'all';

@Injectable({ providedIn: 'root' })
export class TenantContextService {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  private readonly authService = inject(AuthService);

  private readonly _profile = signal<UserProfileDoc | null>(null);
  private readonly _memberships = signal<readonly CompanyMembership[]>([]);
  private readonly _selectedCompanyId = signal<string | null>(null);
  private readonly _activeCompany = signal<CompanySummary | null>(null);
  private readonly _activeRole = signal<RoleSummary | null>(null);
  private readonly _branches = signal<readonly BranchSummary[]>([]);
  private readonly _resolvedBranchScope = signal<readonly string[] | null>(null);
  private readonly _selectedBranchId = signal<string>(ALL_BRANCHES_VALUE);
  private readonly _loading = signal(false);
  private readonly _switching = signal(false);
  private readonly _errorMessage = signal<string | null>(null);

  private loadedUid: string | null = null;
  private activeLoadToken = 0;
  private activeLoadPromise: Promise<void> | null = null;

  readonly profile = this._profile.asReadonly();
  readonly memberships = this._memberships.asReadonly();
  readonly selectedCompanyId = this._selectedCompanyId.asReadonly();
  readonly activeCompany = this._activeCompany.asReadonly();
  readonly activeRole = this._activeRole.asReadonly();
  readonly branches = this._branches.asReadonly();
  readonly resolvedBranchScope = this._resolvedBranchScope.asReadonly();
  readonly selectedBranchId = this._selectedBranchId.asReadonly();
  readonly loading = this._loading.asReadonly();
  readonly switching = this._switching.asReadonly();
  readonly errorMessage = this._errorMessage.asReadonly();

  readonly activeMembership = computed<CompanyMembership | null>(() => {
    const companyId = this._selectedCompanyId();
    if (!companyId) {
      return null;
    }
    return this._memberships().find((item) => item.companyId === companyId) ?? null;
  });

  readonly canViewAllBranches = computed(() => {
    const scope = this._resolvedBranchScope();
    return scope !== null && scope.length === 0;
  });

  readonly filteredBranches = computed<readonly BranchSummary[]>(() => {
    const selected = this._selectedBranchId();
    const list = this._branches();
    if (selected === ALL_BRANCHES_VALUE) {
      return list;
    }
    return list.filter((branch) => branch.id === selected);
  });

  constructor() {
    effect(() => {
      const session = this.authService.session();
      const uid = session && !session.claims.isDevice ? session.uid : null;
      if (uid === this.loadedUid) {
        return;
      }

      this.loadedUid = uid;
      if (!uid || !session) {
        untracked(() => this.reset());
        return;
      }

      this.activeLoadPromise = untracked(() => this.loadForUser(uid, session.claims));
    });
  }

  async ensureLoaded(): Promise<void> {
    await this.authService.waitUntilReady();
    const session = this.authService.session();
    if (!session || session.claims.isDevice) {
      return;
    }
    if (this.loadedUid !== session.uid) {
      this.loadedUid = session.uid;
      this.activeLoadPromise = this.loadForUser(session.uid, session.claims);
    }
    if (this.activeLoadPromise) {
      await this.activeLoadPromise;
    }
  }

  hasAnyPermission(required: readonly string[]): boolean {
    const claims = this.authService.currentClaims();
    if (!claims || claims.isDevice) {
      return false;
    }
    if (required.length === 0 || claims.sa || claims.role === 'owner') {
      return true;
    }
    const granted = this._activeRole()?.permissions ?? [];
    return required.some((perm) => granted.includes(perm));
  }

  async reload(): Promise<void> {
    const session = this.authService.session();
    if (!session || session.claims.isDevice) {
      this.reset();
      return;
    }
    this.loadedUid = session.uid;
    const promise = this.loadForUser(session.uid, session.claims);
    this.activeLoadPromise = promise;
    await promise;
  }

  async selectCompany(companyId: string): Promise<void> {
    if (
      !companyId ||
      this._switching() ||
      (companyId === this._selectedCompanyId() && this._activeCompany() !== null)
    ) {
      return;
    }

    const existsInMemberships = this._memberships().some((m) => m.companyId === companyId);
    const currentClaims = this.authService.currentClaims();
    if (!existsInMemberships && !currentClaims?.sa) {
      this._errorMessage.set('الشركة المختارة غير مرتبطة بحسابك الحالي.');
      return;
    }

    const loadToken = ++this.activeLoadToken;
    this._switching.set(true);
    this._errorMessage.set(null);

    try {
      const claims = currentClaims?.sa
        ? currentClaims
        : await this.authService.refreshClaims(companyId);
      if (loadToken !== this.activeLoadToken) {
        return;
      }
      await this.loadCompanyAndBranches(companyId, claims, loadToken);
    } catch {
      if (loadToken === this.activeLoadToken) {
        this._errorMessage.set('تعذر تبديل الشركة أو تحديث صلاحيات الجلسة.');
      }
    } finally {
      if (loadToken === this.activeLoadToken) {
        this._switching.set(false);
      }
    }
  }

  selectBranch(branchId: string): void {
    if (branchId === ALL_BRANCHES_VALUE && !this.canViewAllBranches()) {
      return;
    }
    this._selectedBranchId.set(branchId);
  }

  private async loadForUser(uid: string, initialClaims: AdminClaims): Promise<void> {
    const loadToken = ++this.activeLoadToken;
    this._loading.set(true);
    this._errorMessage.set(null);

    try {
      const [profile, rawMemberships, allCompanies] = await Promise.all([
        this.gateway.getUserProfile(uid),
        this.gateway.listUserMemberships(uid),
        initialClaims.sa
          ? this.gateway.listAllCompanies().catch(() => [])
          : Promise.resolve([]),
      ]);

      if (loadToken !== this.activeLoadToken) {
        return;
      }

      this._profile.set(profile);
      const activeMemberships = rawMemberships.filter((m) => m.status === 'active');
      if (initialClaims.sa && allCompanies.length > 0) {
        const seen = new Set(activeMemberships.map((m) => m.companyId));
        for (const co of allCompanies) {
          if (!seen.has(co.id)) {
            activeMemberships.push({
              companyId: co.id,
              memberId: `sa_${uid}`,
              companyName: co.tradeName || co.legalName || co.id,
              roleId: 'owner',
              status: 'active',
            });
          }
        }
      }
      this._memberships.set(activeMemberships);

      if (activeMemberships.length === 0) {
        this._selectedCompanyId.set(null);
        this._activeCompany.set(null);
        this._activeRole.set(null);
        this._branches.set([]);
        this._resolvedBranchScope.set(null);
        this._selectedBranchId.set(ALL_BRANCHES_VALUE);
        return;
      }

      const targetCompanyId = this.pickInitialCompanyId(
        activeMemberships,
        initialClaims,
        profile,
      );
      const hasRealMembership = rawMemberships.some(
        (m) => m.companyId === targetCompanyId && m.status === 'active',
      );
      const effectiveClaims =
        initialClaims.cid === targetCompanyId || (initialClaims.sa && !hasRealMembership)
          ? initialClaims
          : await this.authService.refreshClaims(targetCompanyId);

      if (loadToken !== this.activeLoadToken) {
        return;
      }

      await this.loadCompanyAndBranches(targetCompanyId, effectiveClaims, loadToken);
    } catch {
      if (loadToken === this.activeLoadToken) {
        this._errorMessage.set('تعذر تحميل بيانات الشركات المرتبطة بالحساب.');
      }
    } finally {
      if (loadToken === this.activeLoadToken) {
        this._loading.set(false);
      }
    }
  }

  private async resolveBranchScope(
    companyId: string,
    claims: AdminClaims,
  ): Promise<readonly string[] | null> {
    if (claims.sa) {
      return [];
    }
    if (claims.bids !== undefined) {
      return claims.bids;
    }
    if (!claims.mid) {
      return null;
    }
    return this.gateway.getMemberBranchIds(companyId, claims.mid);
  }

  private async loadCompanyAndBranches(
    companyId: string,
    claims: AdminClaims,
    loadToken: number,
  ): Promise<void> {
    const branchScope = await this.resolveBranchScope(companyId, claims);
    if (loadToken !== this.activeLoadToken) {
      return;
    }

    const [company, roleDoc, branches] = await Promise.all([
      this.gateway.getCompany(companyId),
      claims.role ? this.gateway.getRole(companyId, claims.role) : Promise.resolve(null),
      branchScope === null
        ? Promise.resolve<readonly BranchSummary[]>([])
        : this.gateway.listAccessibleBranches(companyId, branchScope),
    ]);

    if (loadToken !== this.activeLoadToken) {
      return;
    }

    this._resolvedBranchScope.set(branchScope);
    this._selectedCompanyId.set(companyId);
    this._activeCompany.set(company);
    this._activeRole.set(roleDoc);
    this._branches.set(branches);

    if (branchScope !== null && branchScope.length === 0) {
      this._selectedBranchId.set(ALL_BRANCHES_VALUE);
    } else if (branches.length > 0) {
      this._selectedBranchId.set(branches[0]!.id);
    } else {
      this._selectedBranchId.set('');
    }
  }

  private pickInitialCompanyId(
    memberships: readonly CompanyMembership[],
    claims: AdminClaims,
    profile: UserProfileDoc | null,
  ): string {
    if (claims.cid && memberships.some((m) => m.companyId === claims.cid)) {
      return claims.cid;
    }
    if (
      profile?.defaultCompanyId &&
      memberships.some((m) => m.companyId === profile.defaultCompanyId)
    ) {
      return profile.defaultCompanyId;
    }
    return memberships[0]!.companyId;
  }

  private reset(): void {
    this.activeLoadToken++;
    this.activeLoadPromise = null;
    this._profile.set(null);
    this._memberships.set([]);
    this._selectedCompanyId.set(null);
    this._activeCompany.set(null);
    this._activeRole.set(null);
    this._branches.set([]);
    this._resolvedBranchScope.set(null);
    this._selectedBranchId.set(ALL_BRANCHES_VALUE);
    this._loading.set(false);
    this._switching.set(false);
    this._errorMessage.set(null);
  }
}
