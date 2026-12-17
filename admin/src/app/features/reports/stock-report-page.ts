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
  ProductBranchPriceSummary,
  ProductSummary,
  StockLevelRecord,
  UnitSummary,
} from '../../core/models/admin.models';
import { ALL_BRANCHES_VALUE, TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { buildCsvContent, downloadCsvFile } from '../../core/utils/csv';
import {
  formatMilli,
  formatPiastres,
  formatPiastresAmount,
  roundMulDiv,
} from '../../core/utils/money';

export const DEFAULT_STAGNANT_DAYS = 30;
export const UNCATEGORIZED_KEY = '__uncategorized__';
const DAY_MS = 86_400_000;

export type StockStatusFilter = 'all' | 'low_stock' | 'out_of_stock' | 'stagnant';

export interface StockReportRow {
  readonly productId: string;
  readonly productName: string;
  readonly sku: string | null;
  readonly categoryId: string | null;
  readonly categoryKey: string;
  readonly categoryName: string;
  readonly unitName: string;
  readonly quantityMilli: number;
  readonly minStockMilli: number;
  readonly costPrice: number;
  readonly sellingPrice: number;
  readonly costValue: number;
  readonly sellingValue: number;
  readonly lastSaleAtMs: number | null;
  readonly isOutOfStock: boolean;
  readonly isLowStock: boolean;
  readonly isStagnant: boolean;
}

export interface StockCategoryValuationRow {
  readonly categoryKey: string;
  readonly categoryName: string;
  readonly productCount: number;
  readonly totalQuantityMilli: number;
  readonly costValue: number;
  readonly sellingValue: number;
  readonly lowStockCount: number;
  readonly outOfStockCount: number;
  readonly stagnantCount: number;
}

export interface StockReportTotals {
  readonly totalProducts: number;
  readonly totalCostValue: number;
  readonly totalSellingValue: number;
  readonly lowStockCount: number;
  readonly outOfStockCount: number;
  readonly stagnantCount: number;
}

function formatDateYmd(ms: number | null): string {
  if (ms === null || !Number.isFinite(ms) || ms <= 0) {
    return '—';
  }
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Cairo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(new Date(ms));
  const y = parts.find((p) => p.type === 'year')?.value ?? '1970';
  const m = parts.find((p) => p.type === 'month')?.value ?? '01';
  const d = parts.find((p) => p.type === 'day')?.value ?? '01';
  return `${y}-${m}-${d}`;
}

@Component({
  selector: 'tashil-stock-report-page',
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
  templateUrl: './stock-report-page.html',
  styleUrl: './stock-report-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class StockReportPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  protected readonly products = signal<readonly ProductSummary[]>([]);
  protected readonly categories = signal<readonly CategorySummary[]>([]);
  protected readonly units = signal<readonly UnitSummary[]>([]);
  protected readonly branchPrices = signal<readonly ProductBranchPriceSummary[]>([]);
  protected readonly stockLevels = signal<readonly StockLevelRecord[]>([]);

  protected readonly loading = signal(false);
  protected readonly errorMessage = signal<string | null>(null);

  protected readonly statusFilter = signal<StockStatusFilter>('all');
  protected readonly categoryFilter = signal<string>('all');
  protected readonly searchQuery = signal('');
  protected readonly asOfMs = signal<number>(Date.now());

  protected readonly canViewCost = computed(() =>
    this.tenant.hasAnyPermission([
      'reports.view_profit',
      'inventory.adjust',
      'receiving.view',
    ]),
  );

  protected readonly canExport = computed(() =>
    this.tenant.hasAnyPermission([
      'reports.export',
      'reports.view_sales',
      'inventory.view',
    ]),
  );

  protected readonly categoryColumns = computed<readonly string[]>(() => {
    const base = ['categoryName', 'productCount', 'alerts'];
    return this.canViewCost()
      ? [...base, 'costValue', 'sellingValue']
      : [...base, 'sellingValue'];
  });

  protected readonly itemColumns = computed<readonly string[]>(() => {
    const base = [
      'product',
      'category',
      'quantity',
      'minStock',
      'status',
      'lastSale',
    ];
    return this.canViewCost()
      ? [...base, 'costValue', 'sellingValue']
      : [...base, 'sellingValue'];
  });

  protected readonly allRows = computed<readonly StockReportRow[]>(() => {
    const selectedBranch = this.tenant.selectedBranchId();
    const activeTracked = this.products()
      .filter((p) => p.isActive && p.trackStock)
      .sort((a, b) => a.name.localeCompare(b.name, 'ar'));

    const categoryNames = new Map<string, string>();
    for (const c of this.categories()) {
      categoryNames.set(c.id, c.name);
    }

    const unitNames = new Map<string, string>();
    for (const u of this.units()) {
      unitNames.set(u.id, u.name);
    }

    // Branch selling price overrides for base unit (`productUnitId == null`).
    const branchPriceMap = new Map<string, number>();
    for (const bp of this.branchPrices()) {
      if (bp.productUnitId === null) {
        branchPriceMap.set(`${bp.branchId}::${bp.productId}`, bp.sellingPrice);
      }
    }

    // Stock levels indexed by `branchId::productId` (filtered to selected branch when scoped).
    const levelsByKey = new Map<string, StockLevelRecord>();
    const branchIdSet = new Set<string>();
    if (selectedBranch === ALL_BRANCHES_VALUE) {
      for (const b of this.tenant.branches()) {
        branchIdSet.add(b.id);
      }
      for (const lv of this.stockLevels()) {
        levelsByKey.set(`${lv.branchId}::${lv.productId}`, lv);
        if (lv.branchId) {
          branchIdSet.add(lv.branchId);
        }
      }
    } else {
      branchIdSet.add(selectedBranch);
      for (const lv of this.stockLevels()) {
        if (lv.branchId === selectedBranch) {
          levelsByKey.set(`${lv.branchId}::${lv.productId}`, lv);
        }
      }
    }

    const branchIds = Array.from(branchIdSet);
    const nowMs = this.asOfMs();
    const stagnantWindowMs = DEFAULT_STAGNANT_DAYS * DAY_MS;

    return activeTracked.map((p) => {
      let quantityMilli = 0;
      let costValue = 0;
      let sellingValue = 0;
      let lastSaleAtMs: number | null = null;
      const costPrice = Math.max(0, Math.trunc(p.costPrice ?? 0));

      if (branchIds.length === 0) {
        // No branches loaded yet: default zero stock.
      } else {
        for (const bid of branchIds) {
          const lv = levelsByKey.get(`${bid}::${p.id}`);
          const qty = lv?.quantityMilli ?? 0;
          quantityMilli += qty;
          if (qty > 0) {
            const branchSellingPrice =
              branchPriceMap.get(`${bid}::${p.id}`) ?? p.sellingPrice;
            costValue += roundMulDiv(qty, costPrice, 1000);
            sellingValue += roundMulDiv(qty, branchSellingPrice, 1000);
          }
          if (lv?.lastSaleAtMs != null) {
            if (lastSaleAtMs === null || lv.lastSaleAtMs > lastSaleAtMs) {
              lastSaleAtMs = lv.lastSaleAtMs;
            }
          }
        }
      }

      const effectiveSellingPrice =
        selectedBranch !== ALL_BRANCHES_VALUE
          ? (branchPriceMap.get(`${selectedBranch}::${p.id}`) ?? p.sellingPrice)
          : p.sellingPrice;

      const isOutOfStock = quantityMilli <= 0;
      const isLowStock =
        quantityMilli > 0 && p.minStockMilli > 0 && quantityMilli <= p.minStockMilli;
      const referenceMs = lastSaleAtMs ?? p.createdAtMs ?? null;
      const isStagnant =
        quantityMilli > 0 &&
        referenceMs !== null &&
        nowMs - referenceMs >= stagnantWindowMs;

      const cleanCatId = p.categoryId && p.categoryId.trim().length > 0 ? p.categoryId.trim() : null;
      const categoryKey = cleanCatId ?? UNCATEGORIZED_KEY;
      const categoryName =
        cleanCatId === null ? 'بدون تصنيف' : (categoryNames.get(cleanCatId) ?? 'بدون تصنيف');

      return {
        productId: p.id,
        productName: p.name,
        sku: p.sku,
        categoryId: cleanCatId,
        categoryKey,
        categoryName,
        unitName: unitNames.get(p.baseUnitId) ?? 'قطعة',
        quantityMilli,
        minStockMilli: p.minStockMilli,
        costPrice,
        sellingPrice: effectiveSellingPrice,
        costValue,
        sellingValue,
        lastSaleAtMs,
        isOutOfStock,
        isLowStock,
        isStagnant,
      };
    });
  });

  protected readonly totals = computed<StockReportTotals>(() => {
    let totalCostValue = 0;
    let totalSellingValue = 0;
    let lowStockCount = 0;
    let outOfStockCount = 0;
    let stagnantCount = 0;
    const rows = this.allRows();
    for (const r of rows) {
      totalCostValue += r.costValue;
      totalSellingValue += r.sellingValue;
      if (r.isLowStock) lowStockCount++;
      if (r.isOutOfStock) outOfStockCount++;
      if (r.isStagnant) stagnantCount++;
    }
    return {
      totalProducts: rows.length,
      totalCostValue,
      totalSellingValue,
      lowStockCount,
      outOfStockCount,
      stagnantCount,
    };
  });

  protected readonly byCategory = computed<readonly StockCategoryValuationRow[]>(() => {
    const map = new Map<
      string,
      {
        categoryKey: string;
        categoryName: string;
        productCount: number;
        totalQuantityMilli: number;
        costValue: number;
        sellingValue: number;
        lowStockCount: number;
        outOfStockCount: number;
        stagnantCount: number;
      }
    >();

    for (const r of this.allRows()) {
      let acc = map.get(r.categoryKey);
      if (!acc) {
        acc = {
          categoryKey: r.categoryKey,
          categoryName: r.categoryName,
          productCount: 0,
          totalQuantityMilli: 0,
          costValue: 0,
          sellingValue: 0,
          lowStockCount: 0,
          outOfStockCount: 0,
          stagnantCount: 0,
        };
        map.set(r.categoryKey, acc);
      }
      acc.productCount += 1;
      if (r.quantityMilli > 0) acc.totalQuantityMilli += r.quantityMilli;
      acc.costValue += r.costValue;
      acc.sellingValue += r.sellingValue;
      if (r.isLowStock) acc.lowStockCount += 1;
      if (r.isOutOfStock) acc.outOfStockCount += 1;
      if (r.isStagnant) acc.stagnantCount += 1;
    }

    return Array.from(map.values()).sort(
      (a, b) =>
        b.costValue - a.costValue ||
        b.sellingValue - a.sellingValue ||
        a.categoryName.localeCompare(b.categoryName, 'ar'),
    );
  });

  protected readonly filteredRows = computed<readonly StockReportRow[]>(() => {
    const status = this.statusFilter();
    const catKey = this.categoryFilter();
    const q = this.searchQuery().trim().toLowerCase();

    return this.allRows().filter((r) => {
      if (status === 'low_stock' && !r.isLowStock) return false;
      if (status === 'out_of_stock' && !r.isOutOfStock) return false;
      if (status === 'stagnant' && !r.isStagnant) return false;
      if (catKey !== 'all' && r.categoryKey !== catKey) return false;
      if (q.length > 0) {
        const hay = `${r.productName} ${r.sku ?? ''} ${r.categoryName}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      if (!companyId) {
        untracked(() => {
          this.products.set([]);
          this.categories.set([]);
          this.units.set([]);
          this.branchPrices.set([]);
          this.stockLevels.set([]);
        });
        return;
      }
      void untracked(() => this.loadData(companyId));
    });
  }

  protected formatMoney(piastres: number): string {
    return formatPiastres(piastres);
  }

  protected formatQty(milli: number): string {
    return formatMilli(milli);
  }

  protected formatLastSale(ms: number | null): string {
    return formatDateYmd(ms);
  }

  protected statusLabels(row: StockReportRow): readonly string[] {
    const tags: string[] = [];
    if (row.isOutOfStock) tags.push('خلصان');
    if (row.isLowStock) tags.push('تحت الحد');
    if (row.isStagnant) tags.push('راكد');
    if (tags.length === 0) tags.push('متوفر');
    return tags;
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) return;
    await this.loadData(companyId);
  }

  /** Builds UTF-8 BOM RFC-4180 CSV respecting RBAC (omits cost columns when unauthorized). */
  buildExportCsv(): string {
    const includeCost = this.canViewCost();
    const headers = includeCost
      ? [
          'الصنف',
          'SKU',
          'التصنيف',
          'الوحدة',
          'الكمية المتاحة',
          'الحد الأدنى',
          'الحالة',
          'آخر بيع',
          'قيمة التكلفة (ج.م)',
          'قيمة البيع (ج.م)',
        ]
      : [
          'الصنف',
          'SKU',
          'التصنيف',
          'الوحدة',
          'الكمية المتاحة',
          'الحد الأدنى',
          'الحالة',
          'آخر بيع',
          'قيمة البيع (ج.م)',
        ];

    const rows = this.filteredRows().map((r) => {
      const base = [
        r.productName,
        r.sku ?? '',
        r.categoryName,
        r.unitName,
        formatMilli(r.quantityMilli),
        formatMilli(r.minStockMilli),
        this.statusLabels(r).join(' / '),
        formatDateYmd(r.lastSaleAtMs),
      ];
      return includeCost
        ? [...base, formatPiastresAmount(r.costValue), formatPiastresAmount(r.sellingValue)]
        : [...base, formatPiastresAmount(r.sellingValue)];
    });

    return buildCsvContent(headers, rows);
  }

  protected exportCsv(): void {
    const csv = this.buildExportCsv();
    const dateStamp = formatDateYmd(this.asOfMs());
    downloadCsvFile(`tashil-stock-report-${dateStamp}.csv`, csv);
  }

  private async loadData(companyId: string): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);
    try {
      const scope = this.tenant.resolvedBranchScope();
      const [products, categories, units, branchPrices, stockLevels] =
        await Promise.all([
          this.gateway.listProducts(companyId),
          this.gateway.listCategories(companyId),
          this.gateway.listUnits(companyId),
          this.gateway.listBranchProductPrices(companyId, scope),
          this.gateway.listStockLevels(companyId, scope),
        ]);
      this.products.set(products);
      this.categories.set(categories);
      this.units.set(units);
      this.branchPrices.set(branchPrices);
      this.stockLevels.set(stockLevels);
      this.asOfMs.set(Date.now());
    } catch (error) {
      this.errorMessage.set(
        mapCallableErrorMessage(error, 'تعذر تحميل تقرير المخزون.'),
      );
    } finally {
      this.loading.set(false);
    }
  }
}
