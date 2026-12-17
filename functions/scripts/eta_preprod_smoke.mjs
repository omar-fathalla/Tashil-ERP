#!/usr/bin/env node
/**
 * Live ETA PreProd Sandbox Smoke Script (`TAS2-42`, `docs/eta.md` §5–§6).
 *
 * Usage (never commit credentials — pass via environment or Secret Manager):
 *   ETA_RIN=123456789 \
 *   ETA_ACTIVITY_CODE=4711 \
 *   ETA_BRANCH_CODE=0 \
 *   ETA_POS_SERIAL=V3-SN-001 \
 *   ETA_CLIENT_ID=<client_id> \
 *   ETA_CLIENT_SECRET_REF=projects/tashil-erp-dev/secrets/eta-client-secret/versions/latest \
 *   ETA_PSK_REF=projects/tashil-erp-dev/secrets/eta-pos-psk/versions/latest \
 *   ETA_ITEM_CODE=EG-123456789-001 \
 *   node functions/scripts/eta_preprod_smoke.mjs
 */
import {
  buildEtaReceiptV12,
  formatEtaUtcDateTime,
} from "../lib/core/etaCanonical.js";
import {
  createSecretManagerLoader,
  EtaAuthClient,
} from "../lib/core/etaAuth.js";
import { EtaReceiptApiClient } from "../lib/core/etaClient.js";

function requireEnv(name) {
  const val = process.env[name]?.trim();
  if (!val) {
    console.error(`Missing required env var: ${name}`);
    process.exit(1);
  }
  return val;
}

async function main() {
  const rin = requireEnv("ETA_RIN");
  const activityCode = requireEnv("ETA_ACTIVITY_CODE");
  const branchCode = process.env.ETA_BRANCH_CODE?.trim() || "0";
  const posSerial = requireEnv("ETA_POS_SERIAL");
  const clientId = requireEnv("ETA_CLIENT_ID");
  const clientSecretRef = requireEnv("ETA_CLIENT_SECRET_REF");
  const presharedKeyRef = requireEnv("ETA_PSK_REF");
  const itemCode = requireEnv("ETA_ITEM_CODE");
  const prevUuidStart = process.env.ETA_PREVIOUS_UUID?.trim() || "";

  const authClient = new EtaAuthClient(createSecretManagerLoader());
  const apiClient = new EtaReceiptApiClient();

  const token = await authClient.getPosAccessToken({
    companyId: "smoke",
    deviceId: "smoke-pos",
    environment: "preprod",
    clientId,
    clientSecretRef,
    posSerial,
    posOsVersion: process.env.ETA_POS_OS?.trim() || "Android 13",
    posModelFramework: process.env.ETA_POS_FRAMEWORK?.trim() || "1",
    presharedKeyRef,
    forceRefresh: true,
  });

  const now = Date.now();
  const suffix = String(now).slice(-6);
  const common = {
    environment: "preprod",
    sellerRin: rin,
    companyTradeName: "Tashil ERP PreProd Test",
    branchCode,
    branchAddress: {
      country: "EG",
      governorate: "Cairo",
      regionCity: "Nasr City",
      street: "Abbas El Akkad",
      buildingNumber: "10",
    },
    deviceSerialNumber: posSerial,
    activityCode,
    items: [
      {
        lineNo: 1,
        productId: "SMOKE-ITEM-1",
        productName: "Smoke Test Item",
        quantityMilli: 1000,
        unitPrice: 11400,
        lineDiscount: 0,
        lineTax: 1400,
        lineTotal: 11400,
        vatRateBp: 1400,
        etaItemType: "EGS",
        etaItemCode: itemCode,
        etaTaxType: "T1",
        etaTaxSubtype: "V009",
        etaUnitCode: "EA",
      },
    ],
    invoiceDiscountPiastres: 0,
    totalPiastres: 11400,
  };

  // 1) Cash sale receipt (`s`, `C`)
  const cashReceipt = buildEtaReceiptV12({
    ...common,
    receiptType: "s",
    receiptNumber: `SMK-CASH-${suffix}`,
    dateTimeIssuedUtc: formatEtaUtcDateTime(now - 60_000),
    previousUuid: prevUuidStart,
    paymentMethod: "C",
  });
  if (!cashReceipt.ok) throw new Error(JSON.stringify(cashReceipt.errors));

  // 2) Card sale receipt (`s`, `V`) chained to cashReceipt.uuid
  const cardReceipt = buildEtaReceiptV12({
    ...common,
    receiptType: "s",
    receiptNumber: `SMK-CARD-${suffix}`,
    dateTimeIssuedUtc: formatEtaUtcDateTime(now - 30_000),
    previousUuid: cashReceipt.uuid,
    paymentMethod: "V",
  });
  if (!cardReceipt.ok) throw new Error(JSON.stringify(cardReceipt.errors));

  // 3) Return receipt (`r`, `C`) referencing cashReceipt.uuid & chained to cardReceipt.uuid
  const returnReceipt = buildEtaReceiptV12({
    ...common,
    receiptType: "r",
    receiptNumber: `SMK-RET-${suffix}`,
    dateTimeIssuedUtc: formatEtaUtcDateTime(now),
    previousUuid: cardReceipt.uuid,
    referenceUuid: cashReceipt.uuid,
    paymentMethod: "C",
  });
  if (!returnReceipt.ok) throw new Error(JSON.stringify(returnReceipt.errors));

  const res = await apiClient.submitPosBatch({
    environment: "preprod",
    accessToken: token,
    receipts: [
      {
        receiptNumber: `SMK-CASH-${suffix}`,
        uuid: cashReceipt.uuid,
        receiptJson: cashReceipt.receiptJson,
      },
      {
        receiptNumber: `SMK-CARD-${suffix}`,
        uuid: cardReceipt.uuid,
        receiptJson: cardReceipt.receiptJson,
      },
      {
        receiptNumber: `SMK-RET-${suffix}`,
        uuid: returnReceipt.uuid,
        receiptJson: returnReceipt.receiptJson,
      },
    ],
  });

  console.log(
    JSON.stringify(
      {
        submissionId: res.submissionId,
        accepted: res.acceptedDocuments.length,
        rejected: res.rejectedDocuments,
        qrUrls: {
          cash: cashReceipt.qrUrl,
          card: cardReceipt.qrUrl,
          return: returnReceipt.qrUrl,
        },
      },
      null,
      2
    )
  );
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
