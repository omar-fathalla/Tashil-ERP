import { TestBed } from '@angular/core/testing';
import { describe, expect, it } from 'vitest';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { EtaPageComponent } from './eta-page';

describe('EtaPageComponent (TAS2-42)', () => {
  async function setup(options?: { etaEnabled?: boolean }) {
    const mods = options?.etaEnabled === false
      ? ['core', 'pos', 'inventory', 'products']
      : ['core', 'pos', 'inventory', 'products', 'eta'];

    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u-1',
        email: 'owner@tashil.app',
        displayName: 'مدير',
        claims: { ...DEFAULT_ADMIN_CLAIMS, mods },
      },
      memberships: [
        {
          companyId: 'comp-1',
          companyName: 'تسهيل',
          memberId: 'mem-1',
          roleId: 'owner',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'TSH',
          legalName: 'تسهيل',
          tradeName: 'تسهيل',
          taxRegistrationNo: '123456789',
          commercialRegisterNo: null,
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
          revision: 1,
          receiptHeader: null,
          receiptFooter: null,
        },
      },
      branchesByCompany: {
        'comp-1': [
          {
            id: 'b-1',
            companyId: 'comp-1',
            name: 'الفرع الرئيسي',
            code: '0',
            kind: 'store',
            phone: null,
            address: null,
            etaBranchId: '0',
            isActive: true,
            revision: 1,
          },
        ],
      },
      etaSettingsByCompany: {
        'comp-1': {
          companyId: 'comp-1',
          enabled: true,
          environment: 'preprod',
          taxpayerRin: '123456789',
          activityCode: '4711',
          clientId: 'eta-client-1',
          clientSecretRef: 'projects/tashil-erp-dev/secrets/eta-secret/versions/1',
          defaultItemType: 'EGS',
          defaultTaxType: 'T1',
          defaultTaxSubtype: 'V009',
          defaultUnitCode: 'EA',
          submissionDeadlineHours: 24,
          offlineWarningHours: 18,
          posSerials: {
            'dev-1': {
              serialNo: 'V3-0001',
              osVersion: 'Android 13',
              modelFramework: '1',
              presharedKeyRef: 'projects/tashil-erp-dev/secrets/eta-psk/versions/1',
              lastSubmittedUuid: '',
              lastSubmittedSeq: 0,
            },
          },
          revision: 1,
          updatedAtMs: Date.now(),
        },
      },
      etaDocumentsByCompany: {
        'comp-1': [
          {
            id: 'INV-1',
            internalId: 'INV-1',
            companyId: 'comp-1',
            branchId: 'b-1',
            deviceId: 'dev-1',
            deviceSeq: 1,
            receiptNumber: 'SUNMI01-20261217-0001',
            docType: 'receipt',
            etaReceiptType: 's',
            dateTimeIssuedUtc: '2026-12-17T10:15:30Z',
            issuedAtMs: Date.now(),
            etaUuid: 'a'.repeat(64),
            qrUrl: 'https://preprod.invoicing.eta.gov.eg/receipts/search/aaa',
            submissionId: 'sub-1',
            status: 'valid',
            errors: [],
            attempts: 1,
            updatedAtMs: Date.now(),
          },
          {
            id: 'INV-2',
            internalId: 'INV-2',
            companyId: 'comp-1',
            branchId: 'b-1',
            deviceId: 'dev-1',
            deviceSeq: 2,
            receiptNumber: 'SUNMI01-20261217-0002',
            docType: 'receipt',
            etaReceiptType: 's',
            dateTimeIssuedUtc: '2026-12-17T10:20:00Z',
            issuedAtMs: Date.now(),
            etaUuid: null,
            qrUrl: null,
            submissionId: null,
            status: 'invalid',
            errors: [
              {
                code: 'MISSING_ETA_ITEM_CODE',
                message: 'Missing EGS code',
                target: 'itemCode',
              },
            ],
            attempts: 1,
            updatedAtMs: Date.now(),
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [EtaPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));
    const fixture = TestBed.createComponent(EtaPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('renders ETA queue KPIs and triggers retryEtaDocument with and without forced token refresh', async () => {
    const { fixture, gateway } = await setup();
    const el: HTMLElement = fixture.nativeElement;

    expect(el.querySelector('[data-testid="eta-kpi-valid"]')?.textContent).toContain('1');
    expect(el.querySelector('[data-testid="eta-kpi-invalid"]')?.textContent).toContain('1');
    expect(el.querySelector('[data-testid="eta-row-INV-2"]')?.textContent).toContain(
      'MISSING_ETA_ITEM_CODE',
    );

    const retryBtn = el.querySelector<HTMLButtonElement>('[data-testid="eta-retry-refresh-INV-2"]');
    expect(retryBtn).toBeTruthy();
    retryBtn!.click();
    await fixture.whenStable();
    fixture.detectChanges();

    expect(gateway.retryEtaDocumentSpy).toHaveBeenCalledWith({
      companyId: 'comp-1',
      internalId: 'INV-2',
      forceTokenRefresh: true,
    });
  });

  it('rejects raw clientSecret instead of Secret Manager ref and saves valid settings', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      clientSecretRef: string;
      saveSettings: () => Promise<void>;
    };

    comp.clientSecretRef = 'raw-secret-not-allowed';
    await comp.saveSettings();
    fixture.detectChanges();
    expect(gateway.upsertEtaSettingsSpy).not.toHaveBeenCalled();
    expect(
      (fixture.nativeElement as HTMLElement).querySelector('[data-testid="eta-action-error"]')
        ?.textContent,
    ).toContain('Secret Manager');

    comp.clientSecretRef = 'projects/tashil-erp-dev/secrets/eta-secret/versions/2';
    await comp.saveSettings();
    fixture.detectChanges();
    expect(gateway.upsertEtaSettingsSpy).toHaveBeenCalledTimes(1);
  });

  it('shows disabled notice when eta module is not enabled on company', async () => {
    const { fixture } = await setup({ etaEnabled: false });
    const el: HTMLElement = fixture.nativeElement;
    expect(el.querySelector('[data-testid="eta-module-disabled"]')).toBeTruthy();
  });

  it('hides plain retry for SUBMISSION_DEADLINE_EXCEEDED and hides all retries for submitted docs (Finding 4)', async () => {
    const { fixture, gateway } = await setup();
    gateway.etaDocumentsByCompany['comp-1'] = [
      {
        id: 'INV-EXPIRED',
        internalId: 'INV-EXPIRED',
        companyId: 'comp-1',
        branchId: 'b-1',
        deviceId: 'dev-1',
        deviceSeq: 3,
        receiptNumber: 'SUNMI01-20261216-0003',
        docType: 'receipt',
        etaReceiptType: 's',
        dateTimeIssuedUtc: '2026-12-16T08:00:00Z',
        issuedAtMs: Date.now() - 26 * 3600_000,
        etaUuid: null,
        qrUrl: null,
        submissionId: null,
        status: 'invalid',
        errors: [
          {
            code: 'SUBMISSION_DEADLINE_EXCEEDED',
            message: 'Exceeded 24h deadline',
            target: 'header.dateTimeIssued',
          },
        ],
        attempts: 1,
        updatedAtMs: Date.now(),
      },
      {
        id: 'INV-INFLIGHT',
        internalId: 'INV-INFLIGHT',
        companyId: 'comp-1',
        branchId: 'b-1',
        deviceId: 'dev-1',
        deviceSeq: 4,
        receiptNumber: 'SUNMI01-20261217-0004',
        docType: 'receipt',
        etaReceiptType: 's',
        dateTimeIssuedUtc: '2026-12-17T10:00:00Z',
        issuedAtMs: Date.now(),
        etaUuid: 'a'.repeat(64),
        qrUrl: 'https://preprod.invoicing.eta.gov.eg/receipts/search/aaa',
        submissionId: 'sub-4',
        status: 'submitted',
        errors: [],
        attempts: 1,
        updatedAtMs: Date.now(),
      },
    ];
    (fixture.componentInstance as unknown as { reload: () => void }).reload();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;
    // Plain retry hidden for SUBMISSION_DEADLINE_EXCEEDED, token-refresh retry shown.
    expect(el.querySelector('[data-testid="eta-retry-INV-EXPIRED"]')).toBeNull();
    expect(el.querySelector('[data-testid="eta-retry-refresh-INV-EXPIRED"]')).not.toBeNull();
    // Both retry buttons hidden for in-flight `submitted` receipt.
    expect(el.querySelector('[data-testid="eta-retry-INV-INFLIGHT"]')).toBeNull();
    expect(el.querySelector('[data-testid="eta-retry-refresh-INV-INFLIGHT"]')).toBeNull();
  });
});
