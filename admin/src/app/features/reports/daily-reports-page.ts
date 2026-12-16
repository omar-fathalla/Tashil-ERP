import {
  ChangeDetectionStrategy,
  Component,
  computed,
  effect,
  inject,
  signal,
  untracked,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatTableModule } from '@angular/material/table';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { DailySummaryRecord } from '../../core/models/admin.models';
import { ALL_BRANCHES_VALUE, TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { formatPiastres } from '../../core/utils/money';

export interface DailyReportTotals {
  readonly daysCount: number;
  readonly salesCount: number;
  readonly grossTotal: number;
  readonly discountsTotal: number;
  readonly taxTotal: number;
  readonly returnsTotal: number;
  readonly netSalesTotal: number;
  readonly grossProfit: number;
}

@Component({
  selector: 'tashil-daily-reports-page',
  imports: [
    FormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatTableModule,
  ],
  templateUrl: './daily-reports-page.html',
  styleUrl: './daily-reports-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class DailyReportsPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  protected readonly summaries = signal<readonly DailySummaryRecord[]>([]);
  protected readonly loading = signal(false);
  protected readonly errorMessage = signal<string | null>(null);
  protected readonly fromDay = signal('');
  protected readonly toDay = signal('');

  protected readonly canViewProfit = computed(() =>
    this.tenant.hasAnyPermission(['reports.view_profit']),
  );

  protected readonly displayedColumns = computed<readonly string[]>(() => {
    const base = [
      'day',
      'branch',
      'salesCount',
      'grossTotal',
      'discountsTotal',
      'taxTotal',
      'returnsTotal',
      'netSalesTotal',
      'byPayment',
    ];
    return this.canViewProfit() ? [...base, 'grossProfit'] : base;
  });

  protected readonly branchNames = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const branch of this.tenant.branches()) {
      map.set(branch.id, branch.name);
    }
    return map;
  });

  protected readonly filteredSummaries = computed<readonly DailySummaryRecord[]>(() => {
    const selectedBranch = this.tenant.selectedBranchId();
    const from = this.fromDay().trim();
    const to = this.toDay().trim();
    return this.summaries().filter((row) => {
      if (selectedBranch !== ALL_BRANCHES_VALUE && row.branchId !== selectedBranch) {
        return false;
      }
      if (from.length > 0 && row.day < from) {
        return false;
      }
      if (to.length > 0 && row.day > to) {
        return false;
      }
      return true;
    });
  });

  protected readonly totals = computed<DailyReportTotals>(() => {
    let salesCount = 0;
    let grossTotal = 0;
    let discountsTotal = 0;
    let taxTotal = 0;
    let returnsTotal = 0;
    let netSalesTotal = 0;
    let grossProfit = 0;

    const rows = this.filteredSummaries();
    for (const r of rows) {
      salesCount += r.salesCount;
      grossTotal += r.grossTotal;
      discountsTotal += r.discountsTotal;
      taxTotal += r.taxTotal;
      returnsTotal += r.returnsTotal;
      netSalesTotal += r.netSalesTotal;
      grossProfit += r.grossProfit;
    }

    return {
      daysCount: rows.length,
      salesCount,
      grossTotal,
      discountsTotal,
      taxTotal,
      returnsTotal,
      netSalesTotal,
      grossProfit,
    };
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      if (!companyId) {
        untracked(() => this.summaries.set([]));
        return;
      }
      void untracked(() => this.loadSummaries(companyId));
    });
  }

  protected formatMoney(piastres: number): string {
    return formatPiastres(piastres);
  }

  protected branchName(branchId: string): string {
    return this.branchNames().get(branchId) ?? branchId;
  }

  protected clearFilters(): void {
    this.fromDay.set('');
    this.toDay.set('');
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      await this.loadSummaries(companyId);
    }
  }

  private async loadSummaries(companyId: string): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);
    try {
      const scope = this.tenant.resolvedBranchScope();
      const rows = await this.gateway.listDailySummaries(companyId, scope);
      this.summaries.set(rows);
    } catch (error) {
      this.errorMessage.set(
        mapCallableErrorMessage(error, 'تعذر تحميل التقارير اليومية.'),
      );
    } finally {
      this.loading.set(false);
    }
  }
}
