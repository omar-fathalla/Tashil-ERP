import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { DailyReportsPageComponent } from './daily-reports-page';

const BRANCH_A = '01JBR000000000000000000001';
const BRANCH_B = '01JBR000000000000000000002';

describe('DailyReportsPageComponent', () => {
  async function setup(role: 'owner' | 'manager' = 'owner') {
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          role,
          mods: ['core', 'pos', 'inventory', 'products', 'reports'],
        },
      },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: 'mem-1',
          companyName: 'متجر النيل',
          roleId: role,
          status: 'active',
        },
      ],
      rolesByCompany: {
        'comp-1': [
          {
            id: 'manager',
            companyId: 'comp-1',
            name: 'مدير فرع',
            nameEn: 'Manager',
            isSystem: true,
            permissions: ['reports.view_sales'],
            maxDiscountBp: 2000,
            revision: 1,
          },
        ],
      },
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
            id: BRANCH_A,
            companyId: 'comp-1',
            name: 'الفرع الرئيسي',
            code: 'MAIN',
            kind: 'store',
            isActive: true,
            address: null,
          },
          {
            id: BRANCH_B,
            companyId: 'comp-1',
            name: 'فرع المعادي',
            code: 'MAAD',
            kind: 'store',
            isActive: true,
            address: null,
          },
        ],
      },
      dailySummariesByCompany: {
        'comp-1': [
          {
            id: `${BRANCH_A}_20261216`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            businessDay: '20261216',
            day: '2026-12-16',
            salesCount: 3,
            returnsCount: 2,
            voidsCount: 1,
            partialReturnsCount: 1,
            grossTotal: 34200,
            discountsTotal: 1140,
            taxTotal: 2660,
            salesTotal: 33060,
            returnsTotal: 11400,
            voidsTotal: 5700,
            partialReturnsTotal: 5700,
            netSalesTotal: 21660,
            netRevenueExVat: 19000,
            costTotal: 12000,
            grossProfit: 7000,
            expensesTotal: 0,
            byPayment: { cash: 11400, card: 6000, wallet: 4260, credit: 0 },
            revision: 1,
          },
          {
            id: `${BRANCH_B}_20261215`,
            companyId: 'comp-1',
            branchId: BRANCH_B,
            businessDay: '20261215',
            day: '2026-12-15',
            salesCount: 2,
            returnsCount: 0,
            voidsCount: 0,
            partialReturnsCount: 0,
            grossTotal: 15000,
            discountsTotal: 0,
            taxTotal: 0,
            salesTotal: 15000,
            returnsTotal: 0,
            voidsTotal: 0,
            partialReturnsTotal: 0,
            netSalesTotal: 15000,
            netRevenueExVat: 15000,
            costTotal: 9000,
            grossProfit: 6000,
            expensesTotal: 0,
            byPayment: { cash: 15000, card: 0, wallet: 0, credit: 0 },
            revision: 1,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [DailyReportsPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    const auth = TestBed.inject(AuthService);
    const tenant = TestBed.inject(TenantContextService);
    await auth.waitUntilReady();
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(DailyReportsPageComponent);
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    fixture.detectChanges();
    return { fixture, tenant };
  }

  it('renders daily summary table per branch with exact integer piastre formatting and KPI totals', async () => {
    const { fixture, tenant } = await setup('owner');
    const text = (fixture.nativeElement as HTMLElement).textContent ?? '';

    expect(text).toContain('التقارير اليومية');
    expect(text).toContain('الفرع الرئيسي');
    expect(text).toContain('فرع المعادي');
    expect(text).toContain('2026-12-16');
    expect(text).toContain('2026-12-15');
    // Combined net sales: 21660 + 15000 = 36660 -> 366.60 ج.م
    expect(text).toContain('366.60 ج.م');
    // Owner sees gross profit column (7000 + 6000 = 130.00 ج.م)
    expect(text).toContain('الربح التقريبي');
    expect(text).toContain('130.00 ج.م');

    // Filter to Branch A via TenantContextService
    tenant.selectBranch(BRANCH_A);
    fixture.detectChanges();
    const filteredText = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(filteredText).toContain('216.60 ج.م');
    expect(filteredText).not.toContain('فرع المعادي');
  });

  it('hides profit column when role lacks reports.view_profit and enforces 1-2 word nowrap button labels', async () => {
    const { fixture } = await setup('manager');
    const el = fixture.nativeElement as HTMLElement;
    const text = el.textContent ?? '';

    expect(text).toContain('الفرع الرئيسي');
    expect(text).not.toContain('الربح التقريبي');

    const buttons = Array.from(el.querySelectorAll('button'));
    expect(buttons.length).toBeGreaterThanOrEqual(2);
    for (const btn of buttons) {
      const label = (btn.textContent ?? '').trim();
      expect(label.includes('\n')).toBe(false);
      expect(label.split(/\s+/).length).toBeLessThanOrEqual(2);
    }
  });
});
