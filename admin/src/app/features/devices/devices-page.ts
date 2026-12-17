import {
  ChangeDetectionStrategy,
  Component,
  computed,
  effect,
  inject,
  signal,
  untracked,
} from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { ActivateDeviceResult, DeviceSummary } from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import {
  formatCairoDateTime,
  formatSyncAgeLabel,
  isDeviceSyncStale,
} from '../../core/utils/date-sync';

const ACTIVATION_CODE_PATTERN = /^([A-Za-z0-9_-]{16,128})?$/;

@Component({
  selector: 'tashil-devices-page',
  imports: [
    ReactiveFormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatSlideToggleModule,
  ],
  templateUrl: './devices-page.html',
  styleUrl: './devices-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class DevicesPageComponent {
  private readonly fb = inject(FormBuilder);
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  protected readonly devices = signal<readonly DeviceSummary[]>([]);
  protected readonly loading = signal(false);
  protected readonly activating = signal(false);
  protected readonly revoking = signal(false);
  protected readonly revokingTarget = signal<DeviceSummary | null>(null);
  protected readonly lastActivated = signal<ActivateDeviceResult | null>(null);
  protected readonly statusMessage = signal<string | null>(null);
  protected readonly errorMessage = signal<string | null>(null);
  protected readonly asOfMs = signal<number>(Date.now());

  protected readonly storeBranches = computed(() =>
    this.tenant.branches().filter((b) => b.isActive && b.kind === 'store'),
  );

  protected readonly branchNames = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const branch of this.tenant.branches()) {
      map.set(branch.id, branch.name);
    }
    return map;
  });

  protected readonly activateForm = this.fb.nonNullable.group({
    branchId: ['', [Validators.required]],
    label: ['', [Validators.required, Validators.maxLength(80)]],
    serialNo: ['', [Validators.maxLength(80)]],
    activationCode: ['', [Validators.pattern(ACTIVATION_CODE_PATTERN)]],
  });

  protected readonly revokeForm = this.fb.nonNullable.group({
    reason: ['', [Validators.required, Validators.maxLength(200)]],
    immediateLockout: [false],
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      const stores = this.storeBranches();
      if (!companyId) {
        untracked(() => this.devices.set([]));
        return;
      }
      if (!this.activateForm.controls.branchId.value && stores.length > 0) {
        this.activateForm.controls.branchId.setValue(stores[0]!.id);
      }
      void untracked(() => this.loadDevices(companyId));
    });
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      await this.loadDevices(companyId);
    }
  }

  protected branchName(branchId: string): string {
    return this.branchNames().get(branchId) ?? branchId;
  }

  protected formatLastSync(device: DeviceSummary): string {
    return formatCairoDateTime(device.lastPushAtMs);
  }

  protected formatSyncAge(device: DeviceSummary): string {
    return formatSyncAgeLabel(device.lastPushAtMs, this.asOfMs());
  }

  protected isStale(device: DeviceSummary): boolean {
    return isDeviceSyncStale(device, this.asOfMs());
  }

  protected async activate(): Promise<void> {
    if (this.activating()) {
      return;
    }
    this.activateForm.markAllAsTouched();
    if (this.activateForm.invalid) {
      return;
    }

    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }

    const raw = this.activateForm.getRawValue();
    const serialNo = raw.serialNo.trim();
    const activationCode = raw.activationCode.trim();

    this.activating.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      const result = await this.gateway.activateDevice({
        branchId: raw.branchId,
        label: raw.label.trim(),
        ...(serialNo.length > 0 ? { serialNo } : {}),
        ...(activationCode.length > 0 ? { activationCode } : {}),
      });
      this.lastActivated.set(result);
      this.activateForm.patchValue({
        label: '',
        serialNo: '',
        activationCode: '',
      });
      await this.loadDevices(companyId);
      this.statusMessage.set(
        `تم تفعيل الجهاز ببادئة الفواتير ${result.invoicePrefix}.`,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.activating.set(false);
    }
  }

  protected openRevoke(device: DeviceSummary): void {
    this.revokingTarget.set(device);
    this.revokeForm.reset({
      reason: '',
      immediateLockout: false,
    });
    this.errorMessage.set(null);
    this.statusMessage.set(null);
  }

  protected cancelRevoke(): void {
    this.revokingTarget.set(null);
  }

  protected async confirmRevoke(): Promise<void> {
    const target = this.revokingTarget();
    const companyId = this.tenant.selectedCompanyId();
    if (!target || !companyId || this.revoking()) {
      return;
    }
    this.revokeForm.markAllAsTouched();
    if (this.revokeForm.invalid) {
      return;
    }

    const raw = this.revokeForm.getRawValue();
    this.revoking.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.revokeDevice({
        deviceId: target.id,
        reason: raw.reason.trim(),
        immediateLockout: raw.immediateLockout,
      });
      this.revokingTarget.set(null);
      await this.loadDevices(companyId);
      this.statusMessage.set(
        raw.immediateLockout
          ? `تم إيقاف الجهاز "${target.label}" وقفل حسابه فوراً.`
          : `تم إلغاء تصريح الجهاز "${target.label}" مع السماح بمزامنة الفواتير المعلقة.`,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.revoking.set(false);
    }
  }

  private async loadDevices(companyId: string): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);

    try {
      const list = await this.gateway.listDevices(
        companyId,
        this.tenant.resolvedBranchScope(),
      );
      this.devices.set(list);
      this.asOfMs.set(Date.now());
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error, 'تعذر تحميل قائمة الأجهزة.'));
    } finally {
      this.loading.set(false);
    }
  }
}
