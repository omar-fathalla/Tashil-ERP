import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { DevicesPageComponent } from './devices-page';

const BRANCH_ID = '01JBR000000000000000000001';
const DEVICE_ID = '01JDEV00000000000000000001';

describe('DevicesPageComponent', () => {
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
            id: BRANCH_ID,
            companyId: 'comp-1',
            name: 'الفرع الرئيسي',
            code: 'MAIN',
            kind: 'store',
            isActive: true,
            address: null,
          },
        ],
      },
      devicesByCompany: {
        'comp-1': [
          {
            id: DEVICE_ID,
            companyId: 'comp-1',
            branchId: BRANCH_ID,
            label: 'SUNMI V3 #1',
            serialNo: 'SN-1001',
            invoicePrefix: 'D01',
            status: 'active',
            revokeReason: null,
            immediateLockout: false,
            revision: 1,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [DevicesPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(DevicesPageComponent);
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('activates a POS device by activation code and displays returned invoicePrefix', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      activateForm: {
        setValue(v: {
          branchId: string;
          label: string;
          serialNo: string;
          activationCode: string;
        }): void;
      };
      activate(): Promise<void>;
    };

    comp.activateForm.setValue({
      branchId: BRANCH_ID,
      label: 'كاشير 2 - SUNMI V3',
      serialNo: 'SN-2002',
      activationCode: 'QR_ACTIVATION_CODE_123456',
    });
    await comp.activate();
    fixture.detectChanges();

    expect(gateway.activateDeviceSpy).toHaveBeenCalledWith({
      branchId: BRANCH_ID,
      label: 'كاشير 2 - SUNMI V3',
      serialNo: 'SN-2002',
      activationCode: 'QR_ACTIVATION_CODE_123456',
    });
    expect(fixture.nativeElement.textContent).toContain('DEV-01');
    expect(fixture.nativeElement.textContent).toContain('QR_ACTIVATION_CODE_123456');
  });

  it('revokes an active device with reason and immediateLockout option', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      openRevoke(d: {
        id: string;
        companyId: string;
        branchId: string;
        label: string;
        serialNo: string | null;
        invoicePrefix: string;
        status: string;
        revokeReason: string | null;
        immediateLockout: boolean;
        revision: number;
      }): void;
      revokeForm: { setValue(v: { reason: string; immediateLockout: boolean }): void };
      confirmRevoke(): Promise<void>;
    };

    comp.openRevoke({
      id: DEVICE_ID,
      companyId: 'comp-1',
      branchId: BRANCH_ID,
      label: 'SUNMI V3 #1',
      serialNo: 'SN-1001',
      invoicePrefix: 'D01',
      status: 'active',
      revokeReason: null,
      immediateLockout: false,
      revision: 1,
    });
    comp.revokeForm.setValue({
      reason: 'فقدان الجهاز في الفرع',
      immediateLockout: true,
    });
    await comp.confirmRevoke();
    fixture.detectChanges();

    expect(gateway.revokeDeviceSpy).toHaveBeenCalledWith({
      deviceId: DEVICE_ID,
      reason: 'فقدان الجهاز في الفرع',
      immediateLockout: true,
    });
    expect(fixture.nativeElement.textContent).toContain('وقفل حسابه فوراً');
  });
});
