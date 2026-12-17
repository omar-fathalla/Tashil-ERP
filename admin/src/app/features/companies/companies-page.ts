import {
  ChangeDetectionStrategy,
  Component,
  computed,
  effect,
  inject,
  signal,
  untracked,
} from '@angular/core';
import { AbstractControl, FormBuilder, ReactiveFormsModule, ValidationErrors, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  AddressData,
  BranchSummary,
  CompanySummary,
  MODULE_CATALOG,
} from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { formatBasisPointsForInput, parseBasisPoints } from '../../core/utils/money';
import { nextUlid } from '../../core/utils/ulid';

function nullableTrimmed(value: string): string | null {
  const trimmed = value.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function basisPointsValidator(control: AbstractControl<string>): ValidationErrors | null {
  return parseBasisPoints(control.value) === null ? { invalidBasisPoints: true } : null;
}

function buildAddressPayload(raw: {
  country: string;
  governorate: string;
  regionCity: string;
  street: string;
  buildingNumber: string;
}): AddressData | null {
  const country = raw.country.trim();
  const governorate = raw.governorate.trim();
  const regionCity = raw.regionCity.trim();
  const street = raw.street.trim();
  const buildingNumber = raw.buildingNumber.trim();

  if (!country && !governorate && !regionCity && !street && !buildingNumber) {
    return null;
  }

  return {
    ...(country ? { country } : {}),
    ...(governorate ? { governorate } : {}),
    ...(regionCity ? { regionCity } : {}),
    ...(street ? { street } : {}),
    ...(buildingNumber ? { buildingNumber } : {}),
  };
}

@Component({
  selector: 'tashil-companies-page',
  imports: [
    ReactiveFormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatSelectModule,
    MatSlideToggleModule,
  ],
  templateUrl: './companies-page.html',
  styleUrl: './companies-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class CompaniesPageComponent {
  private readonly fb = inject(FormBuilder);
  private readonly gateway = inject(FIREBASE_GATEWAY);
  private readonly authService = inject(AuthService);
  protected readonly tenant = inject(TenantContextService);

  protected readonly moduleCatalog = MODULE_CATALOG;
  protected readonly isSuperAdmin = computed(
    () => this.authService.currentClaims()?.sa === true,
  );
  protected readonly enabledModules = signal<ReadonlySet<string>>(
    new Set(['core', 'sync_admin']),
  );
  protected readonly loadingModules = signal(false);
  protected readonly savingModules = signal(false);

  protected readonly savingCompany = signal(false);
  protected readonly savingBranch = signal(false);
  protected readonly deletingBranchId = signal<string | null>(null);
  protected readonly editingBranchId = signal<string | null>(null);
  protected readonly statusMessage = signal<string | null>(null);
  protected readonly errorMessage = signal<string | null>(null);

  protected readonly companyForm = this.fb.nonNullable.group({
    tradeName: ['', [Validators.required, Validators.maxLength(200)]],
    legalName: ['', [Validators.required, Validators.maxLength(200)]],
    taxRegistrationNo: ['', [Validators.maxLength(50)]],
    commercialRegisterNo: ['', [Validators.maxLength(50)]],
    pricesIncludeVat: [true],
    defaultVatPercentText: ['14', [Validators.required, basisPointsValidator]],
    maxOfflineHours: [24, [Validators.required, Validators.min(1), Validators.max(720)]],
    receiptHeader: ['', [Validators.maxLength(500)]],
    receiptFooter: ['', [Validators.maxLength(500)]],
  });

  protected readonly branchForm = this.fb.nonNullable.group({
    name: ['', [Validators.required, Validators.maxLength(120)]],
    code: ['', [Validators.required, Validators.maxLength(32)]],
    kind: ['store' as 'store' | 'warehouse', [Validators.required]],
    phone: ['', [Validators.maxLength(32)]],
    etaBranchId: ['', [Validators.maxLength(64)]],
    country: ['EG', [Validators.maxLength(4)]],
    governorate: ['', [Validators.maxLength(100)]],
    regionCity: ['', [Validators.maxLength(100)]],
    street: ['', [Validators.maxLength(200)]],
    buildingNumber: ['', [Validators.maxLength(50)]],
    isActive: [true],
  });

  constructor() {
    effect(() => {
      const company = this.tenant.activeCompany();
      if (company) {
        untracked(() => this.patchCompanyForm(company));
      }
    });

    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      const sa = this.isSuperAdmin();
      if (!companyId || !sa) {
        return;
      }
      void untracked(() => this.loadModules(companyId));
    });
  }

  protected isModuleEnabled(moduleId: string): boolean {
    return this.enabledModules().has(moduleId);
  }

  protected toggleModule(moduleId: string, checked: boolean): void {
    const def = MODULE_CATALOG.find((m) => m.id === moduleId);
    if (!def || def.alwaysEnabled) {
      return;
    }
    const next = new Set(this.enabledModules());
    next.add('core');
    next.add('sync_admin');

    if (checked) {
      const enableWithDeps = (id: string) => {
        if (next.has(id)) return;
        next.add(id);
        const mod = MODULE_CATALOG.find((m) => m.id === id);
        if (mod) {
          for (const dep of mod.dependencies) {
            enableWithDeps(dep);
          }
        }
      };
      enableWithDeps(moduleId);
    } else {
      const disableWithDependents = (id: string) => {
        next.delete(id);
        for (const mod of MODULE_CATALOG) {
          if (mod.dependencies.includes(id) && next.has(mod.id)) {
            disableWithDependents(mod.id);
          }
        }
      };
      disableWithDependents(moduleId);
    }

    this.enabledModules.set(next);
  }

  protected async saveModules(): Promise<void> {
    const company = this.tenant.activeCompany();
    if (!company || !this.isSuperAdmin() || this.savingModules()) {
      return;
    }

    this.savingModules.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      const modules = Array.from(this.enabledModules()).sort();
      const result = await this.gateway.setCompanyModules({
        companyId: company.id,
        modules,
      });
      this.enabledModules.set(new Set(result.modules));
      if (this.authService.currentClaims()?.cid === company.id) {
        await this.authService.refreshClaims(company.id).catch(() => null);
      }
      await this.tenant.reload();
      this.statusMessage.set(
        `تم تحديث الوحدات المفعلة (إصدار الصلاحيات ${result.permissionsVersion}) وتحديث ${result.refreshedUsers} حساب/جهاز.`,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingModules.set(false);
    }
  }

  private async loadModules(companyId: string): Promise<void> {
    this.loadingModules.set(true);
    try {
      const records = await this.gateway.listCompanyModules(companyId);
      const set = new Set<string>(['core', 'sync_admin']);
      if (records.length > 0) {
        for (const rec of records) {
          if (rec.enabled) {
            set.add(rec.id);
          }
        }
      } else {
        for (const m of this.authService.currentClaims()?.mods ?? []) {
          set.add(m);
        }
      }
      this.enabledModules.set(set);
    } catch {
      // Keep current set on transient failure.
    } finally {
      this.loadingModules.set(false);
    }
  }

  protected editBranch(branch: BranchSummary): void {
    this.editingBranchId.set(branch.id);
    this.branchForm.reset({
      name: branch.name,
      code: branch.code,
      kind: branch.kind === 'warehouse' ? 'warehouse' : 'store',
      phone: branch.phone ?? '',
      etaBranchId: branch.etaBranchId ?? '',
      country: branch.address?.country ?? '',
      governorate: branch.address?.governorate ?? '',
      regionCity: branch.address?.regionCity ?? '',
      street: branch.address?.street ?? '',
      buildingNumber: branch.address?.buildingNumber ?? '',
      isActive: branch.isActive,
    });
    this.errorMessage.set(null);
    this.statusMessage.set(null);
  }

  protected resetBranchForm(): void {
    this.editingBranchId.set(null);
    this.branchForm.reset({
      name: '',
      code: '',
      kind: 'store',
      phone: '',
      etaBranchId: '',
      country: 'EG',
      governorate: '',
      regionCity: '',
      street: '',
      buildingNumber: '',
      isActive: true,
    });
  }

  protected async saveCompany(): Promise<void> {
    const company = this.tenant.activeCompany();
    if (!company || this.savingCompany()) {
      return;
    }

    this.companyForm.markAllAsTouched();
    if (this.companyForm.invalid) {
      return;
    }

    const raw = this.companyForm.getRawValue();
    const defaultVatRateBp = parseBasisPoints(raw.defaultVatPercentText);
    if (defaultVatRateBp === null) {
      this.errorMessage.set('نسبة الضريبة يجب أن تكون بين 0 و 100.');
      return;
    }

    this.savingCompany.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'company',
        id: company.id,
        expectedRevision: company.revision,
        data: {
          tradeName: raw.tradeName.trim(),
          legalName: raw.legalName.trim(),
          taxRegistrationNo: nullableTrimmed(raw.taxRegistrationNo),
          commercialRegisterNo: nullableTrimmed(raw.commercialRegisterNo),
          pricesIncludeVat: raw.pricesIncludeVat,
          defaultVatRateBp,
          maxOfflineHours: Math.trunc(raw.maxOfflineHours),
          receiptHeader: nullableTrimmed(raw.receiptHeader),
          receiptFooter: nullableTrimmed(raw.receiptFooter),
        },
      });
      await this.tenant.reload();
      this.statusMessage.set('تم حفظ إعدادات الشركة بنجاح.');
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingCompany.set(false);
    }
  }

  protected async saveBranch(): Promise<void> {
    if (this.savingBranch()) {
      return;
    }
    this.branchForm.markAllAsTouched();
    if (this.branchForm.invalid) {
      return;
    }

    const raw = this.branchForm.getRawValue();
    const editingId = this.editingBranchId();
    const existing = editingId
      ? this.tenant.branches().find((b) => b.id === editingId)
      : undefined;

    this.savingBranch.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'branches',
        id: editingId ?? nextUlid(),
        ...(existing?.revision !== undefined ? { expectedRevision: existing.revision } : {}),
        data: {
          name: raw.name.trim(),
          code: raw.code.trim().toUpperCase(),
          kind: raw.kind,
          address: buildAddressPayload(raw),
          phone: nullableTrimmed(raw.phone),
          etaBranchId: nullableTrimmed(raw.etaBranchId),
          isActive: raw.isActive,
        },
      });
      await this.tenant.reload();
      this.resetBranchForm();
      this.statusMessage.set(editingId ? 'تم تحديث بيانات الفرع بنجاح.' : 'تم إضافة الفرع بنجاح.');
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingBranch.set(false);
    }
  }

  protected async deleteBranch(branch: BranchSummary): Promise<void> {
    if (this.deletingBranchId()) {
      return;
    }
    this.deletingBranchId.set(branch.id);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'branches',
        id: branch.id,
        ...(branch.revision !== undefined ? { expectedRevision: branch.revision } : {}),
        delete: true,
      });
      if (this.editingBranchId() === branch.id) {
        this.resetBranchForm();
      }
      await this.tenant.reload();
      this.statusMessage.set(`تم إيقاف/أرشفة فرع "${branch.name}".`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.deletingBranchId.set(null);
    }
  }

  private patchCompanyForm(company: CompanySummary): void {
    this.companyForm.reset({
      tradeName: company.tradeName,
      legalName: company.legalName,
      taxRegistrationNo: company.taxRegistrationNo ?? '',
      commercialRegisterNo: company.commercialRegisterNo ?? '',
      pricesIncludeVat: company.pricesIncludeVat,
      defaultVatPercentText: formatBasisPointsForInput(company.defaultVatRateBp),
      maxOfflineHours: company.maxOfflineHours,
      receiptHeader: company.receiptHeader ?? '',
      receiptFooter: company.receiptFooter ?? '',
    });
  }
}
