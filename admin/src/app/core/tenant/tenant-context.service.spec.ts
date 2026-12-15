import { TestBed } from '@angular/core/testing';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { AuthService } from '../auth/auth.service';
import { FIREBASE_GATEWAY } from '../firebase/firebase-gateway';
import { ALL_BRANCHES_VALUE, TenantContextService } from './tenant-context.service';

describe('TenantContextService', () => {
  function setup(seed: ConstructorParameters<typeof FakeFirebaseGateway>[0]) {
    const gateway = new FakeFirebaseGateway(seed);
    TestBed.configureTestingModule({
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });
    const authService = TestBed.inject(AuthService);
    const tenant = TestBed.inject(TenantContextService);
    return { gateway, authService, tenant };
  }

  async function flushAsync() {
    await new Promise((resolve) => setTimeout(resolve, 0));
  }

  it('loads active memberships, uses defaultCompanyId when cid claim is missing, and syncs claims', async () => {
    const { gateway, authService, tenant } = setup({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: { ...DEFAULT_ADMIN_CLAIMS, cid: undefined },
      },
      profile: {
        displayName: 'عمر فتح الله',
        defaultCompanyId: 'comp-2',
      },
      memberships: [
        {
          companyId: 'comp-inactive',
          memberId: 'm0',
          companyName: 'شركة موقوفة',
          roleId: 'owner',
          status: 'inactive',
        },
        {
          companyId: 'comp-1',
          memberId: 'm1',
          companyName: 'الشركة الأولى',
          roleId: 'owner',
          status: 'active',
        },
        {
          companyId: 'comp-2',
          memberId: 'm2',
          companyName: 'الشركة الثانية',
          roleId: 'manager',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'COMP1',
          legalName: 'الشركة الأولى ش.م.م',
          tradeName: 'الشركة الأولى',
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
        },
        'comp-2': {
          id: 'comp-2',
          code: 'COMP2',
          legalName: 'الشركة الثانية ش.م.م',
          tradeName: 'الشركة الثانية',
          status: 'active',
          pricesIncludeVat: false,
          defaultVatRateBp: 0,
          maxOfflineHours: 12,
          permissionsVersion: 2,
        },
      },
      branchesByCompany: {
        'comp-1': [
          {
            id: 'b1',
            companyId: 'comp-1',
            name: 'الفرع الرئيسي',
            code: 'MAIN',
            kind: 'store',
            isActive: true,
            address: null,
          },
        ],
        'comp-2': [
          {
            id: 'b2',
            companyId: 'comp-2',
            name: 'فرع المعادي',
            code: 'MAADI',
            kind: 'store',
            isActive: true,
            address: null,
          },
          {
            id: 'b3',
            companyId: 'comp-2',
            name: 'فرع مدينة نصر',
            code: 'NASR',
            kind: 'warehouse',
            isActive: true,
            address: null,
          },
        ],
      },
      claimsByCompany: {
        'comp-2': {
          ...DEFAULT_ADMIN_CLAIMS,
          cid: 'comp-2',
          mid: 'm2',
          role: 'manager',
          bids: ['b2'],
        },
      },
    });

    await authService.waitUntilReady();
    TestBed.tick();
    await flushAsync();

    expect(gateway.callRefreshClaimsSpy).toHaveBeenCalledWith('comp-2');
    expect(tenant.memberships().map((m) => m.companyId)).toEqual(['comp-1', 'comp-2']);
    expect(tenant.selectedCompanyId()).toBe('comp-2');
    expect(tenant.activeCompany()?.tradeName).toBe('الشركة الثانية');
    expect(tenant.canViewAllBranches()).toBe(false);
    expect(tenant.branches().map((b) => b.id)).toEqual(['b2']);
    expect(tenant.selectedBranchId()).toBe('b2');

    // Switch to comp-1 (company-wide bids: [])
    await tenant.selectCompany('comp-1');
    expect(gateway.callRefreshClaimsSpy).toHaveBeenCalledWith('comp-1');
    expect(tenant.selectedCompanyId()).toBe('comp-1');
    expect(tenant.canViewAllBranches()).toBe(true);
    expect(tenant.selectedBranchId()).toBe(ALL_BRANCHES_VALUE);
    expect(tenant.branches().map((b) => b.id)).toEqual(['b1']);
  });

  it('falls back to members/{mid}.branchIds when bids claim is omitted instead of assuming all branches', async () => {
    const { gateway, authService, tenant } = setup({
      initialSession: {
        uid: 'u-large',
        email: 'manager@tashil.eg',
        displayName: 'مدير الفروع',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          cid: 'comp-1',
          mid: 'mem-large',
          role: 'manager',
          bids: undefined,
        },
      },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: 'mem-large',
          companyName: 'شركة متعددة الفروع',
          roleId: 'manager',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'MULTI',
          legalName: 'شركة متعددة الفروع',
          tradeName: 'شركة متعددة الفروع',
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
        },
      },
      memberBranchIds: {
        'comp-1/mem-large': ['b2'],
      },
      branchesByCompany: {
        'comp-1': [
          {
            id: 'b1',
            companyId: 'comp-1',
            name: 'فرع 1',
            code: 'B1',
            kind: 'store',
            isActive: true,
            address: null,
          },
          {
            id: 'b2',
            companyId: 'comp-1',
            name: 'فرع 2',
            code: 'B2',
            kind: 'store',
            isActive: true,
            address: null,
          },
        ],
      },
    });

    await authService.waitUntilReady();
    TestBed.tick();
    await flushAsync();

    expect(gateway.getMemberBranchIdsSpy).toHaveBeenCalledWith('comp-1', 'mem-large');
    expect(gateway.listAccessibleBranchesSpy).toHaveBeenCalledWith('comp-1', ['b2']);
    expect(tenant.canViewAllBranches()).toBe(false);
    expect(tenant.branches().map((b) => b.id)).toEqual(['b2']);
    expect(tenant.selectedBranchId()).toBe('b2');
  });

  it('does not grant all-branches access when both bids and mid are missing', async () => {
    const { gateway, authService, tenant } = setup({
      initialSession: {
        uid: 'u-nomid',
        email: 'staff@tashil.eg',
        displayName: 'عضو',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          cid: 'comp-1',
          mid: undefined,
          bids: undefined,
        },
      },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: '',
          companyName: 'الشركة الأولى',
          roleId: 'cashier',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'COMP1',
          legalName: 'الشركة الأولى',
          tradeName: 'الشركة الأولى',
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
        },
      },
      branchesByCompany: {
        'comp-1': [
          {
            id: 'b1',
            companyId: 'comp-1',
            name: 'فرع 1',
            code: 'B1',
            kind: 'store',
            isActive: true,
            address: null,
          },
        ],
      },
    });

    await authService.waitUntilReady();
    TestBed.tick();
    await flushAsync();

    expect(gateway.listAccessibleBranchesSpy).not.toHaveBeenCalled();
    expect(tenant.canViewAllBranches()).toBe(false);
    expect(tenant.branches()).toEqual([]);
  });
});
