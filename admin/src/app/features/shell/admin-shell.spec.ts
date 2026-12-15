import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { OverviewPageComponent } from '../overview/overview-page';
import { AdminShellComponent } from './admin-shell';

describe('AdminShellComponent & OverviewPageComponent', () => {
  async function setup(seed: ConstructorParameters<typeof FakeFirebaseGateway>[0]) {
    const gateway = new FakeFirebaseGateway(seed);
    TestBed.configureTestingModule({
      imports: [AdminShellComponent, OverviewPageComponent],
      providers: [
        provideRouter([
          { path: 'overview', component: OverviewPageComponent },
          { path: 'login', component: OverviewPageComponent },
          { path: 'companies', component: OverviewPageComponent },
          { path: 'members', component: OverviewPageComponent },
          { path: 'products', component: OverviewPageComponent },
        ]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });

    const authService = TestBed.inject(AuthService);
    const tenant = TestBed.inject(TenantContextService);
    await authService.waitUntilReady();
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    return { gateway, tenant };
  }

  it('renders RTL read-only shell, active company overview, and branch filtering', async () => {
    const { tenant } = await setup({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: DEFAULT_ADMIN_CLAIMS,
      },
      profile: { displayName: 'عمر فتح الله', defaultCompanyId: 'comp-1' },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: 'm1',
          companyName: 'متجر النيل',
          roleId: 'owner',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'NILE01',
          legalName: 'شركة النيل للتجارة',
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
            id: 'b1',
            companyId: 'comp-1',
            name: 'فرع وسط البلد',
            code: 'DTWN',
            kind: 'store',
            isActive: true,
          },
          {
            id: 'b2',
            companyId: 'comp-1',
            name: 'مخزن العبور',
            code: 'OBOUR',
            kind: 'warehouse',
            isActive: false,
          },
        ],
      },
    });

    const shellFixture = TestBed.createComponent(AdminShellComponent);
    shellFixture.detectChanges();
    const shellEl = shellFixture.nativeElement as HTMLElement;

    expect(shellEl.querySelector('mat-sidenav-container')?.getAttribute('dir')).toBe('rtl');
    expect(shellEl.textContent).toContain('وضع القراءة فقط مفعل في هذه المرحلة');
    expect(shellEl.textContent).toContain('عمر فتح الله');
    expect(shellEl.textContent).toContain('مالك الشركة');

    const overviewFixture = TestBed.createComponent(OverviewPageComponent);
    overviewFixture.detectChanges();
    const overviewEl = overviewFixture.nativeElement as HTMLElement;

    expect(overviewEl.textContent).toContain('متجر النيل');
    expect(overviewEl.textContent).toContain('14% (شامل الضريبة)');
    expect(overviewEl.querySelectorAll('tbody tr')).toHaveLength(2);

    tenant.selectBranch('b1');
    overviewFixture.detectChanges();
    expect(overviewEl.querySelectorAll('tbody tr')).toHaveLength(1);
    expect(overviewEl.textContent).toContain('فرع وسط البلد');
  });

  it('shows empty state cleanly when user has no active company memberships', async () => {
    await setup({
      initialSession: {
        uid: 'u-empty',
        email: 'new@tashil.eg',
        displayName: 'مستخدم جديد',
        claims: { ...DEFAULT_ADMIN_CLAIMS, cid: undefined, mods: [] },
      },
      memberships: [],
    });

    const fixture = TestBed.createComponent(OverviewPageComponent);
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('لا توجد شركات مرتبطة بهذا الحساب');
  });
});
