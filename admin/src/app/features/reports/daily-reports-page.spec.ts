import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import {
  buildDefaultDateWindow,
  DailyReportsPageComponent,
  DEFAULT_DAILY_REPORTS_LIMIT,
} from './daily-reports-page';

const BRANCH_A = '01JBR000000000000000000001';
const BRANCH_B = '01JBR000000000000000000002';

describe('DailyReportsPageComponent', () => {
  async function setup(role: 'owner' | 'manager' = 'owner') {
    const defaultWindow = buildDefaultDateWindow();
    const todayIso = defaultWindow.toDay;
    const todayBiz = todayIso.replaceAll('-', '');
    const fromIso = defaultWindow.fromDay;
    const fromBiz = fromIso.replaceAll('-', '');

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
            id: `${BRANCH_A}_${todayBiz}`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            businessDay: todayBiz,
            day: todayIso,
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
            expensesTotal: 2500,
            netProfit: 4500,
            byPayment: { cash: 11400, card: 6000, wallet: 4260, credit: 0 },
            revision: 1,
          },
          {
            id: `${BRANCH_B}_${fromBiz}`,
            companyId: 'comp-1',
            branchId: BRANCH_B,
            businessDay: fromBiz,
            day: fromIso,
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
            expensesTotal: 1000,
            netProfit: 5000,
            byPayment: { cash: 15000, card: 0, wallet: 0, credit: 0 },
            revision: 1,
          },
          {
            // Older than default 31-day window -> excluded by server query!
            id: `${BRANCH_A}_20240101`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            businessDay: '20240101',
            day: '2024-01-01',
            salesCount: 99,
            returnsCount: 0,
            voidsCount: 0,
            partialReturnsCount: 0,
            grossTotal: 99900,
            discountsTotal: 0,
            taxTotal: 0,
            salesTotal: 99900,
            returnsTotal: 0,
            voidsTotal: 0,
            partialReturnsTotal: 0,
            netSalesTotal: 99900,
            netRevenueExVat: 99900,
            costTotal: 50000,
            grossProfit: 49900,
            expensesTotal: 0,
            netProfit: 49900,
            byPayment: { cash: 99900, card: 0, wallet: 0, credit: 0 },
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
    return { fixture, tenant, gateway, defaultWindow };
  }

  it('queries bounded 31-day window on server, excludes older docs, and refetches when date filters change', async () => {
    const { fixture, tenant, gateway, defaultWindow } = await setup('owner');
    const text = (fixture.nativeElement as HTMLElement).textContent ?? '';

    expect(gateway.listDailySummariesSpy).toHaveBeenCalledWith('comp-1', [], {
      fromBusinessDay: defaultWindow.fromDay.replaceAll('-', ''),
      toBusinessDay: defaultWindow.toDay.replaceAll('-', ''),
      maxDocs: DEFAULT_DAILY_REPORTS_LIMIT,
    });

    expect(text).toContain('التقارير اليومية');
    expect(text).toContain('الفرع الرئيسي');
    expect(text).toContain('فرع المعادي');
    // Older 2024-01-01 doc excluded by bounded server query
    expect(text).not.toContain('2024-01-01');
    // Combined net sales: 21660 + 15000 = 36660 -> 366.60 ج.م
    expect(text).toContain('366.60 ج.م');
    // Owner sees gross profit (7000 + 6000 = 130.00 ج.م), expenses (35.00 ج.م),
    // and net profit (130.00 - 35.00 = 95.00 ج.م)
    expect(text).toContain('الربح التقريبي');
    expect(text).toContain('130.00 ج.م');
    expect(text).toContain('إجمالي المصروفات');
    expect(text).toContain('35.00 ج.م');
    expect(text).toContain('صافي الربح');
    expect(text).toContain('95.00 ج.م');

    // Change date filters -> triggers fresh bounded server query for 2024-01-01!
    const comp = fixture.componentInstance as unknown as {
      fromDay: { set(v: string): void };
      toDay: { set(v: string): void };
    };
    comp.fromDay.set('2024-01-01');
    comp.toDay.set('2024-01-01');
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    fixture.detectChanges();

    expect(gateway.listDailySummariesSpy).toHaveBeenLastCalledWith('comp-1', [], {
      fromBusinessDay: '20240101',
      toBusinessDay: '20240101',
      maxDocs: DEFAULT_DAILY_REPORTS_LIMIT,
    });
    const historicalText = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(historicalText).toContain('2024-01-01');
    expect(historicalText).toContain('999.00 ج.م');

    // Branch filter via TenantContextService
    tenant.selectBranch(BRANCH_B);
    fixture.detectChanges();
    const emptyBranchText = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(emptyBranchText).toContain('لا توجد ملخصات يومية');
  });

  it('hides profit column when role lacks reports.view_profit and enforces 1-2 word nowrap button labels', async () => {
    const { fixture } = await setup('manager');
    const el = fixture.nativeElement as HTMLElement;
    const text = el.textContent ?? '';

    expect(text).toContain('الفرع الرئيسي');
    expect(text).not.toContain('الربح التقريبي');
    expect(text).not.toContain('صافي الربح');

    const buttons = Array.from(el.querySelectorAll('button'));
    expect(buttons.length).toBeGreaterThanOrEqual(2);
    for (const btn of buttons) {
      const label = (btn.textContent ?? '').trim();
      expect(label.includes('\n')).toBe(false);
      expect(label.split(/\s+/).length).toBeLessThanOrEqual(2);
    }
  });
});
