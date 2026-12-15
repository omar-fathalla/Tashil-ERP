/// Canonical module IDs, dependency validation, permissions, and system roles.
///
/// Mirrors `functions/src/core/modules.ts` and `functions/src/core/permissions.ts`
/// 1-to-1 per core-schema §1.1, §2.1, §2.4.
library;

abstract final class AppModule {
  static const String core = 'core';
  static const String products = 'products';
  static const String inventory = 'inventory';
  static const String receiving = 'receiving';
  static const String pos = 'pos';
  static const String reports = 'reports';
  static const String parties = 'parties';
  static const String syncAdmin = 'sync_admin';
  static const String cashShifts = 'cash_shifts';
  static const String credit = 'credit';
  static const String expenses = 'expenses';
  static const String eta = 'eta';

  static const Set<String> all = <String>{
    core,
    products,
    inventory,
    receiving,
    pos,
    reports,
    parties,
    syncAdmin,
    cashShifts,
    credit,
    expenses,
    eta,
  };

  static const Set<String> alwaysEnabled = <String>{core, syncAdmin};

  static const Map<String, List<String>> dependencies = <String, List<String>>{
    core: [],
    syncAdmin: [],
    products: [],
    parties: [],
    cashShifts: [],
    expenses: [],
    reports: [],
    inventory: [products],
    pos: [products, inventory, cashShifts],
    receiving: [products, inventory, parties],
    credit: [parties],
    eta: [pos],
  };

  static String labelAr(String moduleId) => switch (moduleId) {
    core => 'الإدارة والإعدادات',
    syncAdmin => 'المزامنة',
    products => 'الأصناف والأسعار',
    inventory => 'المخزون والجرد',
    receiving => 'الاستلام والمشتريات',
    pos => 'نقطة البيع والخصم',
    cashShifts => 'الورديات والدرج',
    parties => 'العملاء والموردين',
    credit => 'الآجل والتحصيل',
    expenses => 'المصروفات',
    reports => 'التقارير',
    eta => 'الفاتورة الإلكترونية',
    _ => moduleId,
  };
}

class ModuleValidationResult {
  const new({
    required this.valid,
    required this.modules,
    required this.unknownModules,
    required this.missingDependencies,
  });

  final bool valid;
  final List<String> modules;
  final List<String> unknownModules;
  final List<(String module, String requires)> missingDependencies;
}

/// Validates a set of module IDs against core-schema §2.1 dependency rules.
ModuleValidationResult validateModules(
  Iterable<String> requested, {
  bool autoIncludeCore = false,
}) {
  final unknown = <String>[];
  final enabled = <String>{if (autoIncludeCore) ...AppModule.alwaysEnabled};

  for (final raw in requested) {
    if (!AppModule.all.contains(raw)) {
      unknown.add(raw);
    } else {
      enabled.add(raw);
    }
  }

  final missing = <(String, String)>[];
  for (final requiredCore in AppModule.alwaysEnabled) {
    if (!enabled.contains(requiredCore)) {
      missing.add((AppModule.core, requiredCore));
    }
  }
  for (final mod in enabled) {
    for (final dep in AppModule.dependencies[mod] ?? const <String>[]) {
      if (!enabled.contains(dep)) {
        missing.add((mod, dep));
      }
    }
  }

  final sorted = enabled.toList()..sort();
  return ModuleValidationResult(
    valid: unknown.isEmpty && missing.isEmpty,
    modules: sorted,
    unknownModules: unknown,
    missingDependencies: missing,
  );
}

abstract final class AppPermission {
  static const String adminSettings = 'admin.settings';
  static const String adminMembers = 'admin.members';
  static const String adminRoles = 'admin.roles';
  static const String adminBranches = 'admin.branches';
  static const String adminDevices = 'admin.devices';

  static const String productsView = 'products.view';
  static const String productsEdit = 'products.edit';
  static const String productsPriceChange = 'products.price_change';

