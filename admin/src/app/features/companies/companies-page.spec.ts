import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { isValidUlid } from '../../core/utils/ulid';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { CompaniesPageComponent } from './companies-page';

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
        'comp-1': [
          {
            id: '01JBR000000000000000000001',
            companyId: 'comp-1',
            name: 'الفرع الرئيسي',
            code: 'MAIN',
            kind: 'store',
            isActive: true,
            revision: 2,
          },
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
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(CompaniesPageComponent);
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('saves updated company settings through upsertMaster with expectedRevision', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      companyForm: {
        patchValue(v: Partial<{ tradeName: string; defaultVatPercent: number }>): void;
      };
      saveCompany(): Promise<void>;
    };

    comp.companyForm.patchValue({ tradeName: 'متجر النيل المحدث', defaultVatPercent: 10 });
    await comp.saveCompany();
    fixture.detectChanges();

    expect(gateway.upsertMasterSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        collection: 'company',
        id: 'comp-1',
        expectedRevision: 3,
        data: expect.objectContaining({
          tradeName: 'متجر النيل المحدث',
          defaultVatRateBp: 1000,
        }),
      }),
    );
    expect(fixture.nativeElement.textContent).toContain('تم حفظ إعدادات الشركة بنجاح');
  });

  it('creates a new branch with valid ULID and archives an existing branch', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      branchForm: {
        setValue(v: {
          name: string;
          code: string;
          kind: 'store' | 'warehouse';
          phone: string;
          etaBranchId: string;
          isActive: boolean;
        }): void;
      };
      saveBranch(): Promise<void>;
      deleteBranch(b: {
        id: string;
        companyId: string;
        name: string;
        code: string;
        kind: string;
        isActive: boolean;
        revision?: number;
      }): Promise<void>;
    };

    comp.branchForm.setValue({
      name: 'فرع التجمع',
      code: 'tagamoa',
      kind: 'store',
      phone: '+201001112233',
      etaBranchId: '',
      isActive: true,
    });
    await comp.saveBranch();

    const createCall = gateway.upsertMasterSpy.mock.calls[0]?.[0];
    expect(createCall?.collection).toBe('branches');
    expect(isValidUlid(createCall!.id)).toBe(true);
    expect(createCall?.data).toEqual(
      expect.objectContaining({
        name: 'فرع التجمع',
        code: 'TAGAMOA',
        kind: 'store',
      }),
    );

    await comp.deleteBranch({
      id: '01JBR000000000000000000001',
      companyId: 'comp-1',
      name: 'الفرع الرئيسي',
      code: 'MAIN',
      kind: 'store',
      isActive: true,
      revision: 2,
    });
    expect(gateway.upsertMasterSpy).toHaveBeenLastCalledWith({
      collection: 'branches',
      id: '01JBR000000000000000000001',
      expectedRevision: 2,
      delete: true,
    });
  });
});
