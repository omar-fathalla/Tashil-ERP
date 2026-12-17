import {
  ChangeDetectionStrategy,
  Component,
  computed,
  effect,
  inject,
  signal,
  untracked,
} from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatChipsModule } from '@angular/material/chips';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { RouterLink } from '@angular/router';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  DailySummaryRecord,
  DeviceSummary,
  EtaSettingsSummary,
  formatRoleLabel,
  ProductBranchPriceSummary,
  ProductSummary,
  StockAlertSummary,
  StockLevelRecord,
} from '../../core/models/admin.models';
import { ALL_BRANCHES_VALUE, TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import {
  cairoBusinessDayFromMs,
  formatCairoDateTime,
  formatSyncAgeLabel,
  isDeviceSyncStale,
  shiftBusinessDay,
} from '../../core/utils/date-sync';
import { formatMilli, formatPiastres, roundMulDiv } from '../../core/utils/money';

export const OVERVIEW_DAILY_SUMMARIES_LIMIT = 500;

export interface SalesPeriodKpi {
  readonly salesCount: number;
  readonly returnsCount: number;
  readonly netSalesTotal: number;
  readonly grossProfit: number;
  readonly netProfit: number;
  readonly expensesTotal: number;
}

export interface LowStockPreviewRow {
  readonly branchId: string;
  readonly branchName: string;
  readonly productId: string;
  readonly productName: string;
  readonly sku: string | null;
  readonly quantityMilli: number;
  readonly minStockMilli: number;
  readonly isOutOfStock: boolean;
}

export interface DeviceHealthRow {
  readonly device: DeviceSummary;
  readonly branchName: string;
  readonly isStale: boolean;
  readonly lastSyncLabel: string;
  readonly ageLabel: string;
}

function aggregateSummaries(records: readonly DailySummaryRecord[]): SalesPeriodKpi {
  let salesCount = 0;
  let returnsCount = 0;
  let netSalesTotal = 0;
  let grossProfit = 0;
  let netProfit = 0;
  let expensesTotal = 0;
  for (const r of records) {
    salesCount += r.salesCount;
    returnsCount += r.returnsCount;
    netSalesTotal += r.netSalesTotal;
    grossProfit += r.grossProfit;
    netProfit += r.netProfit;
    expensesTotal += r.expensesTotal;
  }
  return {
    salesCount,
    returnsCount,
    netSalesTotal,
    grossProfit,
    netProfit,
    expensesTotal,
  };
}

@Component({
  selector: 'tashil-overview-page',
  imports: [MatButtonModule, MatCardModule, MatChipsModule, MatProgressBarModule, RouterLink],
  templateUrl: './overview-page.html',
  styleUrl: './overview-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class OverviewPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);
  private readonly authService = inject(AuthService);

  protected readonly claims = this.authService.currentClaims;

  protected readonly loadingDashboard = signal(false);
  protected readonly salesError = signal<string | null>(null);
  protected readonly stockError = signal<string | null>(null);
  protected readonly devicesError = signal<string | null>(null);
  protected readonly salesTruncated = signal(false);
  protected readonly asOfMs = signal<number>(Date.now());

  protected readonly dailySummaries = signal<readonly DailySummaryRecord[]>([]);
  protected readonly products = signal<readonly ProductSummary[]>([]);
  protected readonly branchPrices = signal<readonly ProductBranchPriceSummary[]>([]);
  protected readonly stockLevels = signal<readonly StockLevelRecord[]>([]);
  protected readonly stockAlerts = signal<readonly StockAlertSummary[]>([]);
  protected readonly devices = signal<readonly DeviceSummary[]>([]);
  protected readonly etaSettings = signal<EtaSettingsSummary | null>(null);

  protected readonly canViewSales = computed(() =>
    this.tenant.hasAnyPermission(['reports.view_sales']),
  );

  protected readonly canViewProfit = computed(() =>
    this.tenant.hasAnyPermission(['reports.view_profit']),
  );

  protected readonly canViewStock = computed(() =>
    this.tenant.hasAnyPermission(['inventory.view', 'reports.view_sales', 'products.view']),
  );

  protected readonly canViewCost = computed(() =>
    this.tenant.hasAnyPermission([
      'reports.view_profit',
      'inventory.adjust',
      'receiving.view',
    ]),
  );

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

  protected readonly branchNames = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const branch of this.tenant.branches()) {
      map.set(branch.id, branch.name);
    }
    return map;
  });

  private readonly scopedSummaries = computed<readonly DailySummaryRecord[]>(() => {
    const selected = this.tenant.selectedBranchId();
    const list = this.dailySummaries();
    if (selected === ALL_BRANCHES_VALUE || !selected) {
      return list;
    }
    return list.filter((s) => s.branchId === selected);
  });

  protected readonly todaySales = computed<SalesPeriodKpi>(() => {
    const today = cairoBusinessDayFromMs(this.asOfMs());
    return aggregateSummaries(
      this.scopedSummaries().filter((s) => s.businessDay === today),
    );
  });

  protected readonly weekSales = computed<SalesPeriodKpi>(() => {
    const today = cairoBusinessDayFromMs(this.asOfMs());
    const fromDay = shiftBusinessDay(today, -6);
    return aggregateSummaries(
      this.scopedSummaries().filter(
        (s) => s.businessDay >= fromDay && s.businessDay <= today,
      ),
    );
  });

  protected readonly monthSales = computed<SalesPeriodKpi>(() => {
    const today = cairoBusinessDayFromMs(this.asOfMs());
    const fromDay = shiftBusinessDay(today, -29);
    return aggregateSummaries(
      this.scopedSummaries().filter(
        (s) => s.businessDay >= fromDay && s.businessDay <= today,
      ),
    );
  });

  protected readonly stockStats = computed(() => {
    const selectedBranch = this.tenant.selectedBranchId();
    const activeTracked = this.products().filter((p) => p.isActive && p.trackStock);
    const names = this.branchNames();

    const branchPriceMap = new Map<string, number>();
    for (const bp of this.branchPrices()) {
      if (bp.productUnitId === null) {
        branchPriceMap.set(`${bp.branchId}::${bp.productId}`, bp.sellingPrice);
      }
    }

    const levelsByKey = new Map<string, StockLevelRecord>();
    const branchIdSet = new Set<string>();
    if (selectedBranch === ALL_BRANCHES_VALUE || !selectedBranch) {
      for (const b of this.tenant.branches()) {
        if (b.isActive) {
          branchIdSet.add(b.id);
        }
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
    let totalCostValue = 0;
    let totalSellingValue = 0;
    let lowStockCount = 0;
    let outOfStockCount = 0;
    const shortageRows: LowStockPreviewRow[] = [];

    // Evaluate stock value and low/out-of-stock status per branch so an empty
    // branch is never masked by surplus inventory in another branch.
    for (const p of activeTracked) {
      const costPrice = Math.max(0, Math.trunc(p.costPrice ?? 0));
      for (const bid of branchIds) {
        const lv = levelsByKey.get(`${bid}::${p.id}`);
        const qty = lv?.quantityMilli ?? 0;
        if (qty > 0) {
          const branchSellingPrice =
            branchPriceMap.get(`${bid}::${p.id}`) ?? p.sellingPrice;
          totalCostValue += roundMulDiv(qty, costPrice, 1000);
          totalSellingValue += roundMulDiv(qty, branchSellingPrice, 1000);
        }

        const isOutOfStock = qty <= 0;
        const isLowStock =
          qty > 0 && p.minStockMilli > 0 && qty <= p.minStockMilli;
        if (isOutOfStock) outOfStockCount++;
        if (isLowStock) lowStockCount++;
        if (isOutOfStock || isLowStock) {
          shortageRows.push({
            branchId: bid,
            branchName: names.get(bid) ?? bid,
            productId: p.id,
            productName: p.name,
            sku: p.sku,
            quantityMilli: qty,
            minStockMilli: p.minStockMilli,
            isOutOfStock,
          });
        }
      }
    }

    shortageRows.sort(
      (a, b) =>
        Number(b.isOutOfStock) - Number(a.isOutOfStock) ||
        a.quantityMilli - b.quantityMilli ||
        a.productName.localeCompare(b.productName, 'ar') ||
        a.branchName.localeCompare(b.branchName, 'ar'),
    );

    const openAlerts = this.stockAlerts().filter((a) => {
      if (a.status !== 'open') return false;
      if (selectedBranch && selectedBranch !== ALL_BRANCHES_VALUE) {
        return a.branchId === selectedBranch;
      }
      return true;
    });

    return {
      trackedCount: activeTracked.length,
      totalCostValue,
      totalSellingValue,
      lowStockCount,
      outOfStockCount,
      openNegativeAlertsCount: openAlerts.length,
      topShortages: shortageRows.slice(0, 10),
    };
  });

  protected readonly deviceHealthRows = computed<readonly DeviceHealthRow[]>(() => {
    const selectedBranch = this.tenant.selectedBranchId();
    const names = this.branchNames();
    const nowMs = this.asOfMs();

    const filtered = this.devices().filter((d) => {
      if (selectedBranch && selectedBranch !== ALL_BRANCHES_VALUE) {
        return d.branchId === selectedBranch;
      }
      return true;
    });

    return filtered
      .map((device) => {
        const isStale = isDeviceSyncStale(device, nowMs);
        return {
          device,
          branchName: names.get(device.branchId) ?? device.branchId,
          isStale,
          lastSyncLabel: formatCairoDateTime(device.lastPushAtMs),
          ageLabel: formatSyncAgeLabel(device.lastPushAtMs, nowMs),
        };
      })
      .sort(
        (a, b) =>
          Number(b.isStale) - Number(a.isStale) ||
          Number(b.device.status === 'active') - Number(a.device.status === 'active') ||
          a.device.label.localeCompare(b.device.label, 'ar'),
      );
  });

  protected readonly staleDevicesCount = computed(() =>
    this.devicesError() ? 0 : this.deviceHealthRows().filter((row) => row.isStale).length,
  );

  /**
   * Active devices approaching the configured ETA submission deadline
   * (`offlineWarningHours`, default 18h before `submissionDeadlineHours` 24h,
   * `docs/eta.md` §3.5 & `TAS2-42`).
   */
  protected readonly etaAtRiskDevicesCount = computed(() => {
    const cfg = this.etaSettings();
    if (!cfg || !cfg.enabled || this.devicesError()) {
      return 0;
    }
    const warnMs = Math.max(1, cfg.offlineWarningHours) * 60 * 60 * 1000;
    const nowMs = this.asOfMs();
    return this.deviceHealthRows().filter((row) => {
      if (row.device.status !== 'active') return false;
      const lastMs = row.device.lastPushAtMs;
      if (lastMs == null) return false;
      return nowMs - lastMs >= warnMs;
    }).length;
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      if (!companyId) {
        untracked(() => {
          this.dailySummaries.set([]);
          this.products.set([]);
          this.branchPrices.set([]);
          this.stockLevels.set([]);
          this.stockAlerts.set([]);
          this.devices.set([]);
          this.etaSettings.set(null);
          this.salesError.set(null);
          this.stockError.set(null);
          this.devicesError.set(null);
          this.salesTruncated.set(false);
        });
        return;
      }
      void untracked(() => this.loadDashboard(companyId));
    });
  }

  protected formatMoney(piastres: number): string {
    return formatPiastres(piastres);
  }

  protected formatQty(milli: number): string {
    return formatMilli(milli);
  }

  protected reloadTenant(): void {
    const companyId = this.tenant.selectedCompanyId();
    void this.tenant.reload();
    if (companyId) {
      void this.loadDashboard(companyId);
    }
  }

  protected retryDashboard(): void {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      void this.loadDashboard(companyId);
    }
  }

  private hasModule(mod: string): boolean {
    const c = this.claims();
    if (!c) return false;
    return c.sa || c.mods.includes(mod);
  }

  private async loadDashboard(companyId: string): Promise<void> {
    this.loadingDashboard.set(true);
    this.salesError.set(null);
    this.stockError.set(null);
    this.devicesError.set(null);
    this.salesTruncated.set(false);

    const nowMs = Date.now();
    this.asOfMs.set(nowMs);

    const scope = this.tenant.resolvedBranchScope();
    const today = cairoBusinessDayFromMs(nowMs);
    const from30Days = shiftBusinessDay(today, -29);

    const loadSalesSection = async (): Promise<void> => {
      if (!this.canViewSales() || !this.hasModule('reports')) {
        this.dailySummaries.set([]);
        return;
      }
      try {
        const summaries = await this.gateway.listDailySummaries(companyId, scope, {
          fromBusinessDay: from30Days,
          toBusinessDay: today,
          maxDocs: OVERVIEW_DAILY_SUMMARIES_LIMIT,
        });
        this.dailySummaries.set(summaries);
        this.salesTruncated.set(summaries.length >= OVERVIEW_DAILY_SUMMARIES_LIMIT);
      } catch (error) {
        this.dailySummaries.set([]);
        this.salesError.set(
          mapCallableErrorMessage(error, 'تعذر تحميل ملخصات المبيعات.'),
        );
      }
    };

    const loadStockSection = async (): Promise<void> => {
      if (!this.canViewStock()) {
        this.products.set([]);
        this.branchPrices.set([]);
        this.stockLevels.set([]);
        this.stockAlerts.set([]);
        return;
      }
      const canProducts = this.hasModule('products');
      const canInventory = this.hasModule('inventory');
      if (!canProducts && !canInventory) {
        this.products.set([]);
        this.branchPrices.set([]);
        this.stockLevels.set([]);
        this.stockAlerts.set([]);
        return;
      }
      try {
        const [products, branchPrices, stockLevels, stockAlerts] = await Promise.all([
          canProducts
            ? this.gateway.listProducts(companyId)
            : Promise.resolve<readonly ProductSummary[]>([]),
          canProducts
            ? this.gateway.listBranchProductPrices(companyId, scope)
            : Promise.resolve<readonly ProductBranchPriceSummary[]>([]),
          canInventory
            ? this.gateway.listStockLevels(companyId, scope)
            : Promise.resolve<readonly StockLevelRecord[]>([]),
          canInventory
            ? this.gateway.listStockAlerts(companyId, scope)
            : Promise.resolve<readonly StockAlertSummary[]>([]),
        ]);
        this.products.set(products);
        this.branchPrices.set(branchPrices);
        this.stockLevels.set(stockLevels);
        this.stockAlerts.set(stockAlerts);
      } catch (error) {
        this.products.set([]);
        this.branchPrices.set([]);
        this.stockLevels.set([]);
        this.stockAlerts.set([]);
        this.stockError.set(
          mapCallableErrorMessage(error, 'تعذر تحميل بيانات المخزون والنواقص.'),
        );
      }
    };

    const loadDevicesSection = async (): Promise<void> => {
      try {
        const devices = await this.gateway.listDevices(companyId, scope);
        this.devices.set(devices);
      } catch (error) {
        this.devices.set([]);
        this.devicesError.set(
          mapCallableErrorMessage(error, 'تعذر تحميل حالة مزامنة الأجهزة.'),
        );
      }
    };

    const loadEtaSection = async (): Promise<void> => {
      if (!this.hasModule('eta')) {
        this.etaSettings.set(null);
        return;
      }
      try {
        const cfg = await this.gateway.getEtaSettings(companyId);
        this.etaSettings.set(cfg);
      } catch {
        this.etaSettings.set(null);
      }
    };

    try {
      await Promise.all([
        loadSalesSection(),
        loadStockSection(),
        loadDevicesSection(),
        loadEtaSection(),
      ]);
    } finally {
      this.loadingDashboard.set(false);
    }
  }
}
