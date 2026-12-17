import { describe, expect, it } from "vitest";
import { PERMISSIONS } from "../../src/core/permissions";
import {
  authorizeStockTransferActor,
  validateStockTransferPayload,
  validateTransferReceiptAgainstSource,
  validateTransferReceiptPayload,
} from "../../src/core/stockTransfers";
import { deriveMovementsForDocument } from "../../src/projector/registry";

const BRANCH_A = "01J0000000BRANCHA000000001";
const BRANCH_B = "01J0000000BRANCHB000000002";
const DEVICE_A = "01J0000000DEV1CEA000000001";
const DEVICE_B = "01J0000000DEV1CEB000000002";
const MEMBER_ID = "01J0000000MEMBER0000000001";
const PROD_1 = "01J0000000PR0DCT0000000001";
const PROD_2 = "01J0000000PR0DCT0000000002";
const TRANSFER_ID = "01J0000000TRNSFR0000000001";
const RECEIPT_ID = "01J0000000RCVPTS0000000001";

describe("stockTransfers & transferReceipts validation & projection (TAS2-41)", () => {
  it("validates outbound stockTransfers payloads and rejects same/wrong branch & duplicate lines", () => {
    const valid = validateStockTransferPayload(
      {
        id: TRANSFER_ID,
        transferNo: "TR-D1-000001",
        branchId: BRANCH_A,
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        createdBy: MEMBER_ID,
        lines: [
          {
            lineNo: 1,
            productId: PROD_1,
            productName: "لبن 1 لتر",
            quantityMilli: 10000,
            unitCost: 3500,
          },
        ],
      },
      { deviceBranchId: BRANCH_A }
    );
    expect(valid.ok).toBe(true);

    expect(
      validateStockTransferPayload(
        {
          fromBranchId: BRANCH_A,
          toBranchId: BRANCH_A,
          createdBy: MEMBER_ID,
          lines: [
            {
              lineNo: 1,
              productId: PROD_1,
              productName: "لبن",
              quantityMilli: 5000,
              unitCost: 3500,
            },
          ],
        },
        { deviceBranchId: BRANCH_A }
      )
    ).toEqual({ ok: false, reason: "transfer_same_branch" });

    expect(
      validateStockTransferPayload(
        {
          fromBranchId: BRANCH_A,
          toBranchId: BRANCH_B,
          createdBy: MEMBER_ID,
          lines: [
            {
              lineNo: 1,
              productId: PROD_1,
              productName: "لبن",
              quantityMilli: 5000,
              unitCost: 3500,
            },
          ],
        },
        { deviceBranchId: BRANCH_B }
      )
    ).toEqual({ ok: false, reason: "transfer_source_branch_mismatch" });

    expect(
      validateStockTransferPayload({
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        createdBy: MEMBER_ID,
        lines: [
          {
            lineNo: 1,
            productId: PROD_1,
            productName: "لبن",
            quantityMilli: 5000,
            unitCost: 3500,
          },
          {
            lineNo: 2,
            productId: PROD_1,
            productName: "لبن",
            quantityMilli: 2000,
            unitCost: 3500,
          },
        ],
      })
    ).toEqual({ ok: false, reason: "duplicate_transfer_product" });
  });

  it("validates inbound transferReceipts (full, short, zero-qty) and rejects over-receipt & duplicates", () => {
    const shortReceipt = validateTransferReceiptPayload(
      {
        id: RECEIPT_ID,
        transferId: TRANSFER_ID,
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        createdBy: MEMBER_ID,
        lines: [
          {
            lineNo: 1,
            productId: PROD_1,
            productName: "لبن 1 لتر",
            sentQuantityMilli: 10000,
            quantityMilli: 8000,
            discrepancyMilli: 2000,
            unitCost: 3500,
          },
          {
            lineNo: 2,
            productId: PROD_2,
            productName: "أرز 1 كجم",
            sentQuantityMilli: 5000,
            quantityMilli: 0,
            discrepancyMilli: 5000,
            unitCost: 2900,
          },
        ],
      },
      { deviceBranchId: BRANCH_B }
    );
    expect(shortReceipt.ok).toBe(true);
    if (!shortReceipt.ok) return;

    // Matching source transfer succeeds.
    expect(
      validateTransferReceiptAgainstSource({
        receiptDocId: RECEIPT_ID,
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        lines: shortReceipt.lines,
        transferExists: true,
        transferData: {
          fromBranchId: BRANCH_A,
          toBranchId: BRANCH_B,
          lines: [
            { productId: PROD_1, quantityMilli: 10000 },
            { productId: PROD_2, quantityMilli: 5000 },
          ],
        },
        receiptLockExists: false,
        receiptLockData: undefined,
      })
    ).toEqual({ ok: true });

    // Second distinct receipt ID for same transfer fails with lock conflict.
    expect(
      validateTransferReceiptAgainstSource({
        receiptDocId: "01J0000000RCVPTS0000000002",
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        lines: shortReceipt.lines,
        transferExists: true,
        transferData: {
          fromBranchId: BRANCH_A,
          toBranchId: BRANCH_B,
          lines: [
            { productId: PROD_1, quantityMilli: 10000 },
            { productId: PROD_2, quantityMilli: 5000 },
          ],
        },
        receiptLockExists: true,
        receiptLockData: { receiptId: RECEIPT_ID },
      })
    ).toEqual({ ok: false, reason: "transfer_already_received" });

    // Over-receipt fails.
    expect(
      validateTransferReceiptPayload(
        {
          transferId: TRANSFER_ID,
          fromBranchId: BRANCH_A,
          toBranchId: BRANCH_B,
          createdBy: MEMBER_ID,
          lines: [
            {
              lineNo: 1,
              productId: PROD_1,
              productName: "لبن",
              sentQuantityMilli: 5000,
              quantityMilli: 6000,
              unitCost: 3500,
            },
          ],
        },
        { deviceBranchId: BRANCH_B }
      )
    ).toEqual({ ok: false, reason: "received_exceeds_sent" });
  });

  it("enforces inventory.transfer permission & branch scoping on actor authorization", () => {
    expect(
      authorizeStockTransferActor({
        actor: {
          memberExists: true,
          memberData: {
            status: "active",
            roleId: "storekeeper",
            branchIds: [BRANCH_A],
          },
          roleExists: true,
          roleData: { permissions: [PERMISSIONS.inventoryTransfer] },
        },
        branchId: BRANCH_A,
        enabledModules: ["core", "inventory"],
      })
    ).toEqual({ ok: true });

    expect(
      authorizeStockTransferActor({
        actor: {
          memberExists: true,
          memberData: {
            status: "active",
            roleId: "cashier",
            branchIds: [BRANCH_A],
          },
          roleExists: true,
          roleData: { permissions: [PERMISSIONS.posSell] },
        },
        branchId: BRANCH_A,
        enabledModules: ["core", "inventory"],
      })
    ).toEqual({ ok: false, reason: "inventory_transfer_forbidden" });

    expect(
      authorizeStockTransferActor({
        actor: {
          memberExists: true,
          memberData: {
            status: "active",
            roleId: "storekeeper",
            branchIds: [BRANCH_B],
          },
          roleExists: true,
          roleData: { permissions: [PERMISSIONS.inventoryTransfer] },
        },
        branchId: BRANCH_A,
        enabledModules: ["core", "inventory"],
      })
    ).toEqual({ ok: false, reason: "actor_branch_forbidden" });
  });

  it("projects TRANSFER_OUT on fromBranchId and TRANSFER_IN on toBranchId (skipping 0-qty shortage lines)", () => {
    const outMovements = deriveMovementsForDocument({
      companyId: "01J0000000C0MPANY000000001",
      collection: "stockTransfers",
      docId: TRANSFER_ID,
      deviceId: DEVICE_A,
      deviceSeq: 1,
      occurredAtMs: 1765800000000,
      businessDay: "20261215",
      data: {
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        createdBy: MEMBER_ID,
        lines: [
          { lineNo: 1, productId: PROD_1, quantityMilli: 10000, unitCost: 3500 },
          { lineNo: 2, productId: PROD_2, quantityMilli: 5000, unitCost: 2900 },
        ],
      },
    });
    expect(outMovements).toHaveLength(2);
    expect(outMovements[0]?.branchId).toBe(BRANCH_A);
    expect(outMovements[0]?.sourceType).toBe("TRANSFER_OUT");
    expect(outMovements[0]?.quantityMilli).toBe(-10000);

    const inMovements = deriveMovementsForDocument({
      companyId: "01J0000000C0MPANY000000001",
      collection: "transferReceipts",
      docId: RECEIPT_ID,
      deviceId: DEVICE_B,
      deviceSeq: 1,
      occurredAtMs: 1765800050000,
      businessDay: "20261215",
      data: {
        transferId: TRANSFER_ID,
        fromBranchId: BRANCH_A,
        toBranchId: BRANCH_B,
        createdBy: MEMBER_ID,
        lines: [
          {
            lineNo: 1,
            productId: PROD_1,
            sentQuantityMilli: 10000,
            quantityMilli: 8000,
            unitCost: 3500,
          },
          {
            lineNo: 2,
            productId: PROD_2,
            sentQuantityMilli: 5000,
            quantityMilli: 0,
            unitCost: 2900,
          },
        ],
      },
    });
    expect(inMovements).toHaveLength(1);
    expect(inMovements[0]?.branchId).toBe(BRANCH_B);
    expect(inMovements[0]?.sourceType).toBe("TRANSFER_IN");
    expect(inMovements[0]?.quantityMilli).toBe(8000);
  });
});
