import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import {
  cairoBusinessDayFromMs,
  DAY_MS,
  shiftBusinessDay,
} from '../../core/utils/date-sync';
import {
  DEFAULT_ADMIN_CLAIMS,
  FakeFirebaseGateway,
} from '../../../testing/fake-firebase-gateway';
import {
  OVERVIEW_DAILY_SUMMARIES_LIMIT,
  OverviewPageComponent,
} from './overview-page';

const BRANCH_A = '01JBR000000000000000000001';
const BRANCH_B = '01JBR000000000000000000002';

describe('OverviewPageComponent (TAS2-51)', () => {
  async function setup(role: 'owner' | 'cashier_viewer' = 'owner') {
    const nowMs = Date.now();
    const today = cairoBusinessDayFromMs(nowMs);
    const threeDaysAgo = shiftBusinessDay(today, -3);
    const twentyDaysAgo = shiftBusinessDay(today, -20);

    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          role,
          mods: ['core', 'sync_admin', 'products', 'inventory', 'pos', 'reports'],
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
            id: 'cashier_viewer',
            companyId: 'comp-1',
            name: 'مشاهد مبيعات',
            nameEn: 'Sales Viewer',
            isSystem: false,
            permissions: ['reports.view_sales', 'inventory.view'],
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
      dailySummariesByCompany: {
        'comp-1': [
          {
            id: `${BRANCH_A}_${today}`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            businessDay: today,
            day: today,
            salesCount: 5,
            returnsCount: 0,
            voidsCount: 0,
            partialReturnsCount: 0,
            grossTotal: 10000,
            discountsTotal: 0,
            taxTotal: 1000,
            salesTotal: 10000,
            returnsTotal: 0,
            voidsTotal: 0,
            partialReturnsTotal: 0,
            netSalesTotal: 10000, // 100.00 EGP today
            netRevenueExVat: 9000,
            costTotal: 6000,
            grossProfit: 3000,
            expensesTotal: 500,
            netProfit: 2500,
            byPayment: { cash: 10000, card: 0, wallet: 0, credit: 0 },
            revision: 1,
          },
          {
            id: `${BRANCH_A}_${threeDaysAgo}`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            businessDay: threeDaysAgo,
            day: threeDaysAgo,
            salesCount: 8,
            returnsCount: 0,
            voidsCount: 0,
            partialReturnsCount: 0,
            grossTotal: 20000,
            discountsTotal: 0,
            taxTotal: 2000,
            salesTotal: 20000,
            returnsTotal: 0,
            voidsTotal: 0,
            partialReturnsTotal: 0,
            netSalesTotal: 20000, // +200.00 EGP in last 7d -> 300.00 EGP
            netRevenueExVat: 18000,
            costTotal: 12000,
            grossProfit: 6000,
            expensesTotal: 1000,
            netProfit: 5000,
            byPayment: { cash: 20000, card: 0, wallet: 0, credit: 0 },
            revision: 1,
          },
          {
            id: `${BRANCH_B}_${twentyDaysAgo}`,
            companyId: 'comp-1',
            branchId: BRANCH_B,
            businessDay: twentyDaysAgo,
            day: twentyDaysAgo,
            salesCount: 10,
            returnsCount: 0,
            voidsCount: 0,
            partialReturnsCount: 0,
            grossTotal: 50000,
            discountsTotal: 0,
            taxTotal: 5000,
            salesTotal: 50000,
            returnsTotal: 0,
            voidsTotal: 0,
            partialReturnsTotal: 0,
            netSalesTotal: 50000, // +500.00 EGP in last 30d -> 800.00 EGP
            netRevenueExVat: 45000,
            costTotal: 30000,
            grossProfit: 15000,
            expensesTotal: 0,
            netProfit: 15000,
            byPayment: { cash: 50000, card: 0, wallet: 0, credit: 0 },
            revision: 1,
          },
        ],
      },
      productsByCompany: {
        'comp-1': [
          {
            id: 'prod-1',
            companyId: 'comp-1',
            name: 'شاي العروسة',
            nameEn: null,
            categoryId: null,
            baseUnitId: 'u1',
            sku: 'TEA-01',
            sellingPrice: 5000, // 50 EGP
            costPrice: 3000, // 30 EGP
            vatRateBp: null,
            etaItemType: null,
            etaItemCode: null,
            etaTaxType: null,
            etaTaxSubtype: null,
            minStockMilli: 5000, // min 5 units
            trackStock: true,
            allowNegativeStock: true,
            isWeighed: false,
            isActive: true,
            units: [],
            revision: 1,
          },
          {
            id: 'prod-2',
            companyId: 'comp-1',
            name: 'سكر 1 كجم',
            nameEn: null,
            categoryId: null,
            baseUnitId: 'u1',
            sku: 'SUG-01',
            sellingPrice: 4000,
            costPrice: 2500,
            vatRateBp: null,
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
      stockLevelsByCompany: {
        'comp-1': [
          {
            id: `${BRANCH_A}_prod-1`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            productId: 'prod-1',
            quantityMilli: 3000, // 3 units <= min 5 -> low stock!
            lastSaleAtMs: nowMs,
            oversold: false,
            revision: 1,
          },
          // prod-2 has 0 stock -> out of stock!
        ],
      },
      stockAlertsByCompany: {
        'comp-1': [
          {
            id: `${BRANCH_A}_prod-2_negative`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            productId: 'prod-2',
            kind: 'negative_stock',
            quantityMilli: -1000,
            status: 'open',
            triggeredAtMs: nowMs,
            resolvedAtMs: null,
          },
        ],
      },
      devicesByCompany: {
        'comp-1': [
          {
            id: 'dev-fresh',
            companyId: 'comp-1',
            branchId: BRANCH_A,
            label: 'كاشير 1',
            serialNo: 'SN001',
            invoicePrefix: 'A1',
            status: 'active',
            revokeReason: null,
            immediateLockout: false,
            lastPushAtMs: nowMs - 2 * 60 * 60 * 1000, // 2h ago -> healthy
            revision: 1,
          },
          {
            id: 'dev-stale',
            companyId: 'comp-1',
            branchId: BRANCH_A,
            label: 'كاشير 2',
            serialNo: 'SN002',
            invoicePrefix: 'A2',
            status: 'active',
            revokeReason: null,
            immediateLockout: false,
            lastPushAtMs: nowMs - 2 * DAY_MS, // 48h ago -> STALE (>24h)
            revision: 1,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [OverviewPageComponent],
      providers: [
        provideRouter([]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(OverviewPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('displays Today, 7-day, and 30-day sales totals, stock valuation, shortages, and >24h stale device alert', async () => {
    const { fixture } = await setup('owner');
    const el: HTMLElement = fixture.nativeElement;

    expect(el.querySelector('[data-testid="kpi-sales-today"]')?.textContent).toContain('100.00');
    expect(el.querySelector('[data-testid="kpi-sales-week"]')?.textContent).toContain('300.00');
    expect(el.querySelector('[data-testid="kpi-sales-month"]')?.textContent).toContain('800.00');

    // Stock valuation: 3 units of prod-1 -> selling 150.00, cost 90.00
    // Per-branch shortages across BRANCH_A & BRANCH_B:
    //   BRANCH_A: prod-1 (low), prod-2 (out)
    //   BRANCH_B: prod-1 (out), prod-2 (out) -> 4 total (1 low + 3 out)
    expect(el.querySelector('[data-testid="kpi-stock-selling"]')?.textContent).toContain('150.00');
    expect(el.querySelector('[data-testid="kpi-stock-cost"]')?.textContent).toContain('90.00');
    expect(el.querySelector('[data-testid="kpi-stock-shortages"]')?.textContent).toContain('4');
    expect(el.querySelector('[data-testid="shortages-table"]')?.textContent).toContain('شاي العروسة');
    expect(el.querySelector('[data-testid="shortages-table"]')?.textContent).toContain('سكر 1 كجم');
    expect(el.querySelector('[data-testid="shortages-table"]')?.textContent).toContain('فرع المعادي');

    // Stale device (> 24h) triggers top warning banner and badge
    expect(el.querySelector('[data-testid="stale-devices-alert"]')?.textContent).toContain('1');
    expect(el.querySelector('[data-testid="stale-badge"]')?.textContent).toContain('متأخر +24 ساعة');
  });

  it('hides cost valuation and profit figures when user lacks profit/cost permissions', async () => {
    const { fixture } = await setup('cashier_viewer');
    const el: HTMLElement = fixture.nativeElement;

    expect(el.querySelector('[data-testid="kpi-sales-today"]')?.textContent).toContain('100.00');
    expect(el.querySelector('[data-testid="kpi-sales-today"]')?.textContent).not.toContain('صافي الربح');
    expect(el.querySelector('[data-testid="kpi-stock-cost"]')).toBeNull();
  });

  it('shows an error state instead of 0 when listDailySummaries fails (Finding 1)', async () => {
    const nowMs = Date.now();
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          mods: ['core', 'sync_admin', 'products', 'inventory', 'pos', 'reports'],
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
      devicesByCompany: {
        'comp-1': [
          {
            id: 'dev-1',
            companyId: 'comp-1',
            branchId: BRANCH_A,
            label: 'كاشير 1',
            serialNo: null,
            invoicePrefix: 'A1',
            status: 'active',
            revokeReason: null,
            immediateLockout: false,
            lastPushAtMs: nowMs - 1000,
            revision: 1,
          },
        ],
      },
    });
    gateway.listDailySummaries = async () => {
      throw new Error('permission-denied');
    };

    TestBed.configureTestingModule({
      imports: [OverviewPageComponent],
      providers: [
        provideRouter([]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(OverviewPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;
    expect(el.querySelector('[data-testid="sales-error"]')).not.toBeNull();
    expect(el.querySelector('[data-testid="kpi-sales-today"]')).toBeNull();
    // Healthy sibling section still renders normally.
    expect(el.querySelector('[data-testid="device-sync-table"]')?.textContent).toContain('كاشير 1');
  });

  it('flags an empty branch even when another branch has surplus stock (Finding 2)', async () => {
    const nowMs = Date.now();
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          mods: ['core', 'sync_admin', 'products', 'inventory', 'pos', 'reports'],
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
      productsByCompany: {
        'comp-1': [
          {
            id: 'prod-1',
            companyId: 'comp-1',
            name: 'لبن جهينة',
            nameEn: null,
            categoryId: null,
            baseUnitId: 'u1',
            sku: 'MLK-01',
            sellingPrice: 4000,
            costPrice: 3000,
            vatRateBp: null,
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
      stockLevelsByCompany: {
        'comp-1': [
          {
            id: `${BRANCH_A}_prod-1`,
            companyId: 'comp-1',
            branchId: BRANCH_A,
            productId: 'prod-1',
            quantityMilli: 20_000, // 20 units (surplus!) in BRANCH_A
            lastSaleAtMs: nowMs,
            oversold: false,
            revision: 1,
          },
          // BRANCH_B has 0 stock
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [OverviewPageComponent],
      providers: [
        provideRouter([]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(OverviewPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;
    expect(el.querySelector('[data-testid="kpi-stock-shortages"]')?.textContent).toContain('1');
    const shortagesText = el.querySelector('[data-testid="shortages-table"]')?.textContent ?? '';
    expect(shortagesText).toContain('لبن جهينة');
    expect(shortagesText).toContain('فرع المعادي');
    expect(shortagesText).not.toContain('الفرع الرئيسي');
  });

  it('shows a truncation notice when 30-day summaries hit the 500-doc query cap (Finding 4)', async () => {
    const nowMs = Date.now();
    const today = cairoBusinessDayFromMs(nowMs);
    const fullCapRows = Array.from({ length: OVERVIEW_DAILY_SUMMARIES_LIMIT }, (_, idx) => ({
      id: `b${idx}_${today}`,
      companyId: 'comp-1',
      branchId: `b${idx}`,
      businessDay: today,
      day: today,
      salesCount: 1,
      returnsCount: 0,
      voidsCount: 0,
      partialReturnsCount: 0,
      grossTotal: 100,
      discountsTotal: 0,
      taxTotal: 0,
      salesTotal: 100,
      returnsTotal: 0,
      voidsTotal: 0,
      partialReturnsTotal: 0,
      netSalesTotal: 100,
      netRevenueExVat: 100,
      costTotal: 50,
      grossProfit: 50,
      expensesTotal: 0,
      netProfit: 50,
      byPayment: { cash: 100, card: 0, wallet: 0, credit: 0 },
      revision: 1,
    }));

    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          mods: ['core', 'sync_admin', 'reports'],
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
      dailySummariesByCompany: {
        'comp-1': fullCapRows,
      },
    });

    TestBed.configureTestingModule({
      imports: [OverviewPageComponent],
      providers: [
        provideRouter([]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(OverviewPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    expect(
      fixture.nativeElement.querySelector('[data-testid="sales-truncation-banner"]'),
    ).not.toBeNull();
  });

  it('displays ETA submission deadline alert when an active device exceeds offlineWarningHours (TAS2-42)', async () => {
    const nowMs = Date.now();
    const twentyHoursAgo = nowMs - 20 * 60 * 60 * 1000;
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u-1',
        email: 'owner@tashil.app',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          mods: ['core', 'sync_admin', 'pos', 'eta'],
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
      devicesByCompany: {
        'comp-1': [
          {
            id: 'dev-1',
            companyId: 'comp-1',
            branchId: BRANCH_A,
            label: 'كاشير 1',
            serialNo: 'SN001',
            invoicePrefix: 'SUNMI01',
            status: 'active',
            revokeReason: null,
            immediateLockout: false,
            lastPushAtMs: twentyHoursAgo,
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
          clientId: 'cid-1',
          clientSecretRef: 'projects/p/secrets/s/versions/1',
          defaultItemType: 'EGS',
          defaultTaxType: 'T1',
          defaultTaxSubtype: 'V009',
          defaultUnitCode: 'EA',
          submissionDeadlineHours: 24,
          offlineWarningHours: 18,
          posSerials: {},
          revision: 1,
          updatedAtMs: nowMs,
        },
      },
    });

    TestBed.configureTestingModule({
      imports: [OverviewPageComponent],
      providers: [
        provideRouter([]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((r) => setTimeout(r, 0));

    const fixture = TestBed.createComponent(OverviewPageComponent);
    fixture.detectChanges();
    await new Promise((r) => setTimeout(r, 0));
    fixture.detectChanges();

    const alert = fixture.nativeElement.querySelector('[data-testid="eta-deadline-alert"]');
    expect(alert).not.toBeNull();
    expect(alert.textContent).toContain('18');
    expect(alert.textContent).toContain('24');
  });
});
