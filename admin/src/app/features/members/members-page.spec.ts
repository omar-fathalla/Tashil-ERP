import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { MembersPageComponent } from './members-page';

describe('MembersPageComponent', () => {
  async function setup() {
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u-owner',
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
          legalName: 'شركة النيل',
          tradeName: 'متجر النيل',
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
            id: '01JBR000000000000000000001',
            companyId: 'comp-1',
            name: 'الفرع الرئيسي',
            code: 'MAIN',
            kind: 'store',
            isActive: true,
            address: null,
          },
        ],
      },
      rolesByCompany: {
        'comp-1': [
          {
            id: 'owner',
            companyId: 'comp-1',
            name: 'المالك',
            nameEn: 'Owner',
            isSystem: true,
            permissions: [],
            maxDiscountBp: 10000,
            revision: 1,
          },
          {
            id: 'cashier',
            companyId: 'comp-1',
            name: 'كاشير',
            nameEn: 'Cashier',
            isSystem: true,
            permissions: ['pos.sell'],
            maxDiscountBp: 500,
            revision: 1,
          },
        ],
      },
      membersByCompany: {
        'comp-1': [
          {
            id: 'mem-1',
            companyId: 'comp-1',
            uid: 'u-owner',
            displayName: 'عمر',
            phone: null,
            roleId: 'owner',
            branchIds: [],
            status: 'active',
            hasPin: true,
            revision: 1,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [MembersPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(MembersPageComponent);
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('adds a linked Auth member via upsertMember and refreshes self claims when uid matches', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      memberForm: {
        setValue(v: {
          displayName: string;
          phone: string;
          uid: string;
          roleId: string;
          branchIds: string[];
          pin: string;
          status: 'active' | 'invited' | 'disabled';
        }): void;
      };
      saveMember(): Promise<void>;
    };

    comp.memberForm.setValue({
      displayName: 'كريم أمين',
      phone: '+201009998877',
      uid: 'u-owner',
      roleId: 'cashier',
      branchIds: ['01JBR000000000000000000001'],
      pin: '1234',
      status: 'active',
    });
    await comp.saveMember();
    fixture.detectChanges();

    expect(gateway.upsertMemberSpy).toHaveBeenCalledWith({
      displayName: 'كريم أمين',
      phone: '+201009998877',
      uid: 'u-owner',
      roleId: 'cashier',
      branchIds: ['01JBR000000000000000000001'],
      pin: '1234',
      status: 'active',
    });
    expect(gateway.refreshSessionClaimsSpy).toHaveBeenCalledWith(true);
    expect(fixture.nativeElement.textContent).toContain('Custom Claims');
  });

  it('creates a custom role converting Arabic-Indic discount percentage into integer basis points', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      roleForm: {
        setValue(v: { name: string; nameEn: string; maxDiscountPercentText: string }): void;
      };
      togglePermission(id: string, checked: boolean): void;
      saveRole(): Promise<void>;
    };

    comp.roleForm.setValue({
      name: 'مشرف مبيعات',
      nameEn: 'Sales Lead',
      maxDiscountPercentText: '١٢٫٥',
    });
    comp.togglePermission('pos.sell', true);
    comp.togglePermission('pos.discount', true);
    await comp.saveRole();

    expect(gateway.upsertRoleSpy).toHaveBeenCalledWith({
      name: 'مشرف مبيعات',
      nameEn: 'Sales Lead',
      permissions: ['pos.sell', 'pos.discount'],
      maxDiscountBp: 1250,
    });
  });
});
