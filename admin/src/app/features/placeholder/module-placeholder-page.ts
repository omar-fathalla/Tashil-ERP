import { ChangeDetectionStrategy, Component, inject, input } from '@angular/core';
import { MatCardModule } from '@angular/material/card';
import { TenantContextService } from '../../core/tenant/tenant-context.service';

@Component({
  selector: 'tashil-module-placeholder-page',
  imports: [MatCardModule],
  template: `
    <section class="placeholder-page" dir="rtl">
      <mat-card appearance="outlined" class="placeholder-card">
        <div class="tashil-status-badge tashil-status-badge--warning">للقراءة فقط حالياً</div>
        <h1>{{ title() }}</h1>
        <p>{{ description() }}</p>
        @if (tenant.activeCompany(); as company) {
          <p class="active-context">
            الشركة النشطة: <strong>{{ company.tradeName }}</strong>
          </p>
        }
      </mat-card>
    </section>
  `,
  styles: `
    .placeholder-card {
      padding: var(--tashil-space-5);
      border-radius: var(--tashil-radius-md);
      background-color: var(--mat-sys-surface-container-lowest);
    }
    h1 {
      margin: var(--tashil-space-3) 0 var(--tashil-space-2);
      font-size: 1.375rem;
      font-weight: 700;
    }
    p {
      margin: 0;
      color: var(--mat-sys-on-surface-variant);
    }
    .active-context {
      margin-top: var(--tashil-space-3);
      color: var(--mat-sys-on-surface);
    }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ModulePlaceholderPageComponent {
  protected readonly tenant = inject(TenantContextService);

  readonly title = input<string>('قريباً');
  readonly description = input<string>(
    'تم تجهيز هيكل التنقل والصلاحيات في هذه المرحلة، وستُضاف شاشات الإدارة الكاملة في التذكرة التالية.',
  );
}
