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
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  AccountEntrySummary,
  CustomerSummary,
  PartyBalanceSummary,
  SupplierSummary,
  VoucherSummary,
} from '../../core/models/admin.models';
import { ALL_BRANCHES_VALUE, TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { buildCsvContent, downloadCsvFile } from '../../core/utils/csv';
import {
  cairoBusinessDayFromMs,
  DAY_MS,
  shiftBusinessDay,
} from '../../core/utils/date-sync';
import { formatPiastres, formatPiastresAmount } from '../../core/utils/money';

export type PartyFilterKind = 'all' | 'customer' | 'supplier';

export interface CreditAgingRow {
  readonly partyType: 'customer' | 'supplier';
  readonly partyId: string;
  readonly partyName: string;
  readonly phone: string | null;
  readonly creditLimit: number | null;
  /** Positive = customer owes us; negative = we owe supplier. */
  readonly rawBalance: number;
  /** Positive outstanding balance for aging (`> 0` for customer debt or supplier payable). */
  readonly openBalance: number;
  readonly bucket0_30: number;
  readonly bucket31_60: number;
  readonly bucket61_90: number;
  readonly bucket90Plus: number;
}

function isoDateFromBusinessDay(businessDay: string): string {
  if (businessDay.length !== 8) return businessDay;
  return `${businessDay.slice(0, 4)}-${businessDay.slice(4, 6)}-${businessDay.slice(6, 8)}`;
}

function businessDayFromIsoDate(iso: string): string {
  return iso.replaceAll('-', '');
}

/**
 * Computes FIFO aging buckets (`0-30`, `31-60`, `61-90`, `90+` days) for an
 * open receivable (customer) or payable (supplier) balance by walking
 * balance-increasing entries from newest to oldest.
 */
export function computeFifoAgingBuckets(
  partyType: 'customer' | 'supplier',
  openBalance: number,
  entries: readonly AccountEntrySummary[],
  asOfMs: number,
): {
  bucket0_30: number;
  bucket31_60: number;
  bucket61_90: number;
  bucket90Plus: number;
} {
  let b0 = 0;
  let b31 = 0;
  let b61 = 0;
  let b90 = 0;

  if (openBalance <= 0) {
    return { bucket0_30: 0, bucket31_60: 0, bucket61_90: 0, bucket90Plus: 0 };
  }

  const chargeEntries = entries
    .filter((e) => (partyType === 'customer' ? e.debit > 0 : e.credit > 0))
    .sort((a, b) => b.occurredAtMs - a.occurredAtMs);

  let remaining = openBalance;
  for (const entry of chargeEntries) {
    if (remaining <= 0) break;
    const charge = partyType === 'customer' ? entry.debit : entry.credit;
    const allocated = Math.min(remaining, charge);
    const ageDays =
      entry.occurredAtMs > 0
        ? Math.max(0, Math.floor((asOfMs - entry.occurredAtMs) / DAY_MS))
        : 999;
    if (ageDays <= 30) {
      b0 += allocated;
    } else if (ageDays <= 60) {
      b31 += allocated;
    } else if (ageDays <= 90) {
      b61 += allocated;
    } else {
      b90 += allocated;
    }
    remaining -= allocated;
  }

  if (remaining > 0) {
    b90 += remaining;
  }

  return {
    bucket0_30: b0,
    bucket31_60: b31,
    bucket61_90: b61,
    bucket90Plus: b90,
  };
}

@Component({
  selector: 'tashil-credit-page',
  imports: [
    FormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
  ],
  templateUrl: './credit-page.html',
  styleUrl: './credit-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class CreditPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  private readonly initialToday = cairoBusinessDayFromMs(Date.now());
  protected readonly fromDate = signal<string>(
    isoDateFromBusinessDay(shiftBusinessDay(this.initialToday, -29)),
  );
  protected readonly toDate = signal<string>(isoDateFromBusinessDay(this.initialToday));
  protected readonly partyFilter = signal<PartyFilterKind>('all');
  protected readonly searchQuery = signal('');
  protected readonly asOfMs = signal<number>(Date.now());

  protected readonly loading = signal(false);
  protected readonly errorMessage = signal<string | null>(null);
  protected readonly entriesTruncated = signal(false);
  protected readonly vouchersTruncated = signal(false);

  protected readonly customers = signal<readonly CustomerSummary[]>([]);
  protected readonly suppliers = signal<readonly SupplierSummary[]>([]);
  protected readonly balances = signal<readonly PartyBalanceSummary[]>([]);
  protected readonly accountEntries = signal<readonly AccountEntrySummary[]>([]);
  protected readonly vouchers = signal<readonly VoucherSummary[]>([]);

  protected readonly canExport = computed(() =>
    this.tenant.hasAnyPermission([
      'reports.export',
      'parties.view',
      'credit.collect',
    ]),
  );

  protected readonly agingRows = computed<readonly CreditAgingRow[]>(() => {
    const nowMs = this.asOfMs();
    const customerMap = new Map<string, CustomerSummary>();
    for (const c of this.customers()) {
      if (!c.isDefaultCash) {
        customerMap.set(c.id, c);
      }
    }
    const supplierMap = new Map<string, SupplierSummary>();
    for (const s of this.suppliers()) {
      supplierMap.set(s.id, s);
    }

    const entriesByParty = new Map<string, AccountEntrySummary[]>();
    for (const entry of this.accountEntries()) {
      const key = `${entry.partyType}::${entry.partyId}`;
      const list = entriesByParty.get(key) ?? [];
      list.push(entry);
      entriesByParty.set(key, list);
    }

    const rows: CreditAgingRow[] = [];
    for (const bal of this.balances()) {
      if (bal.balance === 0) continue;
      if (bal.partyType === 'customer') {
        const cust = customerMap.get(bal.partyId);
        const openBalance = bal.balance > 0 ? bal.balance : 0;
        const buckets = computeFifoAgingBuckets(
          'customer',
          openBalance,
          entriesByParty.get(`customer::${bal.partyId}`) ?? [],
          nowMs,
        );
        rows.push({
          partyType: 'customer',
          partyId: bal.partyId,
          partyName: cust?.name ?? bal.partyId,
          phone: cust?.phone ?? null,
          creditLimit: cust?.creditLimit ?? null,
          rawBalance: bal.balance,
          openBalance,
          ...buckets,
        });
      } else {
        const sup = supplierMap.get(bal.partyId);
        const openBalance = bal.balance < 0 ? -bal.balance : 0;
        const buckets = computeFifoAgingBuckets(
          'supplier',
          openBalance,
          entriesByParty.get(`supplier::${bal.partyId}`) ?? [],
          nowMs,
        );
        rows.push({
          partyType: 'supplier',
          partyId: bal.partyId,
          partyName: sup?.name ?? bal.partyId,
          phone: sup?.phone ?? null,
          creditLimit: null,
          rawBalance: bal.balance,
          openBalance,
          ...buckets,
        });
      }
    }

    return rows.sort(
      (a, b) =>
        b.openBalance - a.openBalance || a.partyName.localeCompare(b.partyName, 'ar'),
    );
  });

  protected readonly filteredAgingRows = computed<readonly CreditAgingRow[]>(() => {
    const kind = this.partyFilter();
    const q = this.searchQuery().trim().toLowerCase();
    return this.agingRows().filter((row) => {
      if (kind !== 'all' && row.partyType !== kind) return false;
      if (q.length > 0) {
        const hay = `${row.partyName} ${row.phone ?? ''}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  });

  protected readonly scopedVouchers = computed<readonly VoucherSummary[]>(() => {
    const selectedBranch = this.tenant.selectedBranchId();
    const kind = this.partyFilter();
    return this.vouchers().filter((v) => {
      if (
        selectedBranch &&
        selectedBranch !== ALL_BRANCHES_VALUE &&
        v.branchId &&
        v.branchId !== selectedBranch
      ) {
        return false;
      }
      if (kind !== 'all' && v.partyType !== kind) {
        return false;
      }
      return true;
    });
  });

  protected readonly summaryTotals = computed(() => {
    let totalReceivables = 0;
    let totalPayables = 0;
    let overdue90Plus = 0;
    for (const r of this.agingRows()) {
      if (r.partyType === 'customer') {
        totalReceivables += r.openBalance;
      } else {
        totalPayables += r.openBalance;
      }
      overdue90Plus += r.bucket90Plus;
    }

    const voidedIds = new Set<string>();
    for (const v of this.scopedVouchers()) {
      if (v.voidOfId) voidedIds.add(v.voidOfId);
    }

    let periodReceipts = 0;
    let periodPayments = 0;
    for (const v of this.scopedVouchers()) {
      if (v.voidOfId || voidedIds.has(v.id)) continue;
      if (v.voucherType === 'receipt') {
        periodReceipts += v.amount;
      } else if (v.voucherType === 'payment') {
        periodPayments += v.amount;
      }
    }

    return {
      totalReceivables,
      totalPayables,
      overdue90Plus,
      periodReceipts,
      periodPayments,
    };
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      if (!companyId) {
        untracked(() => {
          this.customers.set([]);
          this.suppliers.set([]);
          this.balances.set([]);
          this.accountEntries.set([]);
          this.vouchers.set([]);
        });
        return;
      }
      void untracked(() => this.loadData(companyId));
    });
  }

  protected formatMoney(piastres: number): string {
    return formatPiastres(piastres);
  }

  protected voucherMethodLabel(method: string): string {
    switch (method) {
      case 'cash':
        return 'نقدي';
      case 'card':
        return 'بطاقة';
      case 'wallet':
        return 'محفظة';
      case 'bank':
      case 'transfer':
        return 'تحويل بنكي';
      default:
        return method;
    }
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      await this.loadData(companyId);
    }
  }

  buildExportCsv(): string {
    const headers = [
      'النوع',
      'الاسم',
      'الهاتف',
      'الرصيد المستحق (ج.م)',
      '0-30 يوم (ج.م)',
      '31-60 يوم (ج.م)',
      '61-90 يوم (ج.م)',
      '+90 يوم (ج.م)',
    ];
    const rows = this.filteredAgingRows().map((r) => [
      r.partyType === 'customer' ? 'عميل' : 'مورد',
      r.partyName,
      r.phone ?? '',
      formatPiastresAmount(r.openBalance),
      formatPiastresAmount(r.bucket0_30),
      formatPiastresAmount(r.bucket31_60),
      formatPiastresAmount(r.bucket61_90),
      formatPiastresAmount(r.bucket90Plus),
    ]);
    return buildCsvContent(headers, rows);
  }

  protected exportCsv(): void {
    const csv = this.buildExportCsv();
    downloadCsvFile(`tashil-credit-aging-${this.toDate()}.csv`, csv);
  }

  private async loadData(companyId: string): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);
    const nowMs = Date.now();
    this.asOfMs.set(nowMs);

    try {
      const scope = this.tenant.resolvedBranchScope();
      const fromBusinessDay = businessDayFromIsoDate(this.fromDate());
      const toBusinessDay = businessDayFromIsoDate(this.toDate());

      const [customers, suppliers, balances, entriesPage, vouchersPage] =
        await Promise.all([
          this.gateway.listCustomers(companyId),
          this.gateway.listSuppliers(companyId),
          this.gateway.listPartyBalances(companyId),
          this.gateway.listAccountEntries(companyId, scope),
          this.gateway.listVouchers(companyId, scope, {
            fromBusinessDay,
            toBusinessDay,
          }),
        ]);

      this.customers.set(customers);
      this.suppliers.set(suppliers);
      this.balances.set(balances);
      this.accountEntries.set(entriesPage.items);
      this.entriesTruncated.set(entriesPage.truncated);
      this.vouchers.set(vouchersPage.items);
      this.vouchersTruncated.set(vouchersPage.truncated);
    } catch (error) {
      this.errorMessage.set(
        mapCallableErrorMessage(error, 'تعذر تحميل بيانات الآجل وكشوف الحساب.'),
      );
    } finally {
      this.loading.set(false);
    }
  }
}
