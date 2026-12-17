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
import { MatTabsModule } from '@angular/material/tabs';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  AuditLogSummary,
  DeadLetterSummary,
  ProjectionFailureSummary,
} from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import { formatCairoDateTime } from '../../core/utils/date-sync';

export type DeadLetterFilter = 'open' | 'resolved' | 'all';
export type FailureFilter = 'failed' | 'resolved' | 'all';

@Component({
  selector: 'tashil-operations-page',
  imports: [
    FormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatTabsModule,
  ],
  templateUrl: './operations-page.html',
  styleUrl: './operations-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class OperationsPageComponent {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  protected readonly loading = signal(false);
  protected readonly busyId = signal<string | null>(null);
  protected readonly statusMessage = signal<string | null>(null);
  protected readonly errorMessage = signal<string | null>(null);

  protected readonly deadLetters = signal<readonly DeadLetterSummary[]>([]);
  protected readonly deadLettersTruncated = signal(false);
  protected readonly projectionFailures = signal<readonly ProjectionFailureSummary[]>([]);
  protected readonly failuresTruncated = signal(false);
  protected readonly auditLogs = signal<readonly AuditLogSummary[]>([]);
  protected readonly auditLogsTruncated = signal(false);

  protected readonly deadLetterFilter = signal<DeadLetterFilter>('open');
  protected readonly failureFilter = signal<FailureFilter>('failed');
  protected readonly auditSearch = signal('');

  protected readonly resolvingDeadLetter = signal<DeadLetterSummary | null>(null);
  protected readonly resolutionNote = signal('');

  protected readonly openDeadLettersCount = computed(
    () => this.deadLetters().filter((d) => d.status === 'open').length,
  );

  protected readonly activeFailuresCount = computed(
    () => this.projectionFailures().filter((f) => f.status === 'failed').length,
  );

  protected readonly filteredDeadLetters = computed<readonly DeadLetterSummary[]>(() => {
    const filter = this.deadLetterFilter();
    return this.deadLetters().filter((d) =>
      filter === 'all' ? true : d.status === filter,
    );
  });

  protected readonly filteredFailures = computed<readonly ProjectionFailureSummary[]>(() => {
    const filter = this.failureFilter();
    return this.projectionFailures().filter((f) =>
      filter === 'all' ? true : f.status === filter,
    );
  });

  protected readonly filteredAuditLogs = computed<readonly AuditLogSummary[]>(() => {
    const q = this.auditSearch().trim().toLowerCase();
    if (!q) return this.auditLogs();
    return this.auditLogs().filter((log) => {
      const hay =
        `${log.action} ${log.targetType} ${log.targetId} ${log.actorMemberId}`.toLowerCase();
      return hay.includes(q);
    });
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      if (!companyId) {
        untracked(() => {
          this.deadLetters.set([]);
          this.projectionFailures.set([]);
          this.auditLogs.set([]);
        });
        return;
      }
      void untracked(() => this.loadData(companyId));
    });
  }

  protected formatDateTime(ms: number | null | undefined): string {
    return formatCairoDateTime(ms);
  }

  protected formatDetails(details: Readonly<Record<string, unknown>> | null): string {
    if (!details) return '—';
    const entries = Object.entries(details);
    if (entries.length === 0) return '—';
    return entries
      .slice(0, 4)
      .map(([k, v]) => `${k}: ${typeof v === 'object' ? JSON.stringify(v) : String(v)}`)
      .join(' | ');
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      await this.loadData(companyId);
    }
  }

  protected startResolveDeadLetter(item: DeadLetterSummary): void {
    this.resolvingDeadLetter.set(item);
    this.resolutionNote.set('');
    this.errorMessage.set(null);
    this.statusMessage.set(null);
  }

  protected cancelResolveDeadLetter(): void {
    this.resolvingDeadLetter.set(null);
    this.resolutionNote.set('');
  }

  protected async confirmResolveDeadLetter(): Promise<void> {
    const target = this.resolvingDeadLetter();
    const companyId = this.tenant.selectedCompanyId();
    if (!target || !companyId || this.busyId()) {
      return;
    }

    this.busyId.set(target.id);
    this.errorMessage.set(null);
    this.statusMessage.set(null);
    try {
      const note = this.resolutionNote().trim();
      await this.gateway.resolveDeadLetter({
        companyId,
        deadLetterId: target.id,
        ...(note.length > 0 ? { resolutionNote: note } : {}),
      });
      this.resolvingDeadLetter.set(null);
      this.resolutionNote.set('');
      await this.loadData(companyId);
      this.statusMessage.set(`تمت معالجة الرسالة المرفوضة (${target.id}) بنجاح.`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.busyId.set(null);
    }
  }

  protected async handleProjectionFailure(
    failure: ProjectionFailureSummary,
    action: 'retry' | 'dismiss',
  ): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId || this.busyId()) {
      return;
    }

    this.busyId.set(failure.id);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      const result = await this.gateway.retryProjectionFailure({
        companyId,
        failureId: failure.id,
        action,
      });
      await this.loadData(companyId);
      if (result.resolved) {
        this.statusMessage.set(
          action === 'dismiss'
            ? `تم تجاهل وإغلاق خطأ المعالجة (${failure.id}).`
            : `تمت إعادة معالجة المستند (${failure.docId}) بنجاح.`,
        );
      } else {
        this.errorMessage.set(
          result.errorMessage
            ? `تعذرت إعادة المعالجة: ${result.errorMessage}`
            : `لم تكتمل إعادة المعالجة (${result.outcome}).`,
        );
      }
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.busyId.set(null);
    }
  }

  private async loadData(companyId: string): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);
    try {
      const [dlPage, pfPage, auditPage] = await Promise.all([
        this.gateway.listDeadLetters(companyId, 200),
        this.gateway.listProjectionFailures(companyId, 200),
        this.gateway.listAuditLogs(companyId, 200),
      ]);
      this.deadLetters.set(dlPage.items);
      this.deadLettersTruncated.set(dlPage.truncated);
      this.projectionFailures.set(pfPage.items);
      this.failuresTruncated.set(pfPage.truncated);
      this.auditLogs.set(auditPage.items);
      this.auditLogsTruncated.set(auditPage.truncated);
    } catch (error) {
      this.errorMessage.set(
        mapCallableErrorMessage(error, 'تعذر تحميل سجلات التدقيق والمزامنة.'),
      );
    } finally {
      this.loading.set(false);
    }
  }
}
