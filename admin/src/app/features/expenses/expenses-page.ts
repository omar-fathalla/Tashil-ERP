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
import { MatSelectModule } from '@angular/material/select';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { MatTableModule } from '@angular/material/table';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  ExpenseCategorySummary,
  ExpenseRecordSummary,
} from '../../core/models/admin.models';
import {
  ALL_BRANCHES_VALUE,
  TenantContextService,
} from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { formatPiastres } from '../../core/utils/money';
import { nextUlid } from '../../core/utils/ulid';
import { buildDefaultDateWindow } from '../reports/daily-reports-page';

export const ALL_CATEGORIES_VALUE = '__ALL__';
export const DEFAULT_EXPENSES_LIMIT = 300;

export interface ExpenseCategoryBreakdownRow {
  readonly categoryId: string;
  readonly categoryName: string;
  readonly netAmount: number;
  readonly drawerAmount: number;
  readonly safeAmount: number;
  readonly activeCount: number;
  readonly voidsCount: number;
}

export interface ExpensesReportTotals {
  readonly totalExpenses: number;
  readonly drawerExpenses: number;
  readonly safeExpenses: number;
  readonly activeCount: number;
  readonly voidsCount: number;
}

function isoDateToBusinessDay(iso: string): string | null {
  const trimmed = iso.trim();
  if (/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) {
    return trimmed.replaceAll('-', '');
  }
  return null;
}