  static const String inventoryView = 'inventory.view';
  static const String inventoryAdjust = 'inventory.adjust';
  static const String inventoryTransfer = 'inventory.transfer';
  static const String inventoryCount = 'inventory.count';

  static const String receivingView = 'receiving.view';
  static const String receivingCreate = 'receiving.create';
  static const String receivingVoid = 'receiving.void';

  static const String posSell = 'pos.sell';
  static const String posDiscount = 'pos.discount';
  static const String posPriceOverride = 'pos.price_override';
  static const String posRefund = 'pos.refund';
  static const String posCancel = 'pos.cancel';

  static const String shiftsOpenClose = 'shifts.open_close';
  static const String shiftsCashIn = 'shifts.cash_in';
  static const String shiftsCashOut = 'shifts.cash_out';

  static const String partiesView = 'parties.view';
  static const String partiesEdit = 'parties.edit';

  static const String creditSellOnCredit = 'credit.sell_on_credit';
  static const String creditCollect = 'credit.collect';
  static const String creditAdjustLimit = 'credit.adjust_limit';

  static const String expensesView = 'expenses.view';
  static const String expensesCreate = 'expenses.create';

  static const String reportsViewSales = 'reports.view_sales';
  static const String reportsViewProfit = 'reports.view_profit';
  static const String reportsExport = 'reports.export';

  static const String etaView = 'eta.view';
  static const String etaSubmit = 'eta.submit';

  /// Complete set of all 35 canonical permission codes (`core-schema §2.4`).
  static const Set<String> all = <String>{
    adminSettings,
    adminMembers,
    adminRoles,
    adminBranches,
    adminDevices,
    productsView,
    productsEdit,
    productsPriceChange,
    inventoryView,
    inventoryAdjust,
    inventoryTransfer,
    inventoryCount,
    receivingView,
    receivingCreate,
    receivingVoid,
    posSell,
    posDiscount,
    posPriceOverride,
    posRefund,
    posCancel,
    shiftsOpenClose,
    shiftsCashIn,
    shiftsCashOut,
    partiesView,
    partiesEdit,
    creditSellOnCredit,
    creditCollect,
    creditAdjustLimit,
    expensesView,
    expensesCreate,
    reportsViewSales,
    reportsViewProfit,
    reportsExport,
    etaView,
    etaSubmit,
  };
}

abstract final class SystemRoleId {
  static const String owner = 'owner';
  static const String manager = 'manager';
  static const String cashier = 'cashier';
  static const String storekeeper = 'storekeeper';
  static const String accountant = 'accountant';

  static const List<String> all = <String>[
    owner,
    manager,
    cashier,
    storekeeper,
    accountant,
  ];

  static bool isSystemId(String id) => all.contains(id);
}

/// Metadata for a canonical permission used by the Roles & Permissions UI and
/// sensitive-operation audit log (`TAS2-36`).
class PermissionMeta {
  const new({
    required this.code,
    required this.module,
    required this.labelAr,
    required this.descriptionAr,
    this.isSensitive = false,
  });

  final String code;
  final String module;
  final String labelAr;
  final String descriptionAr;

  /// Whether executing this operation should always be recorded in the
  /// sensitive-operation audit log and eligible for Manager PIN Override.
  final bool isSensitive;
}

