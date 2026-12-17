import { BreakpointObserver } from '@angular/cdk/layout';
import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';
import { MatButtonModule } from '@angular/material/button';
import { MatDividerModule } from '@angular/material/divider';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatListModule } from '@angular/material/list';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatSidenavModule } from '@angular/material/sidenav';
import { MatToolbarModule } from '@angular/material/toolbar';
import { Router, RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { map } from 'rxjs';
import { environment } from '../../../environments/environment';
import { AuthService } from '../../core/auth/auth.service';
import { formatRoleLabel } from '../../core/models/admin.models';
import { ALL_BRANCHES_VALUE, TenantContextService } from '../../core/tenant/tenant-context.service';

export interface AdminNavItem {
  readonly path: string;
  readonly label: string;
  readonly requiredPermissions: readonly string[];
  readonly badge?: string;
}

const ADMIN_NAV_ITEMS: readonly AdminNavItem[] = [
  { path: '/overview', label: 'نظرة عامة', requiredPermissions: [] },
  {
    path: '/companies',
    label: 'الشركات والفروع',
    requiredPermissions: ['admin.settings', 'admin.branches'],
  },
  {
    path: '/members',
    label: 'المستخدمون والأدوار',
    requiredPermissions: ['admin.members', 'admin.roles'],
  },
  {
    path: '/products',
    label: 'المنتجات والأسعار',
    requiredPermissions: ['products.edit', 'products.price_change'],
  },
  {
    path: '/devices',
    label: 'أجهزة نقطة البيع',
    requiredPermissions: ['admin.devices'],
  },
  {
    path: '/reports',
    label: 'التقارير اليومية',
    requiredPermissions: ['reports.view_sales'],
  },
  {
    path: '/stock-report',
    label: 'تقرير المخزون',
    requiredPermissions: ['inventory.view', 'reports.view_sales'],
  },
  {
    path: '/best-sellers',
    label: 'الأكثر مبيعًا',
    requiredPermissions: ['reports.view_sales'],
  },
  {
    path: '/expenses',
    label: 'المصروفات',
    requiredPermissions: ['expenses.view', 'expenses.create'],
  },
  {
    path: '/credit',
    label: 'الآجل والحسابات',
    requiredPermissions: ['parties.view', 'credit.collect', 'credit.sell_on_credit'],
  },
  {
    path: '/operations',
    label: 'التدقيق والمزامنة',
    requiredPermissions: ['admin.settings'],
  },
  {
    path: '/eta',
    label: 'الإيصال الإلكتروني',
    requiredPermissions: ['admin.settings', 'eta.submit'],
  },
];

@Component({
  selector: 'tashil-admin-shell',
  imports: [
    RouterLink,
    RouterLinkActive,
    RouterOutlet,
    MatButtonModule,
    MatDividerModule,
    MatFormFieldModule,
    MatListModule,
    MatProgressBarModule,
    MatSelectModule,
    MatSidenavModule,
    MatToolbarModule,
  ],
  templateUrl: './admin-shell.html',
  styleUrl: './admin-shell.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class AdminShellComponent {
  private readonly authService = inject(AuthService);
  private readonly router = inject(Router);
  private readonly breakpointObserver = inject(BreakpointObserver);
  protected readonly tenant = inject(TenantContextService);

  protected readonly navItems = computed<readonly AdminNavItem[]>(() =>
    ADMIN_NAV_ITEMS.filter((item) =>
      this.tenant.hasAnyPermission(item.requiredPermissions),
    ),
  );
  protected readonly allBranchesValue = ALL_BRANCHES_VALUE;
  protected readonly useEmulators = environment.useEmulators;

  protected readonly isCompact = toSignal(
    this.breakpointObserver.observe('(max-width: 960px)').pipe(map((state) => state.matches)),
    { initialValue: false },
  );
  protected readonly mobileDrawerOpen = signal(false);
  protected readonly signingOut = signal(false);

  protected readonly userLabel = computed(() => {
    const profileName = this.tenant.profile()?.displayName;
    const session = this.authService.session();
    return profileName || session?.displayName || session?.email || 'حساب إداري';
  });

  protected readonly activeRoleLabel = computed(() =>
    formatRoleLabel(
      this.tenant.activeMembership()?.roleId ?? this.authService.currentClaims()?.role,
    ),
  );

  protected toggleDrawer(): void {
    this.mobileDrawerOpen.update((open) => !open);
  }

  protected closeMobileDrawer(): void {
    if (this.isCompact()) {
      this.mobileDrawerOpen.set(false);
    }
  }

  protected onCompanySelected(companyId: string): void {
    void this.tenant.selectCompany(companyId);
  }

  protected onBranchSelected(branchId: string): void {
    this.tenant.selectBranch(branchId);
  }

  protected async signOut(): Promise<void> {
    if (this.signingOut()) {
      return;
    }
    this.signingOut.set(true);
    try {
      await this.authService.signOut();
      await this.router.navigateByUrl('/login');
    } finally {
      this.signingOut.set(false);
    }
  }
}
