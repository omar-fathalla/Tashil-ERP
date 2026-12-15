import { EnvironmentInjector, runInInjectionContext } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { ActivatedRouteSnapshot, provideRouter, RouterStateSnapshot, UrlTree } from '@angular/router';
import { vi } from 'vitest';
import { FakeFirebaseGateway, DEFAULT_ADMIN_CLAIMS } from '../../../testing/fake-firebase-gateway';
import { FIREBASE_GATEWAY } from '../firebase/firebase-gateway';
import { authGuard, guestGuard } from './auth.guards';
import { AuthService, DEVICE_SESSION_REJECTED_ERROR, mapAuthErrorMessage } from './auth.service';

describe('AuthService & Guards', () => {
  let gateway: FakeFirebaseGateway;
  let authService: AuthService;
  let injector: EnvironmentInjector;

  function setup(initialSession: ConstructorParameters<typeof FakeFirebaseGateway>[0] = {}) {
    gateway = new FakeFirebaseGateway(initialSession);
    TestBed.configureTestingModule({
      providers: [
        provideRouter([]),
        { provide: FIREBASE_GATEWAY, useValue: gateway },
      ],
    });
    authService = TestBed.inject(AuthService);
    injector = TestBed.inject(EnvironmentInjector);
  }

  it('hydrates authenticated staff session and clears it on signOut', async () => {
    setup({
      initialSession: {
        uid: 'staff-1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: DEFAULT_ADMIN_CLAIMS,
      },
    });

    await authService.waitUntilReady();
    expect(authService.initialized()).toBe(true);
    expect(authService.isAuthenticated()).toBe(true);
    expect(authService.currentClaims()?.cid).toBe('comp-1');

    await authService.signOut();
    expect(authService.isAuthenticated()).toBe(false);
    expect(gateway.signOutSpy).toHaveBeenCalledTimes(1);
  });

  it('rejects POS device sessions from entering the admin portal', async () => {
    setup({
      initialSession: {
        uid: 'device-uid-1',
        email: null,
        displayName: 'POS 1',
        claims: { ...DEFAULT_ADMIN_CLAIMS, dev: true },
      },
    });

    await authService.waitUntilReady();
    expect(authService.isAuthenticated()).toBe(false);
    expect(authService.errorMessage()).toBe(DEVICE_SESSION_REJECTED_ERROR);
    expect(gateway.signOutSpy).toHaveBeenCalledTimes(1);
  });

  it('maps Firebase error codes into localized Arabic messages', async () => {
    setup();
    await authService.waitUntilReady();

    vi.spyOn(gateway, 'signInWithEmail').mockRejectedValueOnce({
      code: 'auth/invalid-credential',
    });

    await expect(authService.signIn('bad@tashil.eg', '123456')).rejects.toThrow(
      'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
    );
    expect(mapAuthErrorMessage({ code: 'auth/too-many-requests' })).toContain('محاولات الدخول');
    expect(mapAuthErrorMessage({ code: 'auth/network-request-failed' })).toContain('تعذر الاتصال');
  });

  it('enforces authGuard for unauthenticated users and guestGuard for signed-in staff', async () => {
    setup({ initialSession: null });
    const dummyRoute = {} as ActivatedRouteSnapshot;
    const dummyState = {} as RouterStateSnapshot;

    const unauthResult = await runInInjectionContext(injector, () =>
      authGuard(dummyRoute, dummyState),
    );
    expect(unauthResult instanceof UrlTree).toBe(true);
    expect((unauthResult as UrlTree).toString()).toBe('/login');

    const guestAllowed = await runInInjectionContext(injector, () =>
      guestGuard(dummyRoute, dummyState),
    );
    expect(guestAllowed).toBe(true);

    gateway.emitSession({
      uid: 'staff-1',
      email: 'owner@tashil.eg',
      displayName: 'عمر',
      claims: DEFAULT_ADMIN_CLAIMS,
    });

    const authAllowed = await runInInjectionContext(injector, () =>
      authGuard(dummyRoute, dummyState),
    );
    expect(authAllowed).toBe(true);

    const guestRedirect = await runInInjectionContext(injector, () =>
      guestGuard(dummyRoute, dummyState),
    );
    expect(guestRedirect instanceof UrlTree).toBe(true);
    expect((guestRedirect as UrlTree).toString()).toBe('/overview');
  });
});