/// Complete ordered catalog of all 35 canonical permissions grouped by module.
const List<PermissionMeta> kPermissionCatalog = <PermissionMeta>[
  // POS
  PermissionMeta(
    code: AppPermission.posSell,
    module: AppModule.pos,
    labelAr: 'البيع وإصدار الفواتير',
    descriptionAr: 'إنشاء فواتير البيع وطباعة الإيصال',
  ),
  PermissionMeta(
    code: AppPermission.posDiscount,
    module: AppModule.pos,
    labelAr: 'عمل خصم على الفاتورة',
    descriptionAr: 'تطبيق خصم حتى الحد الأقصى المسموح للدور',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.posPriceOverride,
    module: AppModule.pos,
    labelAr: 'تعديل السعر وقت البيع',
    descriptionAr: 'تغيير سعر صنف داخل فاتورة البيع',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.posCancel,
    module: AppModule.pos,
    labelAr: 'إلغاء فاتورة',
    descriptionAr: 'إلغاء فاتورة مكتملة وإرجاع الكميات للمخزون',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.posRefund,
    module: AppModule.pos,
    labelAr: 'مرتجع مبيعات',
    descriptionAr: 'تسجيل مرتجع كلي أو جزئي لفاتورة سابقة',
    isSensitive: true,
  ),

  // Products
  PermissionMeta(
    code: AppPermission.productsView,
    module: AppModule.products,
    labelAr: 'عرض الأصناف',
    descriptionAr: 'البحث واستعراض بطاقات الأصناف والباركود',
  ),
  PermissionMeta(
    code: AppPermission.productsEdit,
    module: AppModule.products,
    labelAr: 'إضافة وتعديل الأصناف',
    descriptionAr: 'إنشاء وتعديل بيانات الأصناف والوحدات',
  ),
  PermissionMeta(
    code: AppPermission.productsPriceChange,
    module: AppModule.products,
    labelAr: 'تعديل أسعار الأصناف',
    descriptionAr: 'تغيير سعر البيع الأساسي أو سعر الفرع',
    isSensitive: true,
  ),

  // Inventory
  PermissionMeta(
    code: AppPermission.inventoryView,
    module: AppModule.inventory,
    labelAr: 'عرض أرصدة المخزون',
    descriptionAr: 'متابعة الكميات المتاحة وسجل حركات الصنف',
  ),
  PermissionMeta(
    code: AppPermission.inventoryAdjust,
    module: AppModule.inventory,
    labelAr: 'تسوية المخزون والتالف',
    descriptionAr: 'تسجيل تسويات يدوية وفروق تالف وهالك',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.inventoryCount,
    module: AppModule.inventory,
    labelAr: 'الجرد الفعلي',
    descriptionAr: 'فتح وترحيل جلسات الجرد وتسجيل الفروق',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.inventoryTransfer,
    module: AppModule.inventory,
    labelAr: 'التحويل بين الفروع',
    descriptionAr: 'إرسال واستلام تحويلات البضاعة بين الفروع',
    isSensitive: true,
  ),

  // Receiving
  PermissionMeta(
    code: AppPermission.receivingView,
    module: AppModule.receiving,
    labelAr: 'عرض أذون الاستلام',
    descriptionAr: 'استعراض فواتير المشتريات والاستلام السابقة',
  ),
  PermissionMeta(
    code: AppPermission.receivingCreate,
    module: AppModule.receiving,
    labelAr: 'تسجيل استلام بضاعة',
    descriptionAr: 'استلام بضاعة من المورد وتحديث متوسط التكلفة',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.receivingVoid,
    module: AppModule.receiving,
    labelAr: 'إلغاء إذن استلام',
    descriptionAr: 'إلغاء إذن استلام مرحّل وعكس حركاته',
    isSensitive: true,
  ),

  // Cash Shifts
  PermissionMeta(
    code: AppPermission.shiftsOpenClose,
    module: AppModule.cashShifts,
    labelAr: 'فتح وقفل الوردية',
    descriptionAr: 'بدء الوردية وتسليم الدرج عند الإغلاق',
  ),
  PermissionMeta(
    code: AppPermission.shiftsCashIn,
    module: AppModule.cashShifts,
    labelAr: 'إيداع نقدي بالدرج',
    descriptionAr: 'تسجيل فكّة أو إيداع نقدي داخل الدرج',
  ),
  PermissionMeta(
    code: AppPermission.shiftsCashOut,
    module: AppModule.cashShifts,
    labelAr: 'سحب نقدي من الدرج',
    descriptionAr: 'تسجيل توريد للخزنة أو سحب نقدي من الدرج',
    isSensitive: true,
  ),

  // Parties & Credit
  PermissionMeta(
    code: AppPermission.partiesView,
    module: AppModule.parties,
    labelAr: 'عرض العملاء والموردين',
    descriptionAr: 'البحث واستعراض ملفات العملاء والموردين',
  ),
  PermissionMeta(
    code: AppPermission.partiesEdit,
    module: AppModule.parties,
    labelAr: 'إضافة وتعديل العملاء والموردين',
    descriptionAr: 'تعديل بيانات العملاء والموردين',
  ),
  PermissionMeta(
    code: AppPermission.creditSellOnCredit,
    module: AppModule.credit,
    labelAr: 'البيع الآجل',
    descriptionAr: 'إصدار فواتير على الحساب ضمن حد الائتمان',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.creditCollect,
    module: AppModule.credit,
    labelAr: 'تحصيل وسداد الآجل',
    descriptionAr: 'تسجيل سندات القبض والصرف للعملاء والموردين',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.creditAdjustLimit,
    module: AppModule.credit,
    labelAr: 'تعديل حد الآجل',
    descriptionAr: 'رفع أو خفض الحد الائتماني للعملاء',
    isSensitive: true,
  ),

  // Expenses
  PermissionMeta(
    code: AppPermission.expensesView,
    module: AppModule.expenses,
    labelAr: 'عرض المصروفات',
    descriptionAr: 'استعراض سجل مصروفات الفرع',
  ),
  PermissionMeta(
    code: AppPermission.expensesCreate,
    module: AppModule.expenses,
    labelAr: 'تسجيل مصروف',
    descriptionAr: 'إضافة مصروف جديد من الدرج أو الخزنة',
    isSensitive: true,
  ),

  // Reports
  PermissionMeta(
    code: AppPermission.reportsViewSales,
    module: AppModule.reports,
    labelAr: 'تقارير المبيعات',
    descriptionAr: 'عرض ملخصات المبيعات اليومية وحركة الكاشير',
  ),
  PermissionMeta(
    code: AppPermission.reportsViewProfit,
    module: AppModule.reports,
    labelAr: 'تقارير الأرباح والتكلفة',
    descriptionAr: 'الاطلاع على هوامش الربح وتكلفة البضاعة',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.reportsExport,
    module: AppModule.reports,
    labelAr: 'تصدير التقارير',
    descriptionAr: 'تصدير تقارير المبيعات والمخزون',
    isSensitive: true,
  ),

  // Admin / Settings
  PermissionMeta(
    code: AppPermission.adminSettings,
    module: AppModule.core,
    labelAr: 'إعدادات الشركة والضريبة',
    descriptionAr: 'تعديل بيانات المحل ونسبة الضريبة وإعدادات الإيصال',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.adminMembers,
    module: AppModule.core,
    labelAr: 'إدارة الموظفين والـ PIN',
    descriptionAr: 'إضافة وتعطيل الموظفين وتعيين رموز PIN',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.adminRoles,
    module: AppModule.core,
    labelAr: 'إدارة الأدوار والصلاحيات',
    descriptionAr: 'تعديل صلاحيات الأدوار وحدود الخصم',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.adminBranches,
    module: AppModule.core,
    labelAr: 'إدارة الفروع والمخازن',
    descriptionAr: 'إضافة وتعديل الفروع والمخازن',
    isSensitive: true,
  ),
  PermissionMeta(
    code: AppPermission.adminDevices,
    module: AppModule.core,
    labelAr: 'إدارة أجهزة نقطة البيع',
    descriptionAr: 'تفعيل وفصل وإلغاء ربط أجهزة SUNMI',
    isSensitive: true,
  ),

  // ETA
  PermissionMeta(
    code: AppPermission.etaView,
    module: AppModule.eta,
    labelAr: 'عرض الفاتورة الإلكترونية',
    descriptionAr: 'متابعة حالة إيصالات مصلحة الضرائب',
  ),
  PermissionMeta(
    code: AppPermission.etaSubmit,
    module: AppModule.eta,
    labelAr: 'إرسال الفاتورة الإلكترونية',
    descriptionAr: 'رفع الإيصالات لمصلحة الضرائب المصرية',
    isSensitive: true,
  ),
];

