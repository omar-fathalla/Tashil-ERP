import { ModuleId } from "./modules";

/**
 * Canonical permission identifiers (core-schema §2.4, multi-tenant-plan §4.2).
 * Mirrored 1-to-1 in `lib/core/auth/permissions.dart`.
 */
export const PERMISSIONS = {
  // Core / Admin
  adminSettings: "admin.settings",
  adminMembers: "admin.members",
  adminRoles: "admin.roles",
  adminBranches: "admin.branches",
  adminDevices: "admin.devices",
  // Products
  productsView: "products.view",
  productsEdit: "products.edit",
  productsPriceChange: "products.price_change",
  // Inventory
  inventoryView: "inventory.view",
  inventoryAdjust: "inventory.adjust",
  inventoryTransfer: "inventory.transfer",
  inventoryCount: "inventory.count",
  // Receiving
  receivingView: "receiving.view",
  receivingCreate: "receiving.create",
  receivingVoid: "receiving.void",
  // POS
  posSell: "pos.sell",
  posDiscount: "pos.discount",
  posPriceOverride: "pos.price_override",
  posRefund: "pos.refund",
  posCancel: "pos.cancel",
  // Cash Shifts
  shiftsOpenClose: "shifts.open_close",
  shiftsCashIn: "shifts.cash_in",
  shiftsCashOut: "shifts.cash_out",
  // Parties
  partiesView: "parties.view",
  partiesEdit: "parties.edit",
  // Credit
  creditSellOnCredit: "credit.sell_on_credit",
  creditCollect: "credit.collect",
  creditAdjustLimit: "credit.adjust_limit",
  // Expenses
  expensesView: "expenses.view",
  expensesCreate: "expenses.create",
  // Reports
  reportsViewSales: "reports.view_sales",
  reportsViewProfit: "reports.view_profit",
  reportsExport: "reports.export",
  // ETA
  etaView: "eta.view",
  etaSubmit: "eta.submit",
} as const;

export type Permission = (typeof PERMISSIONS)[keyof typeof PERMISSIONS];

export const ALL_PERMISSIONS: ReadonlySet<Permission> = new Set<Permission>(
  Object.values(PERMISSIONS)
);

export function isValidPermission(value: string): value is Permission {
  return ALL_PERMISSIONS.has(value as Permission);
}

export const SYSTEM_ROLE_IDS = [
  "owner",
  "manager",
  "cashier",
  "storekeeper",
  "accountant",
] as const;

export type SystemRoleId = (typeof SYSTEM_ROLE_IDS)[number];

export const SYSTEM_ROLE_ID_SET: ReadonlySet<string> = new Set<string>(
  SYSTEM_ROLE_IDS
);

export interface SystemRoleDefinition {
  id: SystemRoleId;
  name: string;
  nameEn: string;
  isSystem: true;
  permissions: readonly Permission[];
  /** Maximum invoice discount in basis points (`0..10000`, 1000 = 10%). */
  maxDiscountBp: number;
}

