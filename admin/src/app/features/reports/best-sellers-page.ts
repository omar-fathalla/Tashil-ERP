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
import { MatTableModule } from '@angular/material/table';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  CategorySummary,
  DailyProductSalesRecord,
  ProductSummary,
  UnitSummary,
} from '../../core/models/admin.models';
import { ALL_BRANCHES_VALUE, TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { buildCsvContent, downloadCsvFile } from '../../core/utils/csv';
import { formatMilli, formatPiastres, formatPiastresAmount } from '../../core/utils/money';
import { buildDefaultDateWindow } from './daily-reports-page';
import { UNCATEGORIZED_KEY } from './stock-report-page';

export const BEST_SELLERS_TOP_LIMIT = 20;
export const DEFAULT_BEST_SELLERS_QUERY_LIMIT = 10_000;

export type BestSellersSortBy = 'quantity' | 'revenue' | 'profit';

export interface BestSellerProductView {
  readonly rank: number;
  readonly productId: string;
  readonly productName: string;
  readonly sku: string | null;
  readonly categoryKey: string;
  readonly categoryName: string;
  readonly unitName: string;
  readonly soldQuantityMilli: number;
  readonly returnedQuantityMilli: number;
  readonly netQuantityMilli: number;
  readonly salesLineCount: number;
  readonly netSalesTotal: number;
  readonly taxTotal: number;
  readonly netRevenueExVat: number;
  readonly costTotal: number;
  readonly grossProfit: number;
}

export interface CategoryProfitView {
  readonly categoryKey: string;
  readonly categoryName: string;
  readonly productCount: number;
  readonly netQuantityMilli: number;
  readonly netSalesTotal: number;
  readonly netRevenueExVat: number;
  readonly costTotal: number;
  readonly grossProfit: number;
}

export interface BestSellersTotals {
  readonly productsSoldCount: number;
  readonly totalNetSales: number;
  readonly totalNetRevenueExVat: number;
  readonly totalCost: number;
  readonly totalGrossProfit: number;
}

function isoDateToBusinessDay(iso: string): string | null {
  const trimmed = iso.trim();
  if (/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) {
    return trimmed.replaceAll('-', '');
  }
  return null;
}

@Component({
  selector: 'tashil-best-sellers-page',
  imports: [
    FormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatTableModule,
  ],
  templateUrl: './best-sellers-page.html',
  styleUrl: './best-sellers-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class BestSellersPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  private readonly defaultWindow = buildDefaultDateWindow();
  protected readonly records = signal<readonly DailyProductSalesRecord[]>([]);
  protected readonly products = signal<readonly ProductSummary[]>([]);
  protected readonly categories = signal<readonly CategorySummary[]>([]);
  protected readonly units = signal<readonly UnitSummary[]>([]);

  protected readonly loading = signal(false);
  protected readonly errorMessage = signal<string | null>(null);
  protected readonly truncated = signal(false);
  protected readonly queryLimit = signal(DEFAULT_BEST_SELLERS_QUERY_LIMIT);

  protected readonly fromDay = signal(this.defaultWindow.fromDay);
  protected readonly toDay = signal(this.defaultWindow.toDay);
  protected readonly sortBy = signal<BestSellersSortBy>('quantity');
  protected readonly categoryFilter = signal<string>('all');

  protected readonly isDefaultWindow = computed(
    () =>
      this.fromDay() === this.defaultWindow.fromDay &&
      this.toDay() === this.defaultWindow.toDay,
  );

  protected readonly canViewProfit = computed(() =>
    this.tenant.hasAnyPermission(['reports.view_profit']),
  );

  protected readonly canExport = computed(() =>
    this.tenant.hasAnyPermission(['reports.export', 'reports.view_sales']),
  );

  protected readonly effectiveSortBy = computed<BestSellersSortBy>(() => {
    const current = this.sortBy();
    if (!this.canViewProfit() && current === 'profit') {
      return 'revenue';
    }
    return current;
  });

  protected readonly categoryColumns = computed<readonly string[]>(() => {
    const base = ['categoryName', 'productCount', 'netSalesTotal'];
    return this.canViewProfit()
      ? [...base, 'netRevenueExVat', 'costTotal', 'grossProfit']
      : base;
  });

  protected readonly itemColumns = computed<readonly string[]>(() => {
    const base = ['rank', 'product', 'category', 'netQuantity', 'netSalesTotal'];
    return this.canViewProfit()
      ? [...base, 'netRevenueExVat', 'costTotal', 'grossProfit']
      : base;
  });

  protected readonly aggregatedProducts = computed<readonly BestSellerProductView[]>(() => {
    const selectedBranch = this.tenant.selectedBranchId();

    const productById = new Map<string, ProductSummary>();
    for (const p of this.products()) {
      productById.set(p.id, p);
    }
    const categoryNames = new Map<string, string>();
    for (const c of this.categories()) {
      categoryNames.set(c.id, c.name);
    }
    const unitNames = new Map<string, string>();
    for (const u of this.units()) {
      unitNames.set(u.id, u.name);
    }

    const byProduct = new Map<
      string,
      {
        productId: string;
        productName: string;
        soldQty: number;
        returnedQty: number;
        netQty: number;
        salesLines: number;
        netSales: number;
        tax: number;
        netRevExVat: number;
        cost: number;
        grossProfit: number;
      }
    >();

    for (const r of this.records()) {
      if (selectedBranch !== ALL_BRANCHES_VALUE && r.branchId !== selectedBranch) {
        continue;
      }
      let acc = byProduct.get(r.productId);
      if (!acc) {
        acc = {
          productId: r.productId,
          productName: r.productName,
          soldQty: 0,
          returnedQty: 0,
          netQty: 0,
          salesLines: 0,
          netSales: 0,
          tax: 0,
          netRevExVat: 0,
          cost: 0,
          grossProfit: 0,
        };
        byProduct.set(r.productId, acc);
      }
      acc.soldQty += r.soldQuantityMilli;
      acc.returnedQty += r.returnedQuantityMilli;
      acc.netQty += r.netQuantityMilli;
      acc.salesLines += r.salesLineCount;
      acc.netSales += r.netSalesTotal;
      acc.tax += r.taxTotal;
      acc.netRevExVat += r.netRevenueExVat;
      acc.cost += r.costTotal;
      acc.grossProfit += r.grossProfit;
    }

    return Array.from(byProduct.values()).map((a) => {
      const prod = productById.get(a.productId);
      const cleanCatId =
        prod?.categoryId && prod.categoryId.trim().length > 0
          ? prod.categoryId.trim()
          : null;
      const categoryKey = cleanCatId ?? UNCATEGORIZED_KEY;
      const categoryName =
        cleanCatId === null
          ? 'بدون تصنيف'
          : (categoryNames.get(cleanCatId) ?? 'بدون تصنيف');
      const unitName = prod ? (unitNames.get(prod.baseUnitId) ?? 'قطعة') : 'قطعة';
      return {
        rank: 0,
        productId: a.productId,
        productName: prod?.name || a.productName,
        sku: prod?.sku ?? null,
        categoryKey,
        categoryName,
        unitName,
        soldQuantityMilli: a.soldQty,
        returnedQuantityMilli: a.returnedQty,
        netQuantityMilli: a.netQty,
        salesLineCount: a.salesLines,
        netSalesTotal: a.netSales,
        taxTotal: a.tax,
        netRevenueExVat: a.netRevExVat,
        costTotal: a.cost,
        grossProfit: a.grossProfit,
      };
    });
  });

  protected readonly totals = computed<BestSellersTotals>(() => {
    let totalNetSales = 0;
    let totalNetRevenueExVat = 0;
    let totalCost = 0;
    let totalGrossProfit = 0;
    const rows = this.aggregatedProducts();
    for (const r of rows) {
      totalNetSales += r.netSalesTotal;
      totalNetRevenueExVat += r.netRevenueExVat;
      totalCost += r.costTotal;
      totalGrossProfit += r.grossProfit;
    }
    return {
      productsSoldCount: rows.length,
      totalNetSales,
      totalNetRevenueExVat,
      totalCost,
      totalGrossProfit,
    };
  });

  protected readonly byCategory = computed<readonly CategoryProfitView[]>(() => {
    const map = new Map<
      string,
      {
        categoryKey: string;
        categoryName: string;
        productCount: number;
        netQuantityMilli: number;
        netSalesTotal: number;
        netRevenueExVat: number;
        costTotal: number;
        grossProfit: number;
      }
    >();

    for (const r of this.aggregatedProducts()) {
      let acc = map.get(r.categoryKey);
      if (!acc) {
        acc = {
          categoryKey: r.categoryKey,
          categoryName: r.categoryName,
          productCount: 0,
          netQuantityMilli: 0,
          netSalesTotal: 0,
          netRevenueExVat: 0,
          costTotal: 0,
          grossProfit: 0,
        };
        map.set(r.categoryKey, acc);
      }
      acc.productCount += 1;
      acc.netQuantityMilli += r.netQuantityMilli;
      acc.netSalesTotal += r.netSalesTotal;
      acc.netRevenueExVat += r.netRevenueExVat;
      acc.costTotal += r.costTotal;
      acc.grossProfit += r.grossProfit;
    }

    return Array.from(map.values()).sort(
      (a, b) =>
        b.netSalesTotal - a.netSalesTotal ||
        a.categoryName.localeCompare(b.categoryName, 'ar'),
    );
  });

  protected readonly topProducts = computed<readonly BestSellerProductView[]>(() => {
    const catKey = this.categoryFilter();
    const sort = this.effectiveSortBy();
    const filtered = this.aggregatedProducts()
      .filter((r) => catKey === 'all' || r.categoryKey === catKey)
      .sort((a, b) => {
        const primary =
          sort === 'quantity'
            ? b.netQuantityMilli - a.netQuantityMilli
            : sort === 'revenue'
              ? b.netSalesTotal - a.netSalesTotal
              : b.grossProfit - a.grossProfit;
        if (primary !== 0) return primary;
        const tie = b.netSalesTotal - a.netSalesTotal;
        if (tie !== 0) return tie;
        return a.productName.localeCompare(b.productName, 'ar');
      })
      .slice(0, BEST_SELLERS_TOP_LIMIT);

    return filtered.map((row, idx) => ({ ...row, rank: idx + 1 }));
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      const from = this.fromDay();
      const to = this.toDay();
      if (!companyId) {
        untracked(() => {
          this.records.set([]);
          this.truncated.set(false);
          this.products.set([]);
          this.categories.set([]);
          this.units.set([]);
        });
        return;
      }
      const fallback = buildDefaultDateWindow();
      const fromBusinessDay =
        isoDateToBusinessDay(from) ?? isoDateToBusinessDay(fallback.fromDay)!;
      const toBusinessDay =
        isoDateToBusinessDay(to) ?? isoDateToBusinessDay(fallback.toDay)!;
      void untracked(() =>
        this.loadData(companyId, fromBusinessDay, toBusinessDay),
      );
    });
  }

  protected formatMoney(piastres: number): string {
    return formatPiastres(piastres);
  }

  protected formatQty(milli: number): string {
    return formatMilli(milli);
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
    await this.loadData(companyId, fromBusinessDay, toBusinessDay);
  }

  /** Builds UTF-8 BOM RFC-4180 CSV respecting RBAC (omits cost/profit when unauthorized). */
  buildExportCsv(): string {
    const includeProfit = this.canViewProfit();
    const headers = includeProfit
      ? [
          'الترتيب',
          'الصنف',
          'SKU',
          'التصنيف',
          'الوحدة',
          'صافي الكمية',
          'صافي المبيعات (ج.م)',
          'الإيراد بدون ضريبة (ج.م)',
          'التكلفة (ج.م)',
          'إجمالي الربح (ج.م)',
        ]
      : [
          'الترتيب',
          'الصنف',
          'SKU',
          'التصنيف',
          'الوحدة',
          'صافي الكمية',
          'صافي المبيعات (ج.م)',
        ];

    const rows = this.topProducts().map((r) => {
      const base = [
        r.rank,
        r.productName,
        r.sku ?? '',
        r.categoryName,
        r.unitName,
        formatMilli(r.netQuantityMilli),
        formatPiastresAmount(r.netSalesTotal),
      ];
      return includeProfit
        ? [
            ...base,
            formatPiastresAmount(r.netRevenueExVat),
            formatPiastresAmount(r.costTotal),
            formatPiastresAmount(r.grossProfit),
          ]
        : base;
    });

    return buildCsvContent(headers, rows);
  }

  protected exportCsv(): void {
    const csv = this.buildExportCsv();
    downloadCsvFile(
      `tashil-best-sellers-${this.fromDay()}_${this.toDay()}.csv`,
      csv,
    );
  }

  private async loadData(
    companyId: string,
    fromBusinessDay: string,
    toBusinessDay: string,
  ): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);
    try {
      const scope = this.tenant.resolvedBranchScope();
      const [salesPage, products, categories, units] = await Promise.all([
        this.gateway.listDailyProductSales(companyId, scope, {
          fromBusinessDay,
          toBusinessDay,
          maxDocs: this.queryLimit(),
        }),
        this.gateway.listProducts(companyId),
        this.gateway.listCategories(companyId),
        this.gateway.listUnits(companyId),
      ]);
      this.records.set(salesPage.items);
      this.truncated.set(salesPage.truncated);
      this.products.set(products);
      this.categories.set(categories);
      this.units.set(units);
    } catch (error) {
      this.errorMessage.set(
        mapCallableErrorMessage(error, 'تعذر تحميل تقرير الأكثر مبيعًا.'),
      );
    } finally {
      this.loading.set(false);
    }
  }
}
