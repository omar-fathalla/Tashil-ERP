import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { TenantContextService } from '../tenant/tenant-context.service';
import { AuthService } from './auth.service';

export const authGuard: CanActivateFn = async () => {
  const authService = inject(AuthService);
  const router = inject(Router);

  await authService.waitUntilReady();
  return authService.isAuthenticated() ? true : router.createUrlTree(['/login']);
};

export const guestGuard: CanActivateFn = async () => {
  const authService = inject(AuthService);
  const router = inject(Router);

  await authService.waitUntilReady();
  return authService.isAuthenticated() ? router.createUrlTree(['/overview']) : true;
};

export function permissionGuard(requiredPermissions: readonly string[]): CanActivateFn {
  return async () => {
    const authService = inject(AuthService);
    const tenant = inject(TenantContextService);
    const router = inject(Router);

    await tenant.ensureLoaded();
    if (!authService.isAuthenticated()) {
      return router.createUrlTree(['/login']);
    }
    return tenant.hasAnyPermission(requiredPermissions)
      ? true
      : router.createUrlTree(['/overview']);
  };
}
