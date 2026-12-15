import { vi } from 'vitest';
import type { FirebaseGateway } from '../app/core/firebase/firebase-gateway';
import type {
  AdminClaims,
  AdminUserSession,
  BranchSummary,
  CompanyMembership,
  CompanySummary,
  UserProfileDoc,
} from '../app/core/models/admin.models';

export const DEFAULT_ADMIN_CLAIMS: AdminClaims = {
  cid: 'comp-1',
  mid: 'mem-1',
  role: 'owner',
  bids: [],
  mods: ['core', 'pos', 'inventory'],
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

  readonly signInWithEmailSpy = vi.fn<FirebaseGateway['signInWithEmail']>();
  readonly signOutSpy = vi.fn<FirebaseGateway['signOut']>();
  readonly callRefreshClaimsSpy = vi.fn<FirebaseGateway['callRefreshClaims']>();
  readonly getMemberBranchIdsSpy = vi.fn<FirebaseGateway['getMemberBranchIds']>();
  readonly listAccessibleBranchesSpy =
    vi.fn<FirebaseGateway['listAccessibleBranches']>();

  constructor(seed: FakeGatewaySeed = {}) {
    this.currentSession = seed.initialSession ?? null;
    this.profile = seed.profile ?? null;
    this.memberships = seed.memberships ?? [];
    this.companies = { ...(seed.companies ?? {}) };
    this.memberBranchIds = { ...(seed.memberBranchIds ?? {}) };
    this.branchesByCompany = { ...(seed.branchesByCompany ?? {}) };
    this.claimsByCompany = { ...(seed.claimsByCompany ?? {}) };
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

  async refreshSessionClaims(): Promise<AdminClaims | null> {
    return this.currentSession?.claims ?? null;
  }

  async getUserProfile(): Promise<UserProfileDoc | null> {
    return this.profile;
  }

  async listUserMemberships(): Promise<readonly CompanyMembership[]> {
    return this.memberships;
  }

  async getCompany(companyId: string): Promise<CompanySummary | null> {
    return this.companies[companyId] ?? null;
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
}
