import { Routes } from '@angular/router';
import { authGuard, guestGuard, permissionGuard } from './core/auth/auth.guards';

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
        canActivate: [permissionGuard(['admin.settings', 'admin.branches'])],
        loadComponent: () =>
          import('./features/companies/companies-page').then((m) => m.CompaniesPageComponent),
        title: 'الشركات والفروع — لوحة إدارة تسهيل',
      },
      {
        path: 'members',
        canActivate: [permissionGuard(['admin.members', 'admin.roles'])],
        loadComponent: () =>
          import('./features/members/members-page').then((m) => m.MembersPageComponent),
        title: 'المستخدمون والأدوار — لوحة إدارة تسهيل',
      },
      {
        path: 'products',
        canActivate: [permissionGuard(['products.edit', 'products.price_change'])],
        loadComponent: () =>
          import('./features/products/products-page').then((m) => m.ProductsPageComponent),
        title: 'المنتجات والأسعار — لوحة إدارة تسهيل',
      },
      {
        path: 'devices',
        canActivate: [permissionGuard(['admin.devices'])],
        loadComponent: () =>
          import('./features/devices/devices-page').then((m) => m.DevicesPageComponent),
        title: 'أجهزة نقطة البيع — لوحة إدارة تسهيل',
      },
      {
        path: 'reports',
        canActivate: [permissionGuard(['reports.view_sales'])],
        loadComponent: () =>
          import('./features/reports/daily-reports-page').then(
            (m) => m.DailyReportsPageComponent,
          ),
        title: 'التقارير اليومية — لوحة إدارة تسهيل',
      },
      {
        path: 'stock-report',
        canActivate: [permissionGuard(['inventory.view', 'reports.view_sales'])],
        loadComponent: () =>
          import('./features/reports/stock-report-page').then(
            (m) => m.StockReportPageComponent,
          ),
        title: 'تقرير المخزون والنواقص — لوحة إدارة تسهيل',
      },
      {
        path: 'best-sellers',
        canActivate: [permissionGuard(['reports.view_sales'])],
        loadComponent: () =>
          import('./features/reports/best-sellers-page').then(
            (m) => m.BestSellersPageComponent,
          ),
        title: 'تقرير الأكثر مبيعًا — لوحة إدارة تسهيل',
      },
      {
        path: 'expenses',
        canActivate: [permissionGuard(['expenses.view', 'expenses.create'])],
        loadComponent: () =>
          import('./features/expenses/expenses-page').then(
            (m) => m.ExpensesPageComponent,
          ),
        title: 'المصروفات — لوحة إدارة تسهيل',
      },
      {
        path: 'credit',
        canActivate: [permissionGuard(['parties.view', 'credit.collect', 'credit.sell_on_credit'])],
        loadComponent: () =>
          import('./features/credit/credit-page').then(
            (m) => m.CreditPageComponent,
          ),
        title: 'الآجل وأعمار الديون — لوحة إدارة تسهيل',
      },
      {
        path: 'operations',
        canActivate: [permissionGuard(['admin.settings'])],
        loadComponent: () =>
          import('./features/operations/operations-page').then(
            (m) => m.OperationsPageComponent,
          ),
        title: 'التدقيق وصحة المزامنة — لوحة إدارة تسهيل',
      },
      {
        path: 'eta',
        canActivate: [permissionGuard(['admin.settings', 'eta.submit'])],
        loadComponent: () =>
          import('./features/eta/eta-page').then((m) => m.EtaPageComponent),
        title: 'الإيصال الإلكتروني (ETA) — لوحة إدارة تسهيل',
      },
    ],
  },
  { path: '**', redirectTo: 'overview' },
];
