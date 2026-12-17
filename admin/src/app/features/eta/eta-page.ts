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
import { MatTabsModule } from '@angular/material/tabs';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  DeviceSummary,
  EtaDocumentSummary,
  EtaSettingsSummary,
} from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { formatCairoDateTime } from '../../core/utils/date-sync';

const SECRET_MANAGER_REF_REGEX =
  /^projects\/[A-Za-z0-9_-]+\/secrets\/[A-Za-z0-9_-]+\/versions\/[A-Za-z0-9_-]+$/;

export interface EditablePosSerialRow {
  deviceId: string;
  serialNo: string;
  osVersion: string;
  modelFramework: string;
  presharedKeyRef: string;
  lastSubmittedUuid: string;
  lastSubmittedSeq: number;
}

@Component({
  selector: 'tashil-eta-page',
  imports: [
    FormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatSlideToggleModule,
    MatTabsModule,
  ],
  templateUrl: './eta-page.html',
  styleUrl: './eta-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class EtaPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);
  private readonly authService = inject(AuthService);

  protected readonly loading = signal(false);
  protected readonly savingSettings = signal(false);
  protected readonly retryingId = signal<string | null>(null);
  protected readonly loadError = signal<string | null>(null);
  protected readonly actionMessage = signal<string | null>(null);
  protected readonly actionError = signal<string | null>(null);

  protected readonly settings = signal<EtaSettingsSummary | null>(null);
  protected readonly documents = signal<readonly EtaDocumentSummary[]>([]);
  protected readonly documentsTruncated = signal(false);
  protected readonly devices = signal<readonly DeviceSummary[]>([]);

  protected readonly statusFilter = signal<'all' | 'queued' | 'submitted' | 'valid' | 'invalid'>(
    'all',
  );

  // Editable settings form state
  protected enabled = false;
  protected environment: 'preprod' | 'prod' = 'preprod';
  protected taxpayerRin = '';
  protected activityCode = '';
  protected clientId = '';
  protected clientSecretRef = '';
  protected defaultItemType: 'EGS' | 'GS1' = 'EGS';
  protected defaultTaxType = 'T1';
  protected defaultTaxSubtype = 'V009';
  protected defaultUnitCode = 'EA';
  protected submissionDeadlineHours = 24;
  protected offlineWarningHours = 18;
  protected posSerialRows = signal<EditablePosSerialRow[]>([]);

  protected readonly canEditSettings = computed(() =>
    this.tenant.hasAnyPermission(['admin.settings']),
  );

  protected readonly canSubmitEta = computed(() =>
    this.tenant.hasAnyPermission(['eta.submit', 'admin.settings']),
  );

  protected readonly etaModuleEnabled = computed(() => {
    const claims = this.authService.currentClaims();
    if (!claims) return false;
    return claims.sa || claims.mods.includes('eta');
  });

  protected readonly queueCounts = computed(() => {
    let valid = 0;
    let queued = 0;
    let submitted = 0;
    let invalid = 0;
    for (const d of this.documents()) {
      if (d.status === 'valid') valid++;
      else if (d.status === 'invalid') invalid++;
      else if (d.status === 'submitted' || d.status === 'submitting') submitted++;
      else queued++;
    }
    return { total: this.documents().length, valid, queued, submitted, invalid };
  });

  protected readonly filteredDocuments = computed(() => {
    const filter = this.statusFilter();
    const all = this.documents();
    if (filter === 'all') return all;
    if (filter === 'submitted') {
      return all.filter((d) => d.status === 'submitted' || d.status === 'submitting');
    }
    return all.filter((d) => d.status === filter);
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      if (!companyId) {
        untracked(() => {
          this.settings.set(null);
          this.documents.set([]);
          this.devices.set([]);
          this.loadError.set(null);
        });
        return;
      }
      void untracked(() => this.loadAll(companyId));
    });
  }

  protected reload(): void {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      void this.loadAll(companyId);
    }
  }

  protected formatDate(ms: number | null): string {
    return formatCairoDateTime(ms);
  }

  protected formatStatusLabel(status: string): string {
    switch (status) {
      case 'valid':
        return 'مُعتمد';
      case 'invalid':
        return 'مرفوض';
      case 'submitted':
      case 'submitting':
        return 'قيد التحقق';
      default:
        return 'قيد الإرسال';
    }
  }

  protected formatReceiptTypeLabel(code: string): string {
    switch (code) {
      case 's':
        return 'بيع (s)';
      case 'r':
        return 'مرتجع (r)';
      case 'RWR':
        return 'مرتجع بدون مرجع (RWR)';
      default:
        return code;
    }
  }

  protected isDeadlineExceeded(doc: EtaDocumentSummary): boolean {
    return doc.errors.some((e) => e.code === 'SUBMISSION_DEADLINE_EXCEEDED');
  }

  protected addPosSerialRow(): void {
    const existingIds = new Set(this.posSerialRows().map((r) => r.deviceId));
    const nextDevice = this.devices().find((d) => !existingIds.has(d.id));
    this.posSerialRows.update((rows) => [
      ...rows,
      {
        deviceId: nextDevice?.id ?? '',
        serialNo: '',
        osVersion: 'Android 13',
        modelFramework: '1',
        presharedKeyRef: '',
        lastSubmittedUuid: '',
        lastSubmittedSeq: 0,
      },
    ]);
  }

  protected removePosSerialRow(index: number): void {
    this.posSerialRows.update((rows) => rows.filter((_, i) => i !== index));
  }

  protected async saveSettings(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId || this.savingSettings()) return;

    this.actionError.set(null);
    this.actionMessage.set(null);

    if (!/^\d{9}$/.test(this.taxpayerRin.trim())) {
      this.actionError.set('الرقم الضريبي (RIN) يجب أن يتكون من 9 أرقام.');
      return;
    }
    if (!this.activityCode.trim() || !this.clientId.trim()) {
      this.actionError.set('يرجى إدخال كود النشاط و Client ID.');
      return;
    }
    if (!SECRET_MANAGER_REF_REGEX.test(this.clientSecretRef.trim())) {
      this.actionError.set(
        'مرجع Client Secret يجب أن يكون مسار Secret Manager كامل (projects/.../secrets/.../versions/...).',
      );
      return;
    }

    const posSerials: Record<
      string,
      {
        serialNo: string;
        osVersion: string;
        modelFramework: string;
        presharedKeyRef: string;
      }
    > = {};

    for (const row of this.posSerialRows()) {
      const devId = row.deviceId.trim();
      if (!devId) continue;
      if (!row.serialNo.trim()) {
        this.actionError.set(`يرجى إدخال الرقم التسلسلي للجهاز ${devId}.`);
        return;
      }
      if (!SECRET_MANAGER_REF_REGEX.test(row.presharedKeyRef.trim())) {
        this.actionError.set(
          `مرجع المفتاح المشترك للجهاز ${devId} يجب أن يكون مسار Secret Manager صالح.`,
        );
        return;
      }
      posSerials[devId] = {
        serialNo: row.serialNo.trim(),
        osVersion: row.osVersion.trim() || 'Android 13',
        modelFramework: row.modelFramework.trim() || '1',
        presharedKeyRef: row.presharedKeyRef.trim(),
      };
    }

    this.savingSettings.set(true);
    try {
      const res = await this.gateway.upsertEtaSettings({
        companyId,
        enabled: this.enabled,
        environment: this.environment,
        taxpayerRin: this.taxpayerRin.trim(),
        activityCode: this.activityCode.trim(),
        clientId: this.clientId.trim(),
        clientSecretRef: this.clientSecretRef.trim(),
        defaultItemType: this.defaultItemType,
        defaultTaxType: this.defaultTaxType.trim() || 'T1',
        defaultTaxSubtype: this.defaultTaxSubtype.trim() || 'V009',
        defaultUnitCode: this.defaultUnitCode.trim() || 'EA',
        submissionDeadlineHours: Math.max(1, Math.min(168, Math.trunc(this.submissionDeadlineHours))),
        offlineWarningHours: Math.max(1, Math.min(168, Math.trunc(this.offlineWarningHours))),
        posSerials,
      });
      this.actionMessage.set(`تم حفظ إعدادات الإيصال الإلكتروني (الإصدار ${res.revision}).`);
      await this.loadAll(companyId);
    } catch (error) {
      this.actionError.set(
        mapCallableErrorMessage(error, 'تعذر حفظ إعدادات الإيصال الإلكتروني.'),
      );
    } finally {
      this.savingSettings.set(false);
    }
  }

  protected async retryDocument(doc: EtaDocumentSummary, forceTokenRefresh: boolean): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId || this.retryingId()) return;

    this.actionError.set(null);
    this.actionMessage.set(null);
    this.retryingId.set(doc.internalId);
    try {
      await this.gateway.retryEtaDocument({
        companyId,
        internalId: doc.internalId,
        forceTokenRefresh,
      });
      this.actionMessage.set(
        forceTokenRefresh
          ? `تمت جدولة إعادة إرسال الإيصال ${doc.receiptNumber} مع تحديث توكن POS.`
          : `تمت إعادة الإيصال ${doc.receiptNumber} لطابور الإرسال.`,
      );
      await this.loadAll(companyId);
    } catch (error) {
      this.actionError.set(
        mapCallableErrorMessage(error, 'تعذر إعادة إرسال الإيصال الإلكتروني.'),
      );
    } finally {
      this.retryingId.set(null);
    }
  }

  private async loadAll(companyId: string): Promise<void> {
    this.loading.set(true);
    this.loadError.set(null);
    const scope = this.tenant.resolvedBranchScope();
    try {
      const [settings, docsPage, devices] = await Promise.all([
        this.etaModuleEnabled()
          ? this.gateway.getEtaSettings(companyId)
          : Promise.resolve(null),
        this.etaModuleEnabled()
          ? this.gateway.listEtaDocuments(companyId, scope, 200)
          : Promise.resolve({ items: [] as readonly EtaDocumentSummary[], truncated: false }),
        this.gateway.listDevices(companyId, scope).catch(() => [] as readonly DeviceSummary[]),
      ]);
      this.settings.set(settings);
      this.documents.set(docsPage.items);
      this.documentsTruncated.set(docsPage.truncated);
      this.devices.set(devices);
      this.hydrateForm(settings);
    } catch (error) {
      this.loadError.set(
        mapCallableErrorMessage(error, 'تعذر تحميل بيانات الإيصال الإلكتروني (ETA).'),
      );
    } finally {
      this.loading.set(false);
    }
  }

  private hydrateForm(cfg: EtaSettingsSummary | null): void {
    if (!cfg) {
      this.enabled = false;
      this.environment = 'preprod';
      this.taxpayerRin = this.tenant.activeCompany()?.taxRegistrationNo ?? '';
      this.activityCode = '';
      this.clientId = '';
      this.clientSecretRef = '';
      this.defaultItemType = 'EGS';
      this.defaultTaxType = 'T1';
      this.defaultTaxSubtype = 'V009';
      this.defaultUnitCode = 'EA';
      this.submissionDeadlineHours = 24;
      this.offlineWarningHours = 18;
      this.posSerialRows.set([]);
      return;
    }

    this.enabled = cfg.enabled;
    this.environment = cfg.environment;
    this.taxpayerRin = cfg.taxpayerRin;
    this.activityCode = cfg.activityCode;
    this.clientId = cfg.clientId;
    this.clientSecretRef = cfg.clientSecretRef;
    this.defaultItemType = cfg.defaultItemType;
    this.defaultTaxType = cfg.defaultTaxType;
    this.defaultTaxSubtype = cfg.defaultTaxSubtype;
    this.defaultUnitCode = cfg.defaultUnitCode;
    this.submissionDeadlineHours = cfg.submissionDeadlineHours;
    this.offlineWarningHours = cfg.offlineWarningHours;
    this.posSerialRows.set(
      Object.entries(cfg.posSerials).map(([deviceId, entry]) => ({
        deviceId,
        serialNo: entry.serialNo,
        osVersion: entry.osVersion,
        modelFramework: entry.modelFramework,
        presharedKeyRef: entry.presharedKeyRef,
        lastSubmittedUuid: entry.lastSubmittedUuid,
        lastSubmittedSeq: entry.lastSubmittedSeq,
      })),
    );
  }
}
