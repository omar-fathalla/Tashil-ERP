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
}

class ModuleValidationResult {
  const ModuleValidationResult({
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
}

abstract final class SystemRoleId {
  static const String owner = 'owner';
  static const String manager = 'manager';
  static const String cashier = 'cashier';
  static const String storekeeper = 'storekeeper';
  static const String accountant = 'accountant';
}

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
