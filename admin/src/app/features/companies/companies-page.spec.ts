import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { BranchSummary } from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { isValidUlid } from '../../core/utils/ulid';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { CompaniesPageComponent } from './companies-page';

const EXISTING_BRANCH: BranchSummary = {
  id: '01JBR000000000000000000001',
  companyId: 'comp-1',
  name: 'الفرع الرئيسي',
  code: 'MAIN',
  kind: 'store',
  isActive: true,
  address: {
    country: 'EG',
    governorate: 'القاهرة',
    regionCity: 'المعادي',
    street: 'شارع 9',
    buildingNumber: '12',
  },
  phone: '+201001234567',
  etaBranchId: '0',
  revision: 2,
};

describe('CompaniesPageComponent', () => {
  async function setup() {
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: DEFAULT_ADMIN_CLAIMS,
      },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: 'mem-1',
          companyName: 'متجر النيل',
          roleId: 'owner',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'NILE01',
          legalName: 'شركة النيل ش.م.م',
          tradeName: 'متجر النيل',
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
          revision: 3,
        },
      },
      branchesByCompany: {
        'comp-1': [EXISTING_BRANCH],
      },
    });

    TestBed.configureTestingModule({
      imports: [CompaniesPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(CompaniesPageComponent);
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('saves updated company settings using integer basis points (including Arabic digits)', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      companyForm: {
        patchValue(v: Partial<{ tradeName: string; defaultVatPercentText: string }>): void;
      };
      saveCompany(): Promise<void>;
    };

    comp.companyForm.patchValue({
      tradeName: 'متجر النيل المحدث',
      defaultVatPercentText: '١٤٫٥',
    });
    await comp.saveCompany();
    fixture.detectChanges();

    expect(gateway.upsertMasterSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        collection: 'company',
        id: 'comp-1',
        expectedRevision: 3,
        data: expect.objectContaining({
          tradeName: 'متجر النيل المحدث',
          defaultVatRateBp: 1450,
        }),
      }),
    );
    expect(fixture.nativeElement.textContent).toContain('تم حفظ إعدادات الشركة بنجاح');
  });

  it('preserves existing branch address on edit and handles create/archive', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      editBranch(b: BranchSummary): void;
      branchForm: {
        patchValue(v: Partial<{ name: string; code: string }>): void;
        reset(v: Record<string, unknown>): void;
      };
      saveBranch(): Promise<void>;
      deleteBranch(b: BranchSummary): Promise<void>;
    };

    comp.editBranch(EXISTING_BRANCH);
    comp.branchForm.patchValue({ name: 'الفرع الرئيسي - محدث' });
    await comp.saveBranch();

    expect(gateway.upsertMasterSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        collection: 'branches',
        id: EXISTING_BRANCH.id,
        expectedRevision: 2,
        data: expect.objectContaining({
          name: 'الفرع الرئيسي - محدث',
          address: EXISTING_BRANCH.address,
          etaBranchId: '0',
        }),
      }),
    );

    comp.branchForm.reset({
      name: 'فرع التجمع',
      code: 'tagamoa',
      kind: 'store',
      phone: '+201001112233',
      etaBranchId: '',
      country: 'EG',
      governorate: '',
      regionCity: '',
      street: '',
      buildingNumber: '',
      isActive: true,
    });
    await comp.saveBranch();

    const createCall = gateway.upsertMasterSpy.mock.calls[1]?.[0];
    expect(createCall?.collection).toBe('branches');
    expect(isValidUlid(createCall!.id)).toBe(true);
    expect(createCall?.data).toEqual(
      expect.objectContaining({
        name: 'فرع التجمع',
        code: 'TAGAMOA',
        kind: 'store',
      }),
    );

    await comp.deleteBranch(EXISTING_BRANCH);
    expect(gateway.upsertMasterSpy).toHaveBeenLastCalledWith({
      collection: 'branches',
      id: EXISTING_BRANCH.id,
      expectedRevision: 2,
      delete: true,
    });
  });

  it('allows super admins to enable modules with automatic dependencies via setCompanyModules', async () => {
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'sa-1',
        email: 'sa@tashil.eg',
        displayName: 'سوبر أدمن',
        claims: { ...DEFAULT_ADMIN_CLAIMS, sa: true },
      },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: 'mem-1',
          companyName: 'متجر النيل',
          roleId: 'owner',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'NILE01',
          legalName: 'شركة النيل ش.م.م',
          tradeName: 'متجر النيل',
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
          revision: 3,
        },
      },
      modulesByCompany: {
        'comp-1': [
          { id: 'core', companyId: 'comp-1', enabled: true, revision: 1, updatedAtMs: null },
          { id: 'sync_admin', companyId: 'comp-1', enabled: true, revision: 1, updatedAtMs: null },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [CompaniesPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(CompaniesPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    expect(
      fixture.nativeElement.querySelector('[data-testid="super-admin-modules-card"]'),
    ).not.toBeNull();

    const comp = fixture.componentInstance as unknown as {
      toggleModule: (id: string, checked: boolean) => void;
      saveModules: () => Promise<void>;
    };

    // Enabling `credit` should automatically include its dependency `parties`.
    comp.toggleModule('credit', true);
    await comp.saveModules();

    expect(gateway.setCompanyModulesSpy).toHaveBeenCalledWith({
      companyId: 'comp-1',
      modules: ['core', 'credit', 'parties', 'sync_admin'],
    });
  });
});
