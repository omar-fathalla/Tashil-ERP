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
} from '@angular/fire/firestore';
import { Functions, httpsCallable } from '@angular/fire/functions';
import {
  AdminClaims,
  AdminUserSession,
  BranchSummary,
  CompanyMembership,
  CompanySummary,
  parseAdminClaims,
  UserProfileDoc,
} from '../models/admin.models';

export interface FirebaseGateway {
  observeSession(onSession: (session: AdminUserSession | null) => void): () => void;
  signInWithEmail(email: string, password: string): Promise<AdminUserSession>;
  signOut(): Promise<void>;
  refreshSessionClaims(forceRefresh: boolean): Promise<AdminClaims | null>;
  getUserProfile(uid: string): Promise<UserProfileDoc | null>;
  listUserMemberships(uid: string): Promise<readonly CompanyMembership[]>;
  getCompany(companyId: string): Promise<CompanySummary | null>;
  getMemberBranchIds(companyId: string, memberId: string): Promise<readonly string[] | null>;
  listAccessibleBranches(
    companyId: string,
    branchScope: readonly string[],
  ): Promise<readonly BranchSummary[]>;
  callRefreshClaims(companyId?: string): Promise<AdminClaims>;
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

function mapCompanyDoc(id: string, data: Record<string, unknown>): CompanySummary {
  return {
    id,
    code: asString(data['code']),
    legalName: asString(data['legalName']),
    tradeName: asString(data['tradeName'], asString(data['legalName'], id)),
    status: asString(data['status'], 'active'),
    pricesIncludeVat: data['pricesIncludeVat'] !== false,
    defaultVatRateBp:
      typeof data['defaultVatRateBp'] === 'number' ? data['defaultVatRateBp'] : 1400,
    maxOfflineHours:
      typeof data['maxOfflineHours'] === 'number' ? data['maxOfflineHours'] : 24,
    permissionsVersion:
      typeof data['permissionsVersion'] === 'number' ? data['permissionsVersion'] : 1,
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
  };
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

    async getCompany(companyId) {
      const snap = await getDoc(doc(firestore, 'companies', companyId));
      if (!snap.exists()) {
        return null;
      }
      return mapCompanyDoc(snap.id, snap.data());
    },

    async getMemberBranchIds(companyId, memberId) {
      const snap = await getDoc(doc(firestore, 'companies', companyId, 'members', memberId));
      if (!snap.exists()) {
        return null;
      }
      const rawBranchIds = snap.data()['branchIds'];
      if (!Array.isArray(rawBranchIds)) {
        return [];
      }
      return rawBranchIds.filter((item): item is string => typeof item === 'string');
    },

    async listAccessibleBranches(companyId, branchScope) {
      // Branch-scoped staff must read explicit branch documents so reads obey
      // `inBranch(cid, branchId)` in `firestore.rules`.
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
  };
}

export const FIREBASE_GATEWAY = new InjectionToken<FirebaseGateway>('FIREBASE_GATEWAY', {
  providedIn: 'root',
  factory: createAngularFireGateway,
});
