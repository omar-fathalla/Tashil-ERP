import { computed, DestroyRef, inject, Injectable, signal } from '@angular/core';
import { FIREBASE_GATEWAY } from '../firebase/firebase-gateway';
import { AdminClaims, AdminUserSession } from '../models/admin.models';

export const DEVICE_SESSION_REJECTED_ERROR =
  'هذا الحساب مخصص لأجهزة نقاط البيع ولا يملك صلاحية الدخول إلى لوحة الإدارة.';

export function mapAuthErrorMessage(error: unknown): string {
  const code =
    typeof error === 'object' && error !== null && 'code' in error
      ? String((error as { code?: unknown }).code)
      : '';

  switch (code) {
    case 'auth/invalid-credential':
    case 'auth/wrong-password':
    case 'auth/user-not-found':
      return 'البريد الإلكتروني أو كلمة المرور غير صحيحة.';
    case 'auth/invalid-email':
      return 'صيغة البريد الإلكتروني غير صالحة.';
    case 'auth/user-disabled':
      return 'تم تعطيل هذا الحساب. يرجى مراجعة مسؤول النظام.';
    case 'auth/too-many-requests':
      return 'تم تجاوز عدد محاولات الدخول المسموح بها. يرجى المحاولة لاحقاً.';
    case 'auth/network-request-failed':
      return 'تعذر الاتصال بالخادم. تحقق من الشبكة أو تشغيل المحاكي المحلي.';
    default:
      if (error instanceof Error && error.message === DEVICE_SESSION_REJECTED_ERROR) {
        return DEVICE_SESSION_REJECTED_ERROR;
      }
      return 'حدث خطأ غير متوقع أثناء تسجيل الدخول. يرجى المحاولة مرة أخرى.';
  }
}

@Injectable({ providedIn: 'root' })
export class AuthService {
  private readonly gateway = inject(FIREBASE_GATEWAY);
  private readonly destroyRef = inject(DestroyRef);

  private readonly _session = signal<AdminUserSession | null>(null);
  private readonly _initialized = signal(false);
  private readonly _errorMessage = signal<string | null>(null);

  private resolveReady?: () => void;
  private readonly readyPromise = new Promise<void>((resolve) => {
    this.resolveReady = resolve;
  });

  readonly session = this._session.asReadonly();
  readonly initialized = this._initialized.asReadonly();
  readonly errorMessage = this._errorMessage.asReadonly();
  readonly isAuthenticated = computed(
    () => this._session() !== null && !this._session()!.claims.isDevice,
  );
  readonly currentClaims = computed<AdminClaims | null>(
    () => this._session()?.claims ?? null,
  );

  constructor() {
    const unsubscribe = this.gateway.observeSession((nextSession) => {
      if (nextSession?.claims.isDevice) {
        this._session.set(null);
        this._errorMessage.set(DEVICE_SESSION_REJECTED_ERROR);
        void this.gateway.signOut();
      } else {
        this._session.set(nextSession);
      }

      if (!this._initialized()) {
        this._initialized.set(true);
        this.resolveReady?.();
      }
    });

    this.destroyRef.onDestroy(unsubscribe);
  }

  waitUntilReady(): Promise<void> {
    return this.readyPromise;
  }

  async signIn(email: string, password: string): Promise<AdminUserSession> {
    this._errorMessage.set(null);
    try {
      const signedIn = await this.gateway.signInWithEmail(email.trim(), password);
      if (signedIn.claims.isDevice) {
        await this.gateway.signOut();
        throw new Error(DEVICE_SESSION_REJECTED_ERROR);
      }
      this._session.set(signedIn);
      if (!this._initialized()) {
        this._initialized.set(true);
        this.resolveReady?.();
      }
      return signedIn;
    } catch (error) {
      const message = mapAuthErrorMessage(error);
      this._errorMessage.set(message);
      throw new Error(message, { cause: error });
    }
  }

  async signOut(): Promise<void> {
    await this.gateway.signOut();
    this._session.set(null);
  }

  async refreshClaims(companyId?: string): Promise<AdminClaims> {
    const serverClaims = await this.gateway.callRefreshClaims(companyId);
    const refreshed = (await this.gateway.refreshSessionClaims(true)) ?? serverClaims;
    this.updateClaims(refreshed);
    return refreshed;
  }

  updateClaims(claims: AdminClaims): void {
    const current = this._session();
    if (!current) {
      return;
    }
    this._session.set({
      ...current,
      claims,
    });
  }

  clearError(): void {
    this._errorMessage.set(null);
  }
}
