import { Routes } from '@angular/router';
import { authGuard, guestGuard } from './core/auth/auth.guards';

export const routes: Routes = [
  {
    path: 'login',
    loadComponent: () =>
      import('./features/auth/login-page').then((m) => m.LoginPageComponent),
    canActivate: [guestGuard],
    title: 'تسجيل الدخول — لوحة إدارة تسهيل',
  },
  {
    path: '',
    loadComponent: () =>
      import('./features/shell/admin-shell').then((m) => m.AdminShellComponent),
    canActivate: [authGuard],
    children: [
      { path: '', pathMatch: 'full', redirectTo: 'overview' },
      {
        path: 'overview',
        loadComponent: () =>
          import('./features/overview/overview-page').then((m) => m.OverviewPageComponent),
        title: 'نظرة عامة — لوحة إدارة تسهيل',
      },
      {
        path: 'companies',
        loadComponent: () =>
          import('./features/companies/companies-page').then((m) => m.CompaniesPageComponent),
        title: 'الشركات والفروع — لوحة إدارة تسهيل',
      },
      {
        path: 'members',
        loadComponent: () =>
          import('./features/members/members-page').then((m) => m.MembersPageComponent),
        title: 'المستخدمون والأدوار — لوحة إدارة تسهيل',
      },
      {
        path: 'products',
        loadComponent: () =>
          import('./features/products/products-page').then((m) => m.ProductsPageComponent),
        title: 'المنتجات والأسعار — لوحة إدارة تسهيل',
      },
    ],
  },
  { path: '**', redirectTo: 'overview' },
];
