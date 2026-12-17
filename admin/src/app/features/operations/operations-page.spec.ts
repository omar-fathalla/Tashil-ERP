import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import {
  DEFAULT_ADMIN_CLAIMS,
  FakeFirebaseGateway,
} from '../../../testing/fake-firebase-gateway';
import { OperationsPageComponent } from './operations-page';

describe('OperationsPageComponent (TAS2-73 AC #2)', () => {
  async function setup() {
    const nowMs = Date.now();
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
      deadLettersByCompany: {
        'comp-1': [
          {
            id: 'dev1_42',
            companyId: 'comp-1',
            branchId: 'b1',
            deviceId: 'dev1',
            seq: 42,
            collection: 'sales',
            docId: 'sale-42',
            reason: 'hash_conflict',
            status: 'open',
            resolutionNote: null,
            resolvedBy: null,
            deviceTimeMs: nowMs,
            createdAtMs: nowMs,
            resolvedAtMs: null,
          },
        ],
      },
      projectionFailuresByCompany: {
        'comp-1': [
          {
            id: 'sales_sale-99',
            companyId: 'comp-1',
            branchId: 'b1',
            collection: 'sales',
            docId: 'sale-99',
            deviceId: 'dev1',
            deviceSeq: 99,
            errorKind: 'transient',
            errorMessage: 'DEADLINE_EXCEEDED',
            status: 'failed',
            attempts: 3,
            manualRetries: 0,
            resolutionNote: null,
            firstFailedAtMs: nowMs,
            lastFailedAtMs: nowMs,
            resolvedAtMs: null,
          },
        ],
      },
      auditLogsByCompany: {
        'comp-1': [
          {
            id: 'aud-1',
            companyId: 'comp-1',
            branchId: 'b1',
            action: 'sync.seq_gap',
            targetType: 'device',
            targetId: 'dev1',
            actorMemberId: 'device_dev1',
            details: { lastAckedSeq: 12 },
            createdAtMs: nowMs,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [OperationsPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(OperationsPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('displays open dead letters and resolves one via resolveDeadLetter callable', async () => {
    const { fixture, gateway } = await setup();
    const el: HTMLElement = fixture.nativeElement;

    expect(el.querySelector('[data-testid="kpi-open-dead-letters"]')?.textContent).toContain('1');
    expect(el.querySelector('[data-testid="dead-letters-table"]')?.textContent).toContain('hash_conflict');

    const openBtn = el.querySelector<HTMLButtonElement>('[data-testid="resolve-dl-dev1_42"]');
    expect(openBtn).not.toBeNull();
    openBtn!.click();
    fixture.detectChanges();

    const confirmBtn = el.querySelector<HTMLButtonElement>('[data-testid="confirm-resolve-btn"]');
    expect(confirmBtn).not.toBeNull();
    confirmBtn!.click();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    expect(gateway.resolveDeadLetterSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        companyId: 'comp-1',
        deadLetterId: 'dev1_42',
      }),
    );
    expect(el.querySelector('[data-testid="kpi-open-dead-letters"]')?.textContent).toContain('0');
  });

  it('retries a failed projection failure via retryProjectionFailure callable', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      handleProjectionFailure: (
        failure: { id: string; docId: string },
        action: 'retry' | 'dismiss',
      ) => Promise<void>;
    };

    await comp.handleProjectionFailure(
      { id: 'sales_sale-99', docId: 'sale-99' },
      'retry',
    );
    fixture.detectChanges();

    expect(gateway.retryProjectionFailureSpy).toHaveBeenCalledWith({
      companyId: 'comp-1',
      failureId: 'sales_sale-99',
      action: 'retry',
    });
    expect(
      fixture.nativeElement.querySelector('[data-testid="kpi-active-failures"]')?.textContent,
    ).toContain('0');
  });
});
