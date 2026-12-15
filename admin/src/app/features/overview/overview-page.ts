import { ChangeDetectionStrategy, Component, computed, inject } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatChipsModule } from '@angular/material/chips';
import { AuthService } from '../../core/auth/auth.service';
import { formatRoleLabel } from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';

@Component({
  selector: 'tashil-overview-page',
  imports: [MatButtonModule, MatCardModule, MatChipsModule],
  templateUrl: './overview-page.html',
  styleUrl: './overview-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class OverviewPageComponent {
  protected readonly tenant = inject(TenantContextService);
  private readonly authService = inject(AuthService);

  protected readonly claims = this.authService.currentClaims;

  protected readonly activeRoleLabel = computed(() =>
    formatRoleLabel(
      this.tenant.activeMembership()?.roleId ?? this.authService.currentClaims()?.role,
    ),
  );

  protected readonly vatPercentLabel = computed(() => {
    const company = this.tenant.activeCompany();
    if (!company) {
      return '—';
    }
    const percent = company.defaultVatRateBp / 100;
    return `${percent}% (${company.pricesIncludeVat ? 'شامل الضريبة' : 'غير شامل الضريبة'})`;
  });

  protected reloadTenant(): void {
    void this.tenant.reload();
  }
}
