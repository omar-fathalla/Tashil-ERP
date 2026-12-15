import { describe, expect, it } from "vitest";
import {
  authorizeInventoryDocumentActor,
  isInventoryDocumentCollection,
  validateInventoryDocumentPayload,
} from "../../src/core/inventory";
import { nextUlid } from "../../src/core/ulid";

describe("Inventory document validation & actor auth (Step 09, TAS2-15)", () => {
  const branchId = nextUlid();
  const actorId = nextUlid();
  const productA = nextUlid();
  const productB = nextUlid();
  const categoryId = nextUlid();

  it("identifies inventory document collections accurately", () => {
    expect(isInventoryDocumentCollection("openingBalances")).toBe(true);
    expect(isInventoryDocumentCollection("stockCounts")).toBe(true);
    expect(isInventoryDocumentCollection("stockWaste")).toBe(true);
    expect(isInventoryDocumentCollection("sales")).toBe(false);
    expect(isInventoryDocumentCollection("customers")).toBe(false);
  });

  it("validates openingBalances payloads", () => {
    expect(
      validateInventoryDocumentPayload("openingBalances", {
        branchId,
        createdBy: actorId,
        notes: "رصيد أول المدة",
        lines: [
          {
            lineNo: 1,
            productId: productA,
            productName: "شاي 250 جم",
            quantityMilli: 10000,
            unitCost: 4500,
          },
        ],
      })
    ).toEqual({ ok: true, createdBy: actorId });

    // Missing or malformed createdBy -> forbidden.
    expect(
      validateInventoryDocumentPayload("openingBalances", {
        branchId,
        lines: [{ lineNo: 1, productId: productA, quantityMilli: 1000, unitCost: 100 }],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });

    // Duplicate lineNo -> invalid.
    expect(
      validateInventoryDocumentPayload("openingBalances", {
        branchId,
        createdBy: actorId,
        lines: [
          { lineNo: 1, productId: productA, quantityMilli: 1000, unitCost: 100 },
          { lineNo: 1, productId: productB, quantityMilli: 2000, unitCost: 100 },
        ],
      })
    ).toEqual({ ok: false, reason: "invalid_opening_balance_payload" });

    // Non-positive quantity -> invalid.
    expect(
      validateInventoryDocumentPayload("openingBalances", {
        branchId,
        createdBy: actorId,
        lines: [{ lineNo: 1, productId: productA, quantityMilli: 0, unitCost: 100 }],
      })
    ).toEqual({ ok: false, reason: "invalid_opening_balance_payload" });
  });

  it("validates stockCounts payloads including exact diffMilli arithmetic", () => {
    expect(
      validateInventoryDocumentPayload("stockCounts", {
        branchId,
        createdBy: actorId,
        categoryId,
        lines: [
          {
            lineNo: 1,
            productId: productA,
            expectedMilli: 5000,
            countedMilli: 7000,
            diffMilli: 2000,
            unitCost: 1200,
          },
          {
            lineNo: 2,
            productId: productB,
            expectedMilli: 3000,
            countedMilli: 3000,
            diffMilli: 0,
            unitCost: 800,
          },
        ],
      })
    ).toEqual({ ok: true, createdBy: actorId });

    // Tampered diffMilli != countedMilli - expectedMilli -> rejected.
    expect(
      validateInventoryDocumentPayload("stockCounts", {
        branchId,
        createdBy: actorId,
        lines: [
          {
            lineNo: 1,
            productId: productA,
            expectedMilli: 5000,
            countedMilli: 4000,
            diffMilli: 1000, // wrong sign!
            unitCost: 1200,
          },
        ],
      })
    ).toEqual({ ok: false, reason: "invalid_stock_count_diff" });

    // Empty lines -> rejected.
    expect(
      validateInventoryDocumentPayload("stockCounts", {
        branchId,
        createdBy: actorId,
        lines: [],
      })
    ).toEqual({ ok: false, reason: "invalid_stock_count_payload" });
  });

  it("validates stockWaste payloads and reason enum", () => {
    expect(
      validateInventoryDocumentPayload("stockWaste", {
        branchId,
        createdBy: actorId,
        reason: "expired",
        notes: "منتهي الصلاحية",
        lines: [
          {
            lineNo: 1,
            productId: productA,
            quantityMilli: 2000,
            unitCost: 1500,
            reason: "expired",
          },
        ],
      })
    ).toEqual({ ok: true, createdBy: actorId });

    expect(
      validateInventoryDocumentPayload("stockWaste", {
        branchId,
        createdBy: actorId,
        reason: "unknown_reason",
        lines: [{ lineNo: 1, productId: productA, quantityMilli: 1000, unitCost: 100 }],
      })
    ).toEqual({ ok: false, reason: "invalid_stock_waste_payload" });
  });

  it("authorizes inventory document actors via inventory.adjust / inventory.count", () => {
    // Owner allowed for all inventory docs.
    expect(
      authorizeInventoryDocumentActor({
        collection: "openingBalances",
        memberExists: true,
        memberData: { status: "active", deletedAt: null, roleId: "owner" },
        roleExists: false,
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: true, roleId: "owner" });

    // Storekeeper with inventory.count allowed for stockCounts.
    expect(
      authorizeInventoryDocumentActor({
        collection: "stockCounts",
        memberExists: true,
        memberData: { status: "active", deletedAt: null, roleId: "storekeeper" },
        roleExists: true,
        roleData: { permissions: ["inventory.view", "inventory.count"], deletedAt: null },
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: true, roleId: "storekeeper" });

    // Storekeeper with ONLY inventory.count rejected for stockWaste (needs inventory.adjust).
    expect(
      authorizeInventoryDocumentActor({
        collection: "stockWaste",
        memberExists: true,
        memberData: { status: "active", deletedAt: null, roleId: "storekeeper" },
        roleExists: true,
        roleData: { permissions: ["inventory.view", "inventory.count"], deletedAt: null },
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });

    // Cashier without inventory permissions rejected.
    expect(
      authorizeInventoryDocumentActor({
        collection: "stockCounts",
        memberExists: true,
        memberData: { status: "active", deletedAt: null, roleId: "cashier" },
        roleExists: true,
        roleData: { permissions: ["pos.sell"], deletedAt: null },
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });

    // Missing member, inactive member, empty role, missing role, disabled module -> rejected.
    expect(
      authorizeInventoryDocumentActor({
        collection: "openingBalances",
        memberExists: false,
        roleExists: false,
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });

    expect(
      authorizeInventoryDocumentActor({
        collection: "openingBalances",
        memberExists: true,
        memberData: { status: "suspended", deletedAt: null, roleId: "owner" },
        roleExists: false,
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });

    expect(
      authorizeInventoryDocumentActor({
        collection: "openingBalances",
        memberExists: true,
        memberData: { status: "active", deletedAt: null, roleId: "" },
        roleExists: false,
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });

    expect(
      authorizeInventoryDocumentActor({
        collection: "stockCounts",
        memberExists: true,
        memberData: { status: "active", deletedAt: null, roleId: "missing" },
        roleExists: false,
        enabledModules: ["core", "products", "inventory"],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });

    expect(
      authorizeInventoryDocumentActor({
        collection: "stockCounts",
        memberExists: true,
        memberData: { status: "active", deletedAt: null, roleId: "owner" },
        roleExists: false,
        enabledModules: ["core"],
      })
    ).toEqual({ ok: false, reason: "inventory_document_forbidden" });
  });
});
