import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import {
  DEFAULT_ADMIN_CLAIMS,
  FakeFirebaseGateway,
} from '../../../testing/fake-firebase-gateway';
import { buildDefaultDateWindow } from '../reports/daily-reports-page';
import { ExpensesPageComponent } from './expenses-page';

const BRANCH_A = '01JBR000000000000000000001';
const CAT_ELEC = '01JEXPCAT00000000000000001';
const CAT_RENT = '01JEXPCAT00000000000000002';

describe('ExpensesPageComponent (TAS2-48)', () => {
  async function setup(role: 'owner' | 'accountant' = 'owner') {
    const defaultWindow = buildDefaultDateWindow();
    const todayIso = defaultWindow.toDay;
    const todayBiz = todayIso.replaceAll('-', '');

    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: {
          ...DEFAULT_ADMIN_CLAIMS,
          role,
          mods: ['core', 'pos', 'inventory', 'products', 'reports', 'expenses'],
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
            id: 'accountant',
            companyId: 'comp-1',
            name: 'محاسب',
            nameEn: 'Accountant',
            isSystem: true,
            permissions: ['expenses.view', 'reports.view_sales'],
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
      expenseCategoriesByCompany: {
        'comp-1': [
          {
            id: CAT_ELEC,
            companyId: 'comp-1',
            name: 'كهرباء ومياه',
            isActive: true,
            revision: 1,
          },
          {
            id: CAT_RENT,
            companyId: 'comp-1',
            name: 'إيجار',
            isActive: true,
            revision: 1,
          },
        ],
      },
      expensesByCompany: {
        'comp-1': [
          {
            id: '01JEXP00000000000000000001',
            companyId: 'comp-1',
            branchId: BRANCH_A,
            expenseNo: 'EXP-D1-000001',
            businessDay: todayBiz,
            day: todayIso,
            categoryId: CAT_ELEC,
            categoryName: 'كهرباء ومياه',
            source: 'drawer',
            shiftId: '01JSH1FT000000000000000001',
            amount: 15000,
            note: 'فاتورة كهرباء',
            voidOfId: null,
            cashierName: 'أحمد',
            deviceTime: 1797415200000,
          },
          {
            id: '01JEXP00000000000000000002',
            companyId: 'comp-1',
            branchId: BRANCH_A,
            expenseNo: 'EXP-D1-000002',
            businessDay: todayBiz,
            day: todayIso,
            categoryId: CAT_RENT,
            categoryName: 'إيجار',
            source: 'safe',
            shiftId: null,
            amount: 50000,
            note: 'إيجار المحل',
            voidOfId: null,
            cashierName: 'أحمد',
            deviceTime: 1797418800000,
          },
        ],
      },
    });

    TestBed.configureTestingModule({
      imports: [ExpensesPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    const auth = TestBed.inject(AuthService);
    const tenant = TestBed.inject(TenantContextService);
    await auth.waitUntilReady();
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(ExpensesPageComponent);
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    fixture.detectChanges();
    return { fixture, tenant, gateway };
  }

  it('adds and disables expense categories via upsertMaster and renders report totals by category', async () => {
    const { fixture, gateway } = await setup('owner');
    const el = fixture.nativeElement as HTMLElement;
    const text = el.textContent ?? '';

    expect(text).toContain('المصروفات');
    expect(text).toContain('كهرباء ومياه');
    expect(text).toContain('إيجار');
    // Total = 150 + 500 = 650.00 ج.م
    expect(text).toContain('650.00 ج.م');
    expect(text).toContain('150.00 ج.م');
    expect(text).toContain('500.00 ج.م');

    // Add a new category via upsertMaster('expenseCategories')
    const comp = fixture.componentInstance as unknown as {
      newCategoryName: { set(v: string): void };
      createCategory(): Promise<void>;
      toggleCategoryActive(
        cat: { id: string; companyId: string; name: string; isActive: boolean; revision: number },
        next: boolean,
      ): Promise<void>;
      categories(): readonly { id: string; name: string; isActive: boolean; revision: number }[];
    };
    comp.newCategoryName.set('نقل وشحن');
    await comp.createCategory();
    fixture.detectChanges();

    expect(gateway.upsertMasterSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        collection: 'expenseCategories',
        data: { name: 'نقل وشحن', isActive: true },
      }),
    );

    // Disable CAT_RENT
    await comp.toggleCategoryActive(
      { id: CAT_RENT, companyId: 'comp-1', name: 'إيجار', isActive: true, revision: 1 },
      false,
    );
    fixture.detectChanges();

    expect(gateway.upsertMasterSpy).toHaveBeenLastCalledWith({
      collection: 'expenseCategories',
      id: CAT_RENT,
      expectedRevision: 1,
      data: { name: 'إيجار', isActive: false },
    });
    expect(comp.categories().find((c) => c.id === CAT_RENT)?.isActive).toBe(false);

    // Every button label is 1-2 words, single-line
    for (const btn of Array.from(el.querySelectorAll('button'))) {
      const label = (btn.textContent ?? '').trim();
      expect(label.includes('\n')).toBe(false);
      expect(label.split(/\s+/).length).toBeLessThanOrEqual(2);
    }
  });

  it('hides category management actions when role has expenses.view only', async () => {
    const { fixture } = await setup('accountant');
    const text = (fixture.nativeElement as HTMLElement).textContent ?? '';
    expect(text).toContain('تقرير المصروفات');
    expect(text).not.toContain('إضافة نوع');
  });
});
