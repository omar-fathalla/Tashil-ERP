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

interface AdminNavItem {
  readonly path: string;
  readonly label: string;
  readonly badge?: string;
}

const ADMIN_NAV_ITEMS: readonly AdminNavItem[] = [
  { path: '/overview', label: 'نظرة عامة' },
  { path: '/companies', label: 'الشركات والإعدادات', badge: 'قريباً' },
  { path: '/members', label: 'المستخدمون والأدوار', badge: 'قريباً' },
  { path: '/products', label: 'المنتجات والأصناف', badge: 'قريباً' },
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

  protected readonly navItems = ADMIN_NAV_ITEMS;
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
