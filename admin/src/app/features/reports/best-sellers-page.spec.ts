import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { BestSellersPageComponent } from './best-sellers-page';
import { buildDefaultDateWindow } from './daily-reports-page';

const BRANCH_A = '01JBR000000000000000000001';
const CAT_DRINKS = '01JCAT00000000000000000001';
const CAT_SNACKS = '01JCAT00000000000000000002';
const UNIT_PC = '01JUNT00000000000000000001';

describe('BestSellersPageComponent', () => {
  async function setup(role: 'owner' | 'salesViewer' = 'owner') {
    const win = buildDefaultDateWindow();
    const todayIso = win.toDay;
    const todayBiz = todayIso.replaceAll('-', '');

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
            id: 'salesViewer',
            companyId: 'comp-1',
            name: 'مشاهد مبيعات',
            nameEn: 'Sales Viewer',
            isSystem: false,
            permissions: ['reports.view_sales'],
            maxDiscountBp: 0,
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
        ],
      },
      categoriesByCompany: {
        'comp-1': [
          {
            id: CAT_DRINKS,
            companyId: 'comp-1',
            name: 'مشروبات',
            parentId: null,
            sortOrder: 1,
            isActive: true,
            revision: 1,
          },
          {
            id: CAT_SNACKS,
            companyId: 'comp-1',
            name: 'مقرمشات',
            parentId: null,
            sortOrder: 2,
            isActive: true,
            revision: 1,
          },
        ],
      },
      unitsByCompany: {
        'comp-1': [
          {
            id: UNIT_PC,
            companyId: 'comp-1',
            name: 'قطعة',
            etaUnitCode: 'EA',
            decimals: 0,
            revision: 1,
          },
        ],
      },
      productsByCompany: {
        'comp-1': [
          {
            id: 'p-cola',
            companyId: 'comp-1',
            name: 'كولا 1 لتر',
            nameEn: 'Cola',
            categoryId: CAT_DRINKS,
            baseUnitId: UNIT_PC,
            sku: 'DRK-001',
            sellingPrice: 2000,
            costPrice: 1200,
            vatRateBp: 0,
            etaItemType: null,
            etaItemCode: null,
            etaTaxType: null,
            etaTaxSubtype: null,
            minStockMilli: 5000,
            trackStock: true,
            allowNegativeStock: true,
            isWeighed: false,
            isActive: true,
            units: [],
            revision: 1,
          },
          {
            id: 'p-chips',
            companyId: 'comp-1',
            name: 'شيبسي عائلي',
            nameEn: 'Chips',
            categoryId: CAT_SNACKS,
            baseUnitId: UNIT_PC,
            sku: 'SNK-002',
            sellingPrice: 3000,
            costPrice: 1000,
            vatRateBp: 0,
            etaItemType: null,
            etaItemCode: null,
            etaTaxType: null,
            etaTaxSubtype: null,
            minStockMilli: 5000,
            trackStock: true,
            allowNegativeStock: true,
            isWeighed: false,
            isActive: true,
            units: [],
            revision: 1,
          },
        ],
      },
      dailyProductSalesByCompany: {
        'comp-1': [
          {
            // Higher quantity (10 pcs), lower profit (2000)
            id: `${BRANCH_A}_${todayBiz}_p-cola`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            businessDay: todayBiz,
            day: todayIso,
            productId: 'p-cola',
            productName: 'كولا 1 لتر',
            soldQuantityMilli: 12000,
            returnedQuantityMilli: 2000,
            netQuantityMilli: 10000,
            salesLineCount: 5,
            returnsLineCount: 1,
            salesTotal: 24000,
            returnsTotal: 4000,
            netSalesTotal: 20000,
            taxTotal: 0,
            netRevenueExVat: 20000,
            costTotal: 18000,
            grossProfit: 2000,
            revision: 1,
          },
          {
            // Lower quantity (4 pcs), higher revenue (24000) and higher profit (14000)
            id: `${BRANCH_A}_${todayBiz}_p-chips`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            businessDay: todayBiz,
            day: todayIso,
            productId: 'p-chips',
            productName: 'شيبسي عائلي',
            soldQuantityMilli: 4000,
            returnedQuantityMilli: 0,
            netQuantityMilli: 4000,
            salesLineCount: 2,
            returnsLineCount: 0,
            salesTotal: 24000,
            returnsTotal: 0,
            netSalesTotal: 24000,
            taxTotal: 0,
            netRevenueExVat: 24000,
            costTotal: 10000,
            grossProfit: 14000,
            revision: 1,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [BestSellersPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    const auth = TestBed.inject(AuthService);
    const tenant = TestBed.inject(TenantContextService);
    await auth.waitUntilReady();
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(BestSellersPageComponent);
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    fixture.detectChanges();
    return { fixture, tenant, gateway };
  }

  it('ranks by quantity, revenue, and profit, filters by category, and exports CSV with profit for owner', async () => {
    const { fixture } = await setup('owner');
    const text = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(text).toContain('الأكثر مبيعًا');
    // Total net sales: 20000 + 24000 = 44000 (440.00 ج.م)
    expect(text).toContain('440.00 ج.م');
    // Total gross profit: 2000 + 14000 = 16000 (160.00 ج.م)
    expect(text).toContain('160.00 ج.م');

    // Default sort = quantity -> Cola (#1) before Chips (#2)
    const qtyCsv = fixture.componentInstance.buildExportCsv();
    expect(qtyCsv.startsWith('\uFEFF')).toBe(true);
    expect(qtyCsv).toContain('إجمالي الربح (ج.م)');
    expect(qtyCsv.indexOf('كولا 1 لتر')).toBeLessThan(qtyCsv.indexOf('شيبسي عائلي'));

    // Sort by profit -> Chips (#1) before Cola (#2)
    const comp = fixture.componentInstance as unknown as {
      sortBy: { set(v: string): void };
      categoryFilter: { set(v: string): void };
    };
    comp.sortBy.set('profit');
    fixture.detectChanges();
    const profitCsv = fixture.componentInstance.buildExportCsv();
    expect(profitCsv.indexOf('شيبسي عائلي')).toBeLessThan(profitCsv.indexOf('كولا 1 لتر'));

    // Filter by Drinks category -> only Cola
    comp.categoryFilter.set(CAT_DRINKS);
    fixture.detectChanges();
    const drinksCsv = fixture.componentInstance.buildExportCsv();
    expect(drinksCsv).toContain('كولا 1 لتر');
    expect(drinksCsv).not.toContain('شيبسي عائلي');
  });

  it('hides profit KPI, columns, and CSV profit data without reports.view_profit and enforces 1-2 word nowrap buttons', async () => {
    const { fixture } = await setup('salesViewer');
    const el = fixture.nativeElement as HTMLElement;
    const text = el.textContent ?? '';

    expect(text).toContain('440.00 ج.م');
    expect(text).not.toContain('إجمالي الربح');

    const csv = fixture.componentInstance.buildExportCsv();
    expect(csv).not.toContain('إجمالي الربح');
    expect(csv).not.toContain('التكلفة');

    const buttons = Array.from(el.querySelectorAll('button'));
    expect(buttons.length).toBeGreaterThanOrEqual(3);
    for (const btn of buttons) {
      const label = (btn.textContent ?? '').trim();
      expect(label.includes('\n')).toBe(false);
      expect(label.split(/\s+/).length).toBeLessThanOrEqual(2);
    }
  });

  it('aggregates >1500 paginated records without silent truncation, and shows partial-results banner & disables CSV when hard cap is exceeded', async () => {
    const { fixture, gateway } = await setup('owner');
    const win = buildDefaultDateWindow();
    const todayIso = win.toDay;
    const todayBiz = todayIso.replaceAll('-', '');

    // Seed 2,000 dailyProductSales records (> old 1,500 limit, < 10,000 cap)
    const many = Array.from({ length: 2000 }, (_, i) => ({
      id: `${BRANCH_A}_${todayBiz}_p-${i}`,
      companyId: 'comp-1',
      branchId: BRANCH_A,
      businessDay: todayBiz,
      day: todayIso,
      productId: i % 2 === 0 ? 'p-cola' : 'p-chips',
      productName: i % 2 === 0 ? 'كولا 1 لتر' : 'شيبسي عائلي',
      soldQuantityMilli: 1000,
      returnedQuantityMilli: 0,
      netQuantityMilli: 1000,
      salesLineCount: 1,
      returnsLineCount: 0,
      salesTotal: 100,
      returnsTotal: 0,
      netSalesTotal: 100,
      taxTotal: 0,
      netRevenueExVat: 100,
      costTotal: 60,
      grossProfit: 40,
      revision: 1,
    }));
    gateway.dailyProductSalesByCompany['comp-1'] = many;

    const comp = fixture.componentInstance as unknown as {
      refresh(): Promise<void>;
      queryLimit: { set(v: number): void };
      truncated(): boolean;
    };

    // Full aggregation of all 2,000 docs (2000 * 100 = 200000 -> 2,000.00 ج.م)
    await comp.refresh();
    fixture.detectChanges();
    const fullText = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(comp.truncated()).toBe(false);
    expect(fullText).toContain('2,000.00 ج.م');
    expect(fullText).not.toContain('النتائج جزئية');

    // Now lower hard cap below dataset size -> truncated = true, banner visible, CSV disabled!
    comp.queryLimit.set(500);
    await comp.refresh();
    fixture.detectChanges();
    const el = fixture.nativeElement as HTMLElement;
    expect(comp.truncated()).toBe(true);
    expect(el.textContent ?? '').toContain('النتائج جزئية');
    const csvBtn = Array.from(el.querySelectorAll('button')).find((b) =>
      (b.textContent ?? '').includes('تصدير CSV'),
    );
    expect(csvBtn).toBeDefined();
    expect(csvBtn?.disabled).toBe(true);
  });
});