/// Lookup metadata for [permission] or `null` if unknown.
PermissionMeta? permissionMetaFor(String permission) {
  for (final meta in kPermissionCatalog) {
    if (meta.code == permission) return meta;
  }
  return null;
}

/// Default built-in role definition mirroring `SYSTEM_ROLES` in
/// `functions/src/core/permissions.ts` 1-to-1 (`core-schema §2.4`).
class SystemRoleTemplate {
  const new({
    required this.id,
    required this.name,
    required this.nameEn,
    required this.permissions,
    required this.maxDiscountBp,
  });

  final String id;
  final String name;
  final String nameEn;
  final List<String> permissions;

  /// Maximum allowed invoice discount in basis points (`0..10000`, 1000 = 10%).
  final int maxDiscountBp;
}

/// Canonical 5 system roles (`owner`, `manager`, `cashier`, `storekeeper`,
/// `accountant`) — exact parity with `functions/src/core/permissions.ts`.
const List<SystemRoleTemplate> kSystemRoles = <SystemRoleTemplate>[
  SystemRoleTemplate(
    id: SystemRoleId.owner,
    name: 'المالك',
    nameEn: 'Owner',
    permissions: <String>[],
    maxDiscountBp: 10000,
  ),
  SystemRoleTemplate(
    id: SystemRoleId.manager,
    name: 'مدير',
    nameEn: 'Manager',
    maxDiscountBp: 10000,
    permissions: <String>[
      AppPermission.adminMembers,
      AppPermission.adminDevices,
      AppPermission.productsView,
      AppPermission.productsEdit,
      AppPermission.productsPriceChange,
      AppPermission.inventoryView,
      AppPermission.inventoryAdjust,
      AppPermission.inventoryTransfer,
      AppPermission.inventoryCount,
      AppPermission.receivingView,
      AppPermission.receivingCreate,
      AppPermission.receivingVoid,
      AppPermission.posSell,
      AppPermission.posDiscount,
      AppPermission.posPriceOverride,
      AppPermission.posRefund,
      AppPermission.posCancel,
      AppPermission.shiftsOpenClose,
      AppPermission.shiftsCashIn,
      AppPermission.shiftsCashOut,
      AppPermission.partiesView,
      AppPermission.partiesEdit,
      AppPermission.creditSellOnCredit,
      AppPermission.creditCollect,
      AppPermission.expensesView,
      AppPermission.expensesCreate,
      AppPermission.reportsViewSales,
      AppPermission.reportsViewProfit,
      AppPermission.etaView,
      AppPermission.etaSubmit,
    ],
  ),
  SystemRoleTemplate(
    id: SystemRoleId.cashier,
    name: 'كاشير',
    nameEn: 'Cashier',
    maxDiscountBp: 0,
    permissions: <String>[
      AppPermission.productsView,
      AppPermission.inventoryView,
      AppPermission.posSell,
      AppPermission.shiftsOpenClose,
      AppPermission.shiftsCashIn,
      AppPermission.partiesView,
    ],
  ),
  SystemRoleTemplate(
    id: SystemRoleId.storekeeper,
    name: 'أمين مخزن',
    nameEn: 'Storekeeper',
    maxDiscountBp: 0,
    permissions: <String>[
      AppPermission.productsView,
      AppPermission.productsEdit,
      AppPermission.inventoryView,
      AppPermission.inventoryAdjust,
      AppPermission.inventoryTransfer,
      AppPermission.inventoryCount,
      AppPermission.receivingView,
      AppPermission.receivingCreate,
      AppPermission.partiesView,
    ],
  ),
  SystemRoleTemplate(
    id: SystemRoleId.accountant,
    name: 'محاسب',
    nameEn: 'Accountant',
    maxDiscountBp: 0,
    permissions: <String>[
      AppPermission.productsView,
      AppPermission.inventoryView,
      AppPermission.receivingView,
      AppPermission.partiesView,
      AppPermission.partiesEdit,
      AppPermission.creditCollect,
      AppPermission.expensesView,
      AppPermission.expensesCreate,
      AppPermission.reportsViewSales,
      AppPermission.reportsViewProfit,
      AppPermission.reportsExport,
      AppPermission.etaView,
    ],
  ),
];

