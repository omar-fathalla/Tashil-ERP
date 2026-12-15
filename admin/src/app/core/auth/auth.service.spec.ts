import { EnvironmentInjector, runInInjectionContext } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { ActivatedRouteSnapshot, provideRouter, RouterStateSnapshot, UrlTree } from '@angular/router';
import { vi } from 'vitest';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { FIREBASE_GATEWAY } from '../firebase/firebase-gateway';
import { parseAdminClaims } from '../models/admin.models';
import { authGuard, guestGuard, permissionGuard } from './auth.guards';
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

  it('derives isDevice from role === "device" and rejects device sessions on hydrate and signIn', async () => {
    const parsedDeviceClaims = parseAdminClaims({
      cid: 'comp-1',
      role: 'device',
      did: 'dev-1',
      bid: 'b1',
      mods: ['core'],
      pv: 1,
    });
    expect(parsedDeviceClaims.isDevice).toBe(true);
    expect(parsedDeviceClaims.bids).toBeUndefined();

    setup({
      initialSession: {
        uid: 'device-uid-1',
        email: null,
        displayName: 'POS 1',
        claims: parsedDeviceClaims,
      },
    });

    await authService.waitUntilReady();
    expect(authService.isAuthenticated()).toBe(false);
    expect(authService.errorMessage()).toBe(DEVICE_SESSION_REJECTED_ERROR);
    expect(gateway.signOutSpy).toHaveBeenCalledTimes(1);

    vi.spyOn(gateway, 'signInWithEmail').mockResolvedValueOnce({
      uid: 'device-uid-1',
      email: 'pos@tashil.eg',
      displayName: 'POS 1',
      claims: parsedDeviceClaims,
    });
    await expect(authService.signIn('pos@tashil.eg', 'secret-password')).rejects.toThrow(
      DEVICE_SESSION_REJECTED_ERROR,
    );
    expect(gateway.signOutSpy).toHaveBeenCalledTimes(2);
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

  it('redirects a cashier without admin/product permissions away from protected routes', async () => {
    setup({
      initialSession: {
        uid: 'u-cashier',
        email: 'cashier@tashil.eg',
        displayName: 'كاشير',
        claims: { ...DEFAULT_ADMIN_CLAIMS, role: 'cashier', bids: ['b1'] },
      },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: 'mem-c1',
          companyName: 'متجر النيل',
          roleId: 'cashier',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'NILE01',
          legalName: 'شركة النيل',
          tradeName: 'متجر النيل',
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
        },
      },
      rolesByCompany: {
        'comp-1': [
          {
            id: 'cashier',
            companyId: 'comp-1',
            name: 'كاشير',
            nameEn: 'Cashier',
            isSystem: true,
            permissions: [
              'products.view',
              'inventory.view',
              'pos.sell',
              'shifts.open_close',
              'shifts.cash_in',
              'parties.view',
            ],
            maxDiscountBp: 0,
            revision: 1,
          },
        ],
      },
    });

    const dummyRoute = {} as ActivatedRouteSnapshot;
    const dummyState = {} as RouterStateSnapshot;

    const productsGuard = permissionGuard(['products.edit', 'products.price_change']);
    const result = await runInInjectionContext(injector, () =>
      productsGuard(dummyRoute, dummyState),
    );
    expect(result instanceof UrlTree).toBe(true);
    expect((result as UrlTree).toString()).toBe('/overview');

    const companiesGuard = permissionGuard(['admin.settings', 'admin.branches']);
    expect(
      ((await runInInjectionContext(injector, () =>
        companiesGuard(dummyRoute, dummyState),
      )) as UrlTree).toString(),
    ).toBe('/overview');

    const membersGuard = permissionGuard(['admin.members', 'admin.roles']);
    expect(
      ((await runInInjectionContext(injector, () =>
        membersGuard(dummyRoute, dummyState),
      )) as UrlTree).toString(),
    ).toBe('/overview');

    const devicesGuard = permissionGuard(['admin.devices']);
    expect(
      ((await runInInjectionContext(injector, () =>
        devicesGuard(dummyRoute, dummyState),
      )) as UrlTree).toString(),
    ).toBe('/overview');
  });
});
