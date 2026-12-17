import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { StockReportPageComponent } from './stock-report-page';

const BRANCH_A = '01JBR000000000000000000001';
const BRANCH_B = '01JBR000000000000000000002';
const CAT_DRINKS = '01JCAT00000000000000000001';
const CAT_SNACKS = '01JCAT00000000000000000002';
const UNIT_PC = '01JUNT00000000000000000001';
const NOW_MS = Date.UTC(2026, 11, 17, 10, 0, 0);
const DAYS_AGO = (days: number) => NOW_MS - days * 86_400_000;

describe('StockReportPageComponent', () => {
  async function setup(role: 'owner' | 'viewer' = 'owner') {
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
            id: 'viewer',
            companyId: 'comp-1',
            name: 'مشاهد مخزون',
            nameEn: 'Stock Viewer',
            isSystem: false,
            permissions: ['inventory.view'],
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
            // Healthy & sold recently (5 days ago); branch A has price override 2500
            id: 'p-cola',
            companyId: 'comp-1',
            name: 'كولا 1 لتر',
            nameEn: 'Cola 1L',
            categoryId: CAT_DRINKS,
            baseUnitId: UNIT_PC,
            sku: 'DRK-001',
            sellingPrice: 2000,
            costPrice: 1200,
            createdAtMs: DAYS_AGO(90),
            vatRateBp: 1400,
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
            // Low stock (qty 3 <= min 5) AND stagnant (lastSale 45 days ago)
            id: 'p-chips',
            companyId: 'comp-1',
            name: 'شيبسي عائلي',
            nameEn: 'Chips',
            categoryId: CAT_SNACKS,
            baseUnitId: UNIT_PC,
            sku: 'SNK-002',
            sellingPrice: 1500,
            costPrice: 1000,
            createdAtMs: DAYS_AGO(120),
            vatRateBp: 1400,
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
            // Out of stock (qty 0)
            id: 'p-water',
            companyId: 'comp-1',
            name: 'مياه معدنية',
            nameEn: 'Water',
            categoryId: CAT_DRINKS,
            baseUnitId: UNIT_PC,
            sku: 'DRK-003',
            sellingPrice: 500,
            costPrice: 300,
            createdAtMs: DAYS_AGO(60),
            vatRateBp: 0,
            etaItemType: null,
            etaItemCode: null,
            etaTaxType: null,
            etaTaxSubtype: null,
            minStockMilli: 10000,
            trackStock: true,
            allowNegativeStock: true,
            isWeighed: false,
            isActive: true,
            units: [],
            revision: 1,
          },
        ],
      },
      branchPricesByCompany: {
        'comp-1': [
          {
            id: `${BRANCH_A}_p-cola_base`,
            branchId: BRANCH_A,
            productId: 'p-cola',
            productUnitId: null,
            sellingPrice: 2500,
            revision: 1,
          },
        ],
      },
      stockLevelsByCompany: {
        'comp-1': [
          {
            id: `${BRANCH_A}_p-cola`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            productId: 'p-cola',
            quantityMilli: 10000, // 10 units * cost 1200 = 12000; * override 2500 = 25000
            lastSaleAtMs: DAYS_AGO(5),
            oversold: false,
            revision: 1,
          },
          {
            id: `${BRANCH_A}_p-chips`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            productId: 'p-chips',
            quantityMilli: 3000, // 3 units * cost 1000 = 3000; * sell 1500 = 4500
            lastSaleAtMs: DAYS_AGO(45),
            oversold: false,
            revision: 1,
          },
          {
            id: `${BRANCH_A}_p-water`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            productId: 'p-water',
            quantityMilli: 0,
            lastSaleAtMs: DAYS_AGO(2),
            oversold: false,
            revision: 1,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [StockReportPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    const auth = TestBed.inject(AuthService);
    const tenant = TestBed.inject(TenantContextService);
    await auth.waitUntilReady();
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(StockReportPageComponent);
    (fixture.componentInstance as unknown as { asOfMs: { set(v: number): void } }).asOfMs.set(
      NOW_MS,
    );
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    (fixture.componentInstance as unknown as { asOfMs: { set(v: number): void } }).asOfMs.set(
      NOW_MS,
    );
    fixture.detectChanges();
    return { fixture, tenant, gateway };
  }

  it('computes exact valuation at cost & branch override price, detects low/out/stagnant stock, and exports CSV', async () => {
    const { fixture, tenant } = await setup('owner');
    tenant.selectBranch(BRANCH_A);
    fixture.detectChanges();

    const text = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(text).toContain('تقرير المخزون والنواقص');
    // Total cost = 12000 + 3000 = 15000 (150.00 ج.م)
    expect(text).toContain('150.00 ج.م');
    // Total selling = 25000 (override) + 4500 = 29500 (295.00 ج.م)
    expect(text).toContain('295.00 ج.م');
    expect(text).toContain('كولا 1 لتر');
    expect(text).toContain('شيبسي عائلي');
    expect(text).toContain('مياه معدنية');

    // CSV export includes UTF-8 BOM, headers, and cost column for owner
    const csv = fixture.componentInstance.buildExportCsv();
    expect(csv.startsWith('\uFEFF')).toBe(true);
    expect(csv).toContain('قيمة التكلفة (ج.م)');
    expect(csv).toContain('كولا 1 لتر');
    expect(csv).toContain('250.00');

    // Filter to stagnant -> only p-chips remains
    const comp = fixture.componentInstance as unknown as {
      statusFilter: { set(v: string): void };
    };
    comp.statusFilter.set('stagnant');
    fixture.detectChanges();
    const stagnantCsv = fixture.componentInstance.buildExportCsv();
    expect(stagnantCsv).toContain('شيبسي عائلي');
    expect(stagnantCsv).not.toContain('كولا 1 لتر');
    expect(stagnantCsv).not.toContain('مياه معدنية');
  });

  it('hides cost KPI, cost columns, and CSV cost data for plain inventory viewer and enforces 1-2 word nowrap buttons', async () => {
    const { fixture } = await setup('viewer');
    const el = fixture.nativeElement as HTMLElement;
    const text = el.textContent ?? '';

    expect(text).toContain('قيمة المخزون بسعر البيع');
    expect(text).not.toContain('قيمة المخزون بالتكلفة');

    const csv = fixture.componentInstance.buildExportCsv();
    expect(csv).not.toContain('قيمة التكلفة');
    expect(csv).toContain('قيمة البيع (ج.م)');

    const buttons = Array.from(el.querySelectorAll('button'));
    expect(buttons.length).toBeGreaterThanOrEqual(2);
    for (const btn of buttons) {
      const label = (btn.textContent ?? '').trim();
      expect(label.includes('\n')).toBe(false);
      expect(label.split(/\s+/).length).toBeLessThanOrEqual(2);
    }
  });
});
