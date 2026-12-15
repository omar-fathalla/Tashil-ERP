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
          import('./features/placeholder/module-placeholder-page').then(
            (m) => m.ModulePlaceholderPageComponent,
          ),
        title: 'الشركات والإعدادات — لوحة إدارة تسهيل',
        data: {
          title: 'إدارة الشركات والإعدادات',
          description:
            'عرض وإدارة إعدادات الشركة والفروع والوحدات ستتوفر ضمن المرحلة التالية (TAS2-79).',
        },
      },
      {
        path: 'members',
        loadComponent: () =>
          import('./features/placeholder/module-placeholder-page').then(
            (m) => m.ModulePlaceholderPageComponent,
          ),
        title: 'المستخدمون والأدوار — لوحة إدارة تسهيل',
        data: {
          title: 'إدارة المستخدمين والأدوار',
          description:
            'شاشة إدارة الأعضاء وتعيين الصلاحيات ستتوفر ضمن المرحلة التالية (TAS2-79).',
        },
      },
      {
        path: 'products',
        loadComponent: () =>
          import('./features/placeholder/module-placeholder-page').then(
            (m) => m.ModulePlaceholderPageComponent,
          ),
        title: 'المنتجات والأصناف — لوحة إدارة تسهيل',
        data: {
          title: 'إدارة المنتجات والأصناف',
          description:
            'شاشة المنتجات والأصناف واستيراد CSV ستتوفر ضمن المرحلة التالية (TAS2-79).',
        },
      },
    ],
  },
  { path: '**', redirectTo: 'overview' },
];