const Map<String, String> _prefixToModule = <String, String>{
  'admin': AppModule.core,
  'products': AppModule.products,
  'inventory': AppModule.inventory,
  'receiving': AppModule.receiving,
  'pos': AppModule.pos,
  'shifts': AppModule.cashShifts,
  'parties': AppModule.parties,
  'credit': AppModule.credit,
  'expenses': AppModule.expenses,
  'reports': AppModule.reports,
  'eta': AppModule.eta,
};

String? moduleForPermission(String permission) {
  final prefix = permission.split('.').first;
  return _prefixToModule[prefix];
}

/// Evaluates whether a member has [permission] given their role and the
/// company's [enabledModules]. Permissions for disabled modules are ignored.
bool hasPermission({
  required String roleId,
  required Iterable<String> rolePermissions,
  required Iterable<String> enabledModules,
  required String permission,
}) {
  final requiredModule = moduleForPermission(permission);
  if (requiredModule == null) return false;
  if (!enabledModules.contains(requiredModule)) return false;
  if (roleId == SystemRoleId.owner) return true;
  return rolePermissions.contains(permission);
}

/// Evaluates whether a member may apply a discount of [requestedDiscountBp]
/// basis points (`0..10000`, 1000 = 10%) without Manager PIN Override.
///
/// - Zero discount (`<= 0`) requires no discount permission.
/// - Negative or disabled-module requests follow `core-schema §2.4`.
/// - `owner` may apply any valid discount when `pos` module is enabled.
/// - Other roles require `pos.discount` AND
///   `requestedDiscountBp <= maxDiscountBp`.
bool hasDiscountPermission({
  required String roleId,
  required Iterable<String> rolePermissions,
  required int maxDiscountBp,
  required Iterable<String> enabledModules,
  required int requestedDiscountBp,
}) {
  if (requestedDiscountBp <= 0) return true;
  if (!hasPermission(
    roleId: roleId,
    rolePermissions: rolePermissions,
    enabledModules: enabledModules,
    permission: AppPermission.posDiscount,
  )) {
    return false;
  }
  if (roleId == SystemRoleId.owner) return true;
  return requestedDiscountBp <= maxDiscountBp;
}

