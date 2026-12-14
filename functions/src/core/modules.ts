/**
 * Canonical module IDs and dependency graph (core-schema §1.1 & §2.1).
 */
export const ALL_MODULE_IDS = [
  "core",
  "products",
  "inventory",
  "receiving",
  "pos",
  "reports",
  "parties",
  "sync_admin",
  "cash_shifts",
  "credit",
  "expenses",
  "eta",
] as const;

export type ModuleId = (typeof ALL_MODULE_IDS)[number];

export const ALL_MODULE_SET: ReadonlySet<string> = new Set(ALL_MODULE_IDS);

export const ALWAYS_ENABLED_MODULES: readonly ModuleId[] = [
  "core",
  "sync_admin",
];

export const DEFAULT_STARTER_MODULES: readonly ModuleId[] = [
  "core",
  "sync_admin",
  "products",
  "inventory",
  "cash_shifts",
  "pos",
];

export const MODULE_DEPENDENCIES: Readonly<Record<ModuleId, readonly ModuleId[]>> = {
  core: [],
  sync_admin: [],
  products: [],
  parties: [],
  cash_shifts: [],
  expenses: [],
  reports: [],
  inventory: ["products"],
  pos: ["products", "inventory", "cash_shifts"],
  receiving: ["products", "inventory", "parties"],
  credit: ["parties"],
  eta: ["pos"],
};

export interface ModuleValidationResult {
  valid: boolean;
  modules: ModuleId[];
  unknownModules: string[];
  missingDependencies: Array<{ module: ModuleId; requires: ModuleId }>;
}

/**
 * Validates a company's module set against core-schema §2.1:
 * - Rejects unknown module IDs.
 * - Ensures `core` and `sync_admin` are present.
 * - Verifies every enabled module's required dependencies are also enabled.
 */
export function validateModules(
  requested: readonly string[],
  options?: { autoIncludeCore?: boolean }
): ModuleValidationResult {
  const unknownModules: string[] = [];
  const enabledSet = new Set<ModuleId>();

  if (options?.autoIncludeCore) {
    for (const m of ALWAYS_ENABLED_MODULES) {
      enabledSet.add(m);
    }
  }

  for (const raw of requested) {
    if (!ALL_MODULE_SET.has(raw)) {
      unknownModules.push(raw);
    } else {
      enabledSet.add(raw as ModuleId);
    }
  }

  const missingDependencies: Array<{ module: ModuleId; requires: ModuleId }> = [];

  for (const requiredCore of ALWAYS_ENABLED_MODULES) {
    if (!enabledSet.has(requiredCore)) {
      missingDependencies.push({ module: "core", requires: requiredCore });
    }
  }

  for (const mod of enabledSet) {
    for (const dep of MODULE_DEPENDENCIES[mod]) {
      if (!enabledSet.has(dep)) {
        missingDependencies.push({ module: mod, requires: dep });
      }
    }
  }

  const sorted = Array.from(enabledSet).sort();

  return {
    valid: unknownModules.length === 0 && missingDependencies.length === 0,
    modules: sorted,
    unknownModules,
    missingDependencies,
  };
}
