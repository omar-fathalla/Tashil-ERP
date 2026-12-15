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
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatTabsModule } from '@angular/material/tabs';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  formatRoleLabel,
  MemberSummary,
  PERMISSION_CATALOG,
  RoleSummary,
} from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { formatBasisPointsForInput, parseBasisPoints } from '../../core/utils/money';

function basisPointsValidator(control: AbstractControl<string>): ValidationErrors | null {
  return parseBasisPoints(control.value) === null ? { invalidBasisPoints: true } : null;
}

interface PermissionGroup {
  readonly group: string;
  readonly items: readonly { id: string; label: string }[];
}

function buildPermissionGroups(): readonly PermissionGroup[] {
  const byGroup = new Map<string, { id: string; label: string }[]>();
  for (const item of PERMISSION_CATALOG) {
    const existing = byGroup.get(item.group) ?? [];
    existing.push({ id: item.id, label: item.label });
    byGroup.set(item.group, existing);
  }
  return Array.from(byGroup.entries()).map(([group, items]) => ({ group, items }));
}

@Component({
  selector: 'tashil-members-page',
  imports: [
    ReactiveFormsModule,
    MatButtonModule,
    MatCardModule,
    MatCheckboxModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatTabsModule,
  ],
  templateUrl: './members-page.html',
  styleUrl: './members-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MembersPageComponent {
  private readonly fb = inject(FormBuilder);
  private readonly gateway = inject(FIREBASE_GATEWAY);
  private readonly authService = inject(AuthService);
  protected readonly tenant = inject(TenantContextService);

  protected readonly permissionGroups = buildPermissionGroups();
  protected readonly members = signal<readonly MemberSummary[]>([]);
  protected readonly roles = signal<readonly RoleSummary[]>([]);
  protected readonly loading = signal(false);
  protected readonly savingMember = signal(false);
  protected readonly savingRole = signal(false);
  protected readonly editingMemberId = signal<string | null>(null);
  protected readonly editingRoleId = signal<string | null>(null);
  protected readonly selectedPermissions = signal<ReadonlySet<string>>(new Set());
  protected readonly statusMessage = signal<string | null>(null);
  protected readonly errorMessage = signal<string | null>(null);

  protected readonly roleNamesMap = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const role of this.roles()) {
      map.set(role.id, role.name || formatRoleLabel(role.id));
    }
    return map;
  });

  protected readonly branchNamesMap = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const branch of this.tenant.branches()) {
      map.set(branch.id, branch.name);
    }
    return map;
  });

  protected readonly memberForm = this.fb.nonNullable.group({
    displayName: ['', [Validators.required, Validators.maxLength(120)]],
    phone: ['', [Validators.maxLength(32)]],
    uid: [''],
    roleId: ['cashier', [Validators.required]],
    branchIds: [[] as string[]],
    pin: ['', [Validators.pattern(/^(\d{4,6})?$/)]],
    status: ['active' as 'active' | 'invited' | 'disabled', [Validators.required]],
  });

  protected readonly roleForm = this.fb.nonNullable.group({
    name: ['', [Validators.required, Validators.maxLength(80)]],
    nameEn: ['', [Validators.maxLength(80)]],
    maxDiscountPercentText: ['10', [Validators.required, basisPointsValidator]],
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      const claims = this.authService.currentClaims();
      if (!companyId || !claims) {
        untracked(() => {
          this.members.set([]);
          this.roles.set([]);
        });
        return;
      }
      void untracked(() => this.loadData(companyId));
    });
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      await this.loadData(companyId);
    }
  }

  protected roleLabel(roleId: string): string {
    return this.roleNamesMap().get(roleId) ?? formatRoleLabel(roleId);
  }

  protected branchScopeLabel(branchIds: readonly string[]): string {
    if (branchIds.length === 0) {
      return 'كل الفروع';
    }
    const map = this.branchNamesMap();
    return branchIds.map((id) => map.get(id) ?? id).join('، ');
  }

  protected editMember(member: MemberSummary): void {
    this.editingMemberId.set(member.id);
    this.memberForm.reset({
      displayName: member.displayName,
      phone: member.phone ?? '',
      uid: member.uid ?? '',
      roleId: member.roleId,
      branchIds: [...member.branchIds],
      pin: '',
      status:
        member.status === 'invited' || member.status === 'disabled'
          ? member.status
          : 'active',
    });
    this.errorMessage.set(null);
    this.statusMessage.set(null);
  }

  protected resetMemberForm(): void {
    this.editingMemberId.set(null);
    const defaultBranchIds =
      this.tenant.canViewAllBranches() || this.tenant.branches().length === 0
        ? []
        : [this.tenant.branches()[0]!.id];

    this.memberForm.reset({
      displayName: '',
      phone: '',
      uid: '',
      roleId: 'cashier',
      branchIds: defaultBranchIds,
      pin: '',
      status: 'active',
    });
  }

  protected editRole(role: RoleSummary): void {
    this.editingRoleId.set(role.id);
    this.roleForm.reset({
      name: role.name,
      nameEn: role.nameEn ?? '',
      maxDiscountPercentText: formatBasisPointsForInput(role.maxDiscountBp),
    });
    this.selectedPermissions.set(new Set(role.permissions));
    this.errorMessage.set(null);
    this.statusMessage.set(null);
  }

  protected resetRoleForm(): void {
    this.editingRoleId.set(null);
    this.roleForm.reset({
      name: '',
      nameEn: '',
      maxDiscountPercentText: '10',
    });
    this.selectedPermissions.set(new Set());
  }

  protected togglePermission(permissionId: string, checked: boolean): void {
    const next = new Set(this.selectedPermissions());
    if (checked) {
      next.add(permissionId);
    } else {
      next.delete(permissionId);
    }
    this.selectedPermissions.set(next);
  }

  protected async saveMember(): Promise<void> {
    if (this.savingMember()) {
      return;
    }
    this.memberForm.markAllAsTouched();
    if (this.memberForm.invalid) {
      return;
    }

    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }

    const raw = this.memberForm.getRawValue();
    const editingId = this.editingMemberId();
    const trimmedUid = raw.uid.trim();
    const trimmedPhone = raw.phone.trim();
    const trimmedPin = raw.pin.trim();

    this.savingMember.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      const result = await this.gateway.upsertMember({
        ...(editingId ? { memberId: editingId } : {}),
        displayName: raw.displayName.trim(),
        phone: trimmedPhone.length > 0 ? trimmedPhone : null,
        uid: trimmedUid.length > 0 ? trimmedUid : null,
        roleId: raw.roleId,
        branchIds: raw.branchIds,
        ...(trimmedPin.length > 0 ? { pin: trimmedPin } : {}),
        status: raw.status,
      });

      const currentSession = this.authService.session();
      if (currentSession && trimmedUid === currentSession.uid) {
        const refreshed = await this.gateway.refreshSessionClaims(true);
        if (refreshed) {
          this.authService.updateClaims(refreshed);
        }
      }

      await this.loadData(companyId);
      this.resetMemberForm();
      const claimsNote = result.claimsApplied
        ? ` وتم تحديث Custom Claims مباشرة (الإصدار v${result.permissionsVersion}).`
        : trimmedUid.length > 0
          ? ` وتم تحديث العضوية (v${result.permissionsVersion})؛ ستتحدث الصلاحيات عند التبديل للشركة.`
          : '';
      this.statusMessage.set(
        (editingId ? 'تم تحديث بيانات العضو بنجاح.' : 'تمت إضافة العضو بنجاح.') + claimsNote,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingMember.set(false);
    }
  }

  protected async saveRole(): Promise<void> {
    if (this.savingRole() || this.editingRoleId() === 'owner') {
      return;
    }
    this.roleForm.markAllAsTouched();
    if (this.roleForm.invalid) {
      return;
    }

    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }

    const raw = this.roleForm.getRawValue();
    const maxDiscountBp = parseBasisPoints(raw.maxDiscountPercentText);
    if (maxDiscountBp === null) {
      this.errorMessage.set('نسبة الخصم يجب أن تكون بين 0 و 100.');
      return;
    }

    const editingId = this.editingRoleId();
    const nameEn = raw.nameEn.trim();

    this.savingRole.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      const result = await this.gateway.upsertRole({
        ...(editingId ? { roleId: editingId } : {}),
        name: raw.name.trim(),
        nameEn: nameEn.length > 0 ? nameEn : null,
        permissions: Array.from(this.selectedPermissions()),
        maxDiscountBp,
      });

      await this.loadData(companyId);
      this.resetRoleForm();
      this.statusMessage.set(
        `تم حفظ الدور "${result.name}" وتحديث إصدار الصلاحيات (v${result.permissionsVersion}).`,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingRole.set(false);
    }
  }

  private async loadData(companyId: string): Promise<void> {
    const claims = this.authService.currentClaims();
    const scope = this.tenant.resolvedBranchScope();
    const isPrivilegedCompanyWide =
      Boolean(claims?.sa) || claims?.role === 'owner' || (scope !== null && scope.length === 0);

    this.loading.set(true);
    this.errorMessage.set(null);

    try {
      const [members, roles] = await Promise.all([
        this.gateway.listMembers(companyId, scope, isPrivilegedCompanyWide),
        this.gateway.listRoles(companyId),
      ]);
      this.members.set(members);
      this.roles.set(roles);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error, 'تعذر تحميل قائمة الأعضاء والأدوار.'));
    } finally {
      this.loading.set(false);
    }
  }
}