export const SYSTEM_ROLES: readonly SystemRoleDefinition[] = [
  {
    id: "owner",
    name: "المالك",
    nameEn: "Owner",
    isSystem: true,
    // Owner implicitly has every permission for enabled modules (core-schema §2.4).
    permissions: [],
    maxDiscountBp: 10000,
  },
  {
    id: "manager",
    name: "مدير",
    nameEn: "Manager",
    isSystem: true,
    maxDiscountBp: 10000,
    permissions: [
      PERMISSIONS.adminMembers,
      PERMISSIONS.adminDevices,
      PERMISSIONS.productsView,
      PERMISSIONS.productsEdit,
      PERMISSIONS.productsPriceChange,
      PERMISSIONS.inventoryView,
      PERMISSIONS.inventoryAdjust,
      PERMISSIONS.inventoryTransfer,
      PERMISSIONS.inventoryCount,
      PERMISSIONS.receivingView,
      PERMISSIONS.receivingCreate,
      PERMISSIONS.receivingVoid,
      PERMISSIONS.posSell,
      PERMISSIONS.posDiscount,
      PERMISSIONS.posPriceOverride,
      PERMISSIONS.posRefund,
      PERMISSIONS.posCancel,
      PERMISSIONS.shiftsOpenClose,
      PERMISSIONS.shiftsCashIn,
      PERMISSIONS.shiftsCashOut,
      PERMISSIONS.partiesView,
      PERMISSIONS.partiesEdit,
      PERMISSIONS.creditSellOnCredit,
      PERMISSIONS.creditCollect,
      PERMISSIONS.expensesView,
      PERMISSIONS.expensesCreate,
      PERMISSIONS.reportsViewSales,
      PERMISSIONS.reportsViewProfit,
      PERMISSIONS.etaView,
      PERMISSIONS.etaSubmit,
    ],
  },
  {
    id: "cashier",
    name: "كاشير",
    nameEn: "Cashier",
    isSystem: true,
    maxDiscountBp: 0,
    permissions: [
      PERMISSIONS.productsView,
      PERMISSIONS.inventoryView,
      PERMISSIONS.posSell,
      PERMISSIONS.shiftsOpenClose,
      PERMISSIONS.shiftsCashIn,
      PERMISSIONS.partiesView,
    ],
  },
  {
    id: "storekeeper",
    name: "أمين مخزن",
    nameEn: "Storekeeper",
    isSystem: true,
    maxDiscountBp: 0,
    permissions: [
      PERMISSIONS.productsView,
      PERMISSIONS.productsEdit,
      PERMISSIONS.inventoryView,
      PERMISSIONS.inventoryAdjust,
      PERMISSIONS.inventoryTransfer,
      PERMISSIONS.inventoryCount,
      PERMISSIONS.receivingView,
      PERMISSIONS.receivingCreate,
      PERMISSIONS.partiesView,
    ],
  },
  {
    id: "accountant",
    name: "محاسب",
    nameEn: "Accountant",
    isSystem: true,
    maxDiscountBp: 0,
    permissions: [
      PERMISSIONS.productsView,
      PERMISSIONS.inventoryView,
      PERMISSIONS.receivingView,
      PERMISSIONS.partiesView,
      PERMISSIONS.partiesEdit,
      PERMISSIONS.creditCollect,
      PERMISSIONS.expensesView,
      PERMISSIONS.expensesCreate,
      PERMISSIONS.reportsViewSales,
      PERMISSIONS.reportsViewProfit,
      PERMISSIONS.reportsExport,
      PERMISSIONS.etaView,
    ],
  },
];

const PREFIX_TO_MODULE: Readonly<Record<string, ModuleId>> = {
  admin: "core",
  products: "products",
  inventory: "inventory",
  receiving: "receiving",
  pos: "pos",
  shifts: "cash_shifts",
  parties: "parties",
  credit: "credit",
  expenses: "expenses",
  reports: "reports",
  eta: "eta",
};

export function moduleForPermission(permission: string): ModuleId | null {
  const prefix = permission.split(".")[0] ?? "";
  return PREFIX_TO_MODULE[prefix] ?? null;
}

/**
 * Evaluates whether a member has [permission] given their role and the company's
 * enabled modules. Any permission belonging to a disabled module is ignored
 * automatically (core-schema §2.4).
 */
export function hasPermission(options: {
  roleId: string;
  rolePermissions: readonly string[];
  enabledModules: readonly string[];
  permission: Permission;
}): boolean {
  const requiredModule = moduleForPermission(options.permission);
  if (requiredModule === null) return false;
  if (!options.enabledModules.includes(requiredModule)) {
    return false;
  }
  if (options.roleId === "owner") {
    return true;
  }
  return options.rolePermissions.includes(options.permission);
}
