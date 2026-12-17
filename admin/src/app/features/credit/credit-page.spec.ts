import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { cairoBusinessDayFromMs, DAY_MS } from '../../core/utils/date-sync';
import {
  DEFAULT_ADMIN_CLAIMS,
  FakeFirebaseGateway,
} from '../../../testing/fake-firebase-gateway';
import { computeFifoAgingBuckets, CreditPageComponent } from './credit-page';

describe('CreditPageComponent & FIFO Aging (TAS2-73)', () => {
  it('allocates open receivable into 0-30, 31-60, 61-90, and 90+ buckets via FIFO', () => {
    const nowMs = Date.UTC(2026, 11, 17, 12, 0, 0);
    const buckets = computeFifoAgingBuckets(
      'customer',
      15_000, // 150.00 EGP open
      [
        {
          id: 'e1',
          companyId: 'c1',
          branchId: 'b1',
          partyType: 'customer',
          partyId: 'cust-1',
          debit: 5000,
          credit: 0,
          sourceType: 'SALE',
          sourceId: 's1',
          businessDay: '20261210',
          occurredAtMs: nowMs - 7 * DAY_MS, // 0-30
        },
        {
          id: 'e2',
          companyId: 'c1',
          branchId: 'b1',
          partyType: 'customer',
          partyId: 'cust-1',
          debit: 6000,
          credit: 0,
          sourceType: 'SALE',
          sourceId: 's2',
          businessDay: '20261101',
          occurredAtMs: nowMs - 46 * DAY_MS, // 31-60
        },
        {
          id: 'e3',
          companyId: 'c1',
          branchId: 'b1',
          partyType: 'customer',
          partyId: 'cust-1',
          debit: 10000,
          credit: 0,
          sourceType: 'SALE',
          sourceId: 's3',
          businessDay: '20260901',
          occurredAtMs: nowMs - 107 * DAY_MS, // 90+ (only 4000 remaining unpaid)
        },
      ],
      nowMs,
    );

    expect(buckets).toEqual({
      bucket0_30: 5000,
      bucket31_60: 6000,
      bucket61_90: 0,
      bucket90Plus: 4000,
    });
  });

  it('renders customer receivables, supplier payables, vouchers, and exports CSV', async () => {
    const nowMs = Date.now();
    const today = cairoBusinessDayFromMs(nowMs);
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          mods: ['core', 'parties', 'credit'],
        },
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
      customersByCompany: {
        'comp-1': [
          {
            id: 'cust-1',
            companyId: 'comp-1',
            name: 'أحمد محمود',
            phone: '01012345678',
            creditLimit: 50000,
            isActive: true,
            isDefaultCash: false,
            revision: 1,
          },
        ],
      },
      suppliersByCompany: {
        'comp-1': [
          {
            id: 'sup-1',
            companyId: 'comp-1',
            name: 'شركة التوريد المتحدة',
            phone: '01198765432',
            isActive: true,
            revision: 1,
          },
        ],
      },
      partyBalancesByCompany: {
        'comp-1': [
          {
            id: 'customer_cust-1',
            companyId: 'comp-1',
            partyType: 'customer',
            partyId: 'cust-1',
            balance: 25000, // customer owes 250.00 EGP
            revision: 1,
            updatedAtMs: nowMs,
          },
          {
            id: 'supplier_sup-1',
            companyId: 'comp-1',
            partyType: 'supplier',
            partyId: 'sup-1',
            balance: -40000, // we owe supplier 400.00 EGP
            revision: 1,
            updatedAtMs: nowMs,
          },
        ],
      },
      accountEntriesByCompany: {
        'comp-1': [
          {
            id: 'ae-1',
            companyId: 'comp-1',
            branchId: 'b1',
            partyType: 'customer',
            partyId: 'cust-1',
            debit: 25000,
            credit: 0,
            sourceType: 'SALE',
            sourceId: 's1',
            businessDay: today,
            occurredAtMs: nowMs - 5 * DAY_MS,
          },
          {
            id: 'ae-2',
            companyId: 'comp-1',
            branchId: 'b1',
            partyType: 'supplier',
            partyId: 'sup-1',
            debit: 0,
            credit: 40000,
            sourceType: 'PURCHASE',
            sourceId: 'p1',
            businessDay: today,
            occurredAtMs: nowMs - 45 * DAY_MS,
          },
        ],
      },
      vouchersByCompany: {
        'comp-1': [
          {
            id: 'v-1',
            companyId: 'comp-1',
            branchId: 'b1',
            voucherNo: 'RV-001',
            voucherType: 'receipt',
            partyType: 'customer',
            partyId: 'cust-1',
            partyName: 'أحمد محمود',
            method: 'cash',
            amount: 10000,
            businessDay: today,
            day: today,
            note: 'دفعة',
            voidOfId: null,
            deviceTime: nowMs,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [CreditPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(CreditPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;
    expect(el.querySelector('[data-testid="kpi-receivables"]')?.textContent).toContain('250.00');
    expect(el.querySelector('[data-testid="kpi-payables"]')?.textContent).toContain('400.00');
    expect(el.querySelector('[data-testid="credit-aging-table"]')?.textContent).toContain('أحمد محمود');
    expect(el.querySelector('[data-testid="credit-aging-table"]')?.textContent).toContain('شركة التوريد المتحدة');
    expect(el.querySelector('[data-testid="credit-vouchers-table"]')?.textContent).toContain('RV-001');

    const csv = fixture.componentInstance.buildExportCsv();
    expect(csv.startsWith('\uFEFF')).toBe(true);
    expect(csv).toContain('أحمد محمود');
    expect(csv).toContain('250.00');
  });
});