/// Computes the exact integer ceiling discount rate in basis points
/// (`0..10000`) from [discountPiastres] over [subTotalPiastres] using `BigInt`
/// arithmetic (zero `double`).
///
/// Ceiling ensures a non-zero discount never rounds down to `0 bp` and an
/// over-limit discount can never sneak past a role's `maxDiscountBp` cap.
int computeDiscountBp({
  required int subTotalPiastres,
  required int discountPiastres,
}) {
  if (discountPiastres <= 0) return 0;
  if (subTotalPiastres <= 0) return 10000;
  if (discountPiastres >= subTotalPiastres) return 10000;
  final numerator = BigInt.from(discountPiastres) * BigInt.from(10000);
  final denominator = BigInt.from(subTotalPiastres);
  final ceilBp = (numerator + denominator - BigInt.one) ~/ denominator;
  return ceilBp.toInt().clamp(0, 10000);
}

/// Formats basis points (`0..10000`) as a concise Western-digit percentage
/// string (e.g. `1000` -> `10%`, `1250` -> `12.5%`, `0` -> `0%`).
String formatDiscountBp(int bp) {
  final clamped = bp.clamp(0, 10000);
  final whole = clamped ~/ 100;
  final rem = clamped % 100;
  if (rem == 0) return '$whole%';
  if (rem % 10 == 0) return '$whole.${rem ~/ 10}%';
  return '$whole.${rem.toString().padLeft(2, '0')}%';
}
