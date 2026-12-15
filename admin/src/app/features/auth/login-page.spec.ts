import { TestBed } from '@angular/core/testing';
import { provideRouter, Router } from '@angular/router';
import { vi } from 'vitest';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { LoginPageComponent } from './login-page';

describe('LoginPageComponent', () => {
  function setup() {
    const gateway = new FakeFirebaseGateway();
    TestBed.configureTestingModule({
      imports: [LoginPageComponent],
      providers: [
        provideRouter([{ path: 'overview', component: LoginPageComponent }]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });
    const fixture = TestBed.createComponent(LoginPageComponent);
    const router = TestBed.inject(Router);
    fixture.detectChanges();
    return { fixture, gateway, router };
  }

  it('renders RTL Arabic login card and validates empty form submission', async () => {
    const { fixture, gateway } = setup();
    const root = fixture.nativeElement as HTMLElement;

    expect(root.querySelector('main')?.getAttribute('dir')).toBe('rtl');
    expect(root.textContent).toContain('تسهيل ERP — لوحة الإدارة');

    const formEl = root.querySelector('form')!;
    formEl.dispatchEvent(new Event('submit'));
    fixture.detectChanges();

    expect(gateway.signInWithEmailSpy).not.toHaveBeenCalled();
    expect(root.textContent).toContain('البريد الإلكتروني مطلوب.');
  });

  it('signs in with valid credentials and navigates to /overview', async () => {
    const { fixture, gateway, router } = setup();
    const navigateSpy = vi.spyOn(router, 'navigateByUrl').mockResolvedValue(true);

    gateway.emitSession({
      uid: 'u1',
      email: 'owner@tashil.eg',
      displayName: 'عمر',
      claims: DEFAULT_ADMIN_CLAIMS,
    });

    const component = fixture.componentInstance as unknown as {
      form: { setValue(v: { email: string; password: string }): void };
      submit(): Promise<void>;
    };
    component.form.setValue({
      email: 'owner@tashil.eg',
      password: 'secret-password',
    });

    await component.submit();
    fixture.detectChanges();

    expect(gateway.signInWithEmailSpy).toHaveBeenCalledWith(
      'owner@tashil.eg',
      'secret-password',
    );
    expect(navigateSpy).toHaveBeenCalledWith('/overview');
  });
});