@Component({
  selector: 'tashil-expenses-page',
  imports: [
    FormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatSlideToggleModule,
    MatTableModule,
  ],
  templateUrl: './expenses-page.html',
  styleUrl: './expenses-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ExpensesPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  private readonly defaultWindow = buildDefaultDateWindow();
  protected readonly allCategoriesValue = ALL_CATEGORIES_VALUE;

  protected readonly categories = signal<readonly ExpenseCategorySummary[]>([]);
  protected readonly expenses = signal<readonly ExpenseRecordSummary[]>([]);
  protected readonly loading = signal(false);
  protected readonly saving = signal(false);
  protected readonly errorMessage = signal<string | null>(null);
  protected readonly successMessage = signal<string | null>(null);

  protected readonly newCategoryName = signal('');
  protected readonly editingCategoryId = signal<string | null>(null);
  protected readonly editingCategoryName = signal('');

  protected readonly fromDay = signal(this.defaultWindow.fromDay);
  protected readonly toDay = signal(this.defaultWindow.toDay);
  protected readonly selectedCategoryId = signal<string>(ALL_CATEGORIES_VALUE);

  protected readonly canManageCategories = computed(() =>
    this.tenant.hasAnyPermission(['expenses.create']),
  );

  protected readonly isDefaultWindow = computed(
    () =>
      this.fromDay() === this.defaultWindow.fromDay &&
      this.toDay() === this.defaultWindow.toDay,
  );

  protected readonly branchNames = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const branch of this.tenant.branches()) {
      map.set(branch.id, branch.name);
    }
    return map;
  });

  protected readonly filteredExpenses = computed<readonly ExpenseRecordSummary[]>(() => {
    const selectedBranch = this.tenant.selectedBranchId();
    const selectedCat = this.selectedCategoryId();
    return this.expenses().filter((row) => {
      if (selectedBranch !== ALL_BRANCHES_VALUE && row.branchId !== selectedBranch) {
        return false;
      }
      if (selectedCat !== ALL_CATEGORIES_VALUE && row.categoryId !== selectedCat) {
        return false;
      }
      return true;
    });
  });

  protected readonly totals = computed<ExpensesReportTotals>(() => {
    let totalExpenses = 0;
    let drawerExpenses = 0;
    let safeExpenses = 0;
    let activeCount = 0;
    let voidsCount = 0;

    for (const row of this.filteredExpenses()) {
      totalExpenses += row.amount;
      if (row.source === 'drawer') {
        drawerExpenses += row.amount;
      } else {
        safeExpenses += row.amount;
      }
      if (row.voidOfId) {
        voidsCount++;
      } else {
        activeCount++;
      }
    }

    return {
      totalExpenses,
      drawerExpenses,
      safeExpenses,
      activeCount,
      voidsCount,
    };
  });

  protected readonly byCategory = computed<readonly ExpenseCategoryBreakdownRow[]>(() => {
    const acc = new Map<
      string,
      {
        categoryName: string;
        netAmount: number;
        drawerAmount: number;
        safeAmount: number;
        activeCount: number;
        voidsCount: number;
      }
    >();

    for (const row of this.filteredExpenses()) {
      let item = acc.get(row.categoryId);
      if (!item) {
        item = {
          categoryName: row.categoryName || row.categoryId,
          netAmount: 0,
          drawerAmount: 0,
          safeAmount: 0,
          activeCount: 0,
          voidsCount: 0,
        };
        acc.set(row.categoryId, item);
      }
      item.netAmount += row.amount;
      if (row.source === 'drawer') {
        item.drawerAmount += row.amount;
      } else {
        item.safeAmount += row.amount;
      }
      if (row.voidOfId) {
        item.voidsCount++;
      } else {
        item.activeCount++;
      }
    }

    return Array.from(acc.entries())
      .map(([categoryId, data]) => ({
        categoryId,
        ...data,
      }))
      .sort(
        (a, b) =>
          b.netAmount - a.netAmount || a.categoryName.localeCompare(b.categoryName, 'ar'),
      );
  });

  protected readonly categoryBreakdownColumns = [
    'categoryName',
    'activeCount',
    'drawerAmount',
    'safeAmount',
    'netAmount',
  ] as const;

  protected readonly expenseColumns = [
    'day',
    'branch',
    'categoryName',
    'source',
    'cashierName',
    'note',
    'amount',
  ] as const;

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      const from = this.fromDay();
      const to = this.toDay();
      if (!companyId) {
        untracked(() => {
          this.categories.set([]);
          this.expenses.set([]);
        });
        return;
      }
      const fallback = buildDefaultDateWindow();
      const fromBusinessDay =
        isoDateToBusinessDay(from) ?? isoDateToBusinessDay(fallback.fromDay)!;
      const toBusinessDay =
        isoDateToBusinessDay(to) ?? isoDateToBusinessDay(fallback.toDay)!;
      void untracked(() => this.loadData(companyId, fromBusinessDay, toBusinessDay));
    });
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) return;
    const fallback = buildDefaultDateWindow();
    const fromBusinessDay =
      isoDateToBusinessDay(this.fromDay()) ?? isoDateToBusinessDay(fallback.fromDay)!;
    const toBusinessDay =
      isoDateToBusinessDay(this.toDay()) ?? isoDateToBusinessDay(fallback.toDay)!;
    await this.loadData(companyId, fromBusinessDay, toBusinessDay);
  }

  protected resetWindow(): void {
    this.fromDay.set(this.defaultWindow.fromDay);
    this.toDay.set(this.defaultWindow.toDay);
  }

  protected async createCategory(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    const name = this.newCategoryName().trim();
    if (!companyId || !name || this.saving()) return;

    this.saving.set(true);
    this.errorMessage.set(null);
    this.successMessage.set(null);
    try {
      const id = nextUlid();
      const result = await this.gateway.upsertMaster({
        collection: 'expenseCategories',
        id,
        data: { name, isActive: true },
      });
      this.categories.update((prev) =>
        [
          ...prev,
          { id, companyId, name, isActive: true, revision: result.revision },
        ].sort(
          (a, b) =>
            Number(b.isActive) - Number(a.isActive) || a.name.localeCompare(b.name, 'ar'),
        ),
      );
      this.newCategoryName.set('');
      this.successMessage.set(`تمت إضافة نوع المصروف "${name}".`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error, 'تعذّر إضافة نوع المصروف.'));
    } finally {
      this.saving.set(false);
    }
  }

  protected startEditCategory(cat: ExpenseCategorySummary): void {
    this.editingCategoryId.set(cat.id);
    this.editingCategoryName.set(cat.name);
    this.errorMessage.set(null);
    this.successMessage.set(null);
  }

  protected cancelEditCategory(): void {
    this.editingCategoryId.set(null);
    this.editingCategoryName.set('');
  }

  protected async saveEditCategory(cat: ExpenseCategorySummary): Promise<void> {
    const name = this.editingCategoryName().trim();
    if (!name || this.saving()) return;

    this.saving.set(true);
    this.errorMessage.set(null);
    this.successMessage.set(null);
    try {
      const result = await this.gateway.upsertMaster({
        collection: 'expenseCategories',
        id: cat.id,
        expectedRevision: cat.revision,
        data: { name, isActive: cat.isActive },
      });
      this.categories.update((prev) =>
        prev
          .map((item) =>
            item.id === cat.id ? { ...item, name, revision: result.revision } : item,
          )
          .sort(
            (a, b) =>
              Number(b.isActive) - Number(a.isActive) ||
              a.name.localeCompare(b.name, 'ar'),
          ),
      );
      this.editingCategoryId.set(null);
      this.editingCategoryName.set('');
      this.successMessage.set(`تم تحديث نوع المصروف "${name}".`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error, 'تعذّر تحديث نوع المصروف.'));
    } finally {
      this.saving.set(false);
    }
  }

  protected async toggleCategoryActive(
    cat: ExpenseCategorySummary,
    nextActive: boolean,
  ): Promise<void> {
    if (this.saving()) return;

    this.saving.set(true);
    this.errorMessage.set(null);
    this.successMessage.set(null);
    try {
      const result = await this.gateway.upsertMaster({
        collection: 'expenseCategories',
        id: cat.id,
        expectedRevision: cat.revision,
        data: { name: cat.name, isActive: nextActive },
      });
      this.categories.update((prev) =>
        prev
          .map((item) =>
            item.id === cat.id
              ? { ...item, isActive: nextActive, revision: result.revision }
              : item,
          )
          .sort(
            (a, b) =>
              Number(b.isActive) - Number(a.isActive) ||
              a.name.localeCompare(b.name, 'ar'),
          ),
      );
      this.successMessage.set(
        nextActive ? `تم تفعيل "${cat.name}".` : `تم تعطيل "${cat.name}".`,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error, 'تعذّر تحديث حالة النوع.'));
    } finally {
      this.saving.set(false);
    }
  }

  protected branchName(branchId: string): string {
    return this.branchNames().get(branchId) ?? branchId;
  }

  protected sourceLabel(source: string): string {
    return source === 'drawer' ? 'درج الكاش' : 'الخزنة';
  }

  protected formatMoney(piastres: number): string {
    return formatPiastres(piastres);
  }

  private async loadData(
    companyId: string,
    fromBusinessDay: string,
    toBusinessDay: string,
  ): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);
    try {
      const branchScope = this.tenant.resolvedBranchScope();
      const [categories, expenses] = await Promise.all([
        this.gateway.listExpenseCategories(companyId),
        this.gateway.listExpenses(companyId, branchScope, {
          fromBusinessDay,
          toBusinessDay,
          maxDocs: DEFAULT_EXPENSES_LIMIT,
        }),
      ]);
      this.categories.set(categories);
      this.expenses.set(expenses);
    } catch (error) {
      this.errorMessage.set(
        mapCallableErrorMessage(error, 'تعذّر تحميل بيانات المصروفات.'),
      );
    } finally {
      this.loading.set(false);
    }
  }
}
