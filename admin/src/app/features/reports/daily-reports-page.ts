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

export const DEFAULT_DAILY_REPORTS_WINDOW_DAYS = 31;
export const DEFAULT_DAILY_REPORTS_LIMIT = 300;

export interface DailyReportTotals {
  readonly daysCount: number;
  readonly salesCount: number;
  readonly grossTotal: number;
  readonly discountsTotal: number;
  readonly taxTotal: number;
  readonly returnsTotal: number;
  readonly netSalesTotal: number;
  readonly grossProfit: number;
  readonly expensesTotal: number;
  readonly netProfit: number;
}

function formatCairoIsoDate(date: Date): string {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Cairo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(date);
  const year = parts.find((p) => p.type === 'year')?.value ?? '1970';
  const month = parts.find((p) => p.type === 'month')?.value ?? '01';
  const day = parts.find((p) => p.type === 'day')?.value ?? '01';
  return `${year}-${month}-${day}`;
}

export function buildDefaultDateWindow(now: Date = new Date()): {
  readonly fromDay: string;
  readonly toDay: string;
} {
  const toDay = formatCairoIsoDate(now);
  const start = new Date(now.getTime() - (DEFAULT_DAILY_REPORTS_WINDOW_DAYS - 1) * 86_400_000);
  const fromDay = formatCairoIsoDate(start);
  return { fromDay, toDay };
}

function isoDateToBusinessDay(iso: string): string | null {
  const trimmed = iso.trim();
  if (/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) {
    return trimmed.replaceAll('-', '');
  }
  return null;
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

  private readonly defaultWindow = buildDefaultDateWindow();
  protected readonly summaries = signal<readonly DailySummaryRecord[]>([]);
  protected readonly loading = signal(false);
  protected readonly errorMessage = signal<string | null>(null);
  protected readonly fromDay = signal(this.defaultWindow.fromDay);
  protected readonly toDay = signal(this.defaultWindow.toDay);

  protected readonly isDefaultWindow = computed(
    () =>
      this.fromDay() === this.defaultWindow.fromDay &&
      this.toDay() === this.defaultWindow.toDay,
  );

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
    return this.canViewProfit()
      ? [...base, 'grossProfit', 'expensesTotal', 'netProfit']
      : base;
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
    return this.summaries().filter(
      (row) => selectedBranch === ALL_BRANCHES_VALUE || row.branchId === selectedBranch,
    );
  });

  protected readonly totals = computed<DailyReportTotals>(() => {
    let salesCount = 0;
    let grossTotal = 0;
    let discountsTotal = 0;
    let taxTotal = 0;
    let returnsTotal = 0;
    let netSalesTotal = 0;
    let grossProfit = 0;
    let expensesTotal = 0;

    const rows = this.filteredSummaries();
    for (const r of rows) {
      salesCount += r.salesCount;
      grossTotal += r.grossTotal;
      discountsTotal += r.discountsTotal;
      taxTotal += r.taxTotal;
      returnsTotal += r.returnsTotal;
      netSalesTotal += r.netSalesTotal;
      grossProfit += r.grossProfit;
      expensesTotal += r.expensesTotal;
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
      expensesTotal,
      netProfit: grossProfit - expensesTotal,
    };
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      const from = this.fromDay();
      const to = this.toDay();
      if (!companyId) {
        untracked(() => this.summaries.set([]));
        return;
      }
      const fallback = buildDefaultDateWindow();
      const fromBusinessDay =
        isoDateToBusinessDay(from) ?? isoDateToBusinessDay(fallback.fromDay)!;
      const toBusinessDay =
        isoDateToBusinessDay(to) ?? isoDateToBusinessDay(fallback.toDay)!;
      void untracked(() =>
        this.loadSummaries(companyId, fromBusinessDay, toBusinessDay),
      );
    });
  }

  protected formatMoney(piastres: number): string {
    return formatPiastres(piastres);
  }

  protected branchName(branchId: string): string {
    return this.branchNames().get(branchId) ?? branchId;
  }

  protected resetWindow(): void {
    this.fromDay.set(this.defaultWindow.fromDay);
    this.toDay.set(this.defaultWindow.toDay);
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) return;
    const fallback = buildDefaultDateWindow();
    const fromBusinessDay =
      isoDateToBusinessDay(this.fromDay()) ?? isoDateToBusinessDay(fallback.fromDay)!;
    const toBusinessDay =
      isoDateToBusinessDay(this.toDay()) ?? isoDateToBusinessDay(fallback.toDay)!;
    await this.loadSummaries(companyId, fromBusinessDay, toBusinessDay);
  }

  private async loadSummaries(
    companyId: string,
    fromBusinessDay: string,
    toBusinessDay: string,
  ): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);
    try {
      const scope = this.tenant.resolvedBranchScope();
      const rows = await this.gateway.listDailySummaries(companyId, scope, {
        fromBusinessDay,
        toBusinessDay,
        maxDocs: DEFAULT_DAILY_REPORTS_LIMIT,
      });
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
