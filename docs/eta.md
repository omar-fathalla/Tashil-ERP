# ETA e-Receipt Integration Specification (Step 17 · TAS2-49)

> **Status:** Design specification ready for owner checkpoint review before implementing `TAS2-42`.
> **Sources of truth:** [Egyptian Tax Authority e-Receipt SDK v1.2](https://sdk.invoicing.eta.gov.eg/), [`docs/database/tashil-erp.dbml`](database/tashil-erp.dbml), [`firestore.rules`](../firestore.rules), [`docs/decisions.md`](decisions.md).

---

## 1. Legal Scope & Store Owner Obligations

### 1.1 B2C e-Receipt vs. B2B e-Invoice
- **e-Receipt (الإيصال الإلكتروني):** Governs **Business-to-Consumer (B2C)** retail sales issued from POS terminals (grocery, supermarkets, pharmacies, retail shops). This is the primary target of Tashil ERP.
- **e-Invoice (الفاتورة الإلكترونية):** Governs **B2B / B2G** transactions. Out of scope for Step 17 (may be added as a separate future phase if wholesale B2B customers require it).

### 1.2 Who Is Obligated & When
- ETA rolls out mandatory B2C e-Receipt compliance progressively by **ministerial decree stages/sub-phases** (grouped by tax office, sector, and taxpayer list).
- Each store owner verifies obligation status by looking up their **Tax Registration Number (RIN / رقم التسجيل الضريبي)** on the ETA portal annexes.
- Once obligated, **every branch and every active POS terminal** of that taxpayer must issue e-Receipts for consumer sales and returns.

### 1.3 What the Store Owner Must Provide (No USB Token Needed at Checkout)
- **Important distinction:** Unlike B2B e-Invoice (which requires an ITIDA-licensed USB HSM signing token such as Egypt Trust / Misr Trade Services on every submission), **B2C e-Receipt does NOT require a USB signing token on the POS terminal or Cloud Function**.
  - An ITIDA digital token is only needed by the taxpayer/accountant once during initial company onboarding on the ETA portal (if not already registered).
  - At runtime, e-Receipt authenticates each registered POS device via **OAuth 2.0 `client_credentials` + POS device headers (`posserial`, `presharedkey`)** and proves receipt integrity via a deterministic **SHA-256 `uuid` / `previousUUID` hash chain**.
- **Owner onboarding checklist per company:**
  1. Active **Tax Registration Number (RIN)** (`companies.taxRegistrationNo`).
  2. Registered **ETA Activity Code** (4-digit ISIC activity code, e.g. `4711`).
  3. Registered **ETA Branch Code** (`branches.etaBranchId`, e.g. `"0"` for main branch) and structured Egyptian branch address (`governorate`, `regionCity`, `street`, `buildingNumber` — already captured on `/companies`).
  4. **Item codification (EGS or GS1):** Every sold item needs `etaItemType` (`EGS` or `GS1`), `etaItemCode` (e.g. `EG-<RIN>-<internalCode>` approved on ETA portal), `etaTaxType` (default `T1` VAT), `etaTaxSubtype` (e.g. `V009` general goods / `V001` exempt), and unit `etaUnitCode` (e.g. `EA`, `KGM`) — fields already exist in Tashil ERP products & units and are snapshotted onto every `sale` line.
  5. **POS Registration on ETA POS Portal (`pos.eta.gov.eg`):** Register each SUNMI V3 terminal (brand/model + hardware serial number) bound to its branch code to obtain `client_id`, `client_secret`, and `presharedkey`.

---

## 2. Environments, POS Registration & Authentication

### 2.1 Official ETA Endpoints
| Purpose | PreProd (Sandbox) | Production |
|---|---|---|
| Identity (OAuth 2.0 Token) | `https://id.preprod.eta.gov.eg/connect/token` | `https://id.eta.gov.eg/connect/token` |
| e-Receipt API Base | `https://api.preprod.invoicing.eta.gov.eg` | `https://api.invoicing.eta.gov.eg` |
| Public Portal (QR Lookup) | `https://preprod.invoicing.eta.gov.eg` | `https://invoicing.eta.gov.eg` |
| POS / Taxpayer Portal | `https://profile.preprod.eta.gov.eg` | `https://pos.eta.gov.eg` |

> **PreProd onboarding note:** Sandbox accounts require registering a test taxpayer + test POS serial on `profile.preprod.eta.gov.eg` (requested via ETA onboarding support). Cloud Functions running on Node 24 must trust standard CA chains (if PreProd uses a custom root CA, supply it via Secret Manager / runtime config — never commit certs or secrets to the repo).

### 2.2 POS Login API (`POST /connect/token`)
- **Content-Type:** `application/x-www-form-urlencoded`
- **Required HTTP Headers:**
  - `posserial`: Hardware serial number registered on ETA POS portal.
  - `pososversion`: POS OS version string (e.g. `Android 13`).
  - `posmodelframework`: POS model/framework identifier registered on ETA (e.g. `1`).
  - `presharedkey`: Device pre-shared key from ETA portal (loaded from Secret Manager at runtime).
- **Form Body:**
  - `grant_type=client_credentials`
  - `client_id=<ETA POS client_id>`
  - `client_secret=<ETA POS client_secret>` (loaded from Secret Manager at runtime)
- **Token caching:** Cache bearer access token in Cloud Function instance memory keyed by `(companyId, deviceId)` with a 5-minute expiry safety buffer. Force-refresh the cached token whenever a Late Submission Request is granted (see §3.5).

### 2.3 Secret Management (Zero Credentials in Repo or Firestore)
Per `AGENTS.md` #12 and `docs/database/tashil-erp.dbml`:
- **NEVER** store `client_secret` or `presharedkey` in Git, `.env`, or Firestore documents.
- Store secrets exclusively in **Google Cloud Secret Manager** (`europe-west1` / automatic replication) and save **only the secret resource name** in `companies/{cid}/eta/settings`:
  - `clientSecretRef`: `projects/<project>/secrets/eta-<companyId>-client-secret/versions/latest`
  - `posSerials[deviceId].presharedKeyRef`: `projects/<project>/secrets/eta-<companyId>-pos-<deviceId>-psk/versions/latest`
- Access Secret Manager lazily inside Cloud Functions using the Firebase Functions service account (`roles/secretmanager.secretAccessor`).

---

## 3. ETA Receipt v1.2 Technical Specification

### 3.1 Supported Document Types (Exact SDK Casing)
| Tashil Document | ETA `documentType.receiptType` | `typeVersion` | Required Reference |
|---|---|---|---|
| Cash / Card / Wallet / Credit Sale (`sales`) | `s` (Receipt v1.2) | `1.2` | `previousUUID` (device chain) |
| Full Void or Partial Return (`saleReturns`) where original sale has an ETA UUID | `r` (Return Receipt v1.2) | `1.2` | `previousUUID` + `referenceUUID` (original sale's `etaUuid`) |
| Return of a pre-ETA legacy sale (no original `etaUuid`) | `RWR` (Return Receipt Without Reference v1.2) | `1.2` | `previousUUID` only |

> **Casing rule:** The ETA payload serializer and canonical UUID hasher MUST emit the exact `documentType.receiptType` casing specified in the official ETA SDK v1.2 schemas (`s`, `r`, `RWR`) — never normalize or guess casing.

### 3.2 Canonical UUID Serialization & Hash Chain
ETA does **not** use random UUIDv4 values. Every receipt's `header.uuid` is a **64-character lowercase hexadecimal SHA-256 digest** computed from the receipt payload:

1. Construct the Receipt v1.2 JSON object with `header.uuid = ""` (empty string), full UTC `header.dateTimeIssued` including seconds (`YYYY-MM-DDTHH:MM:SSZ`), and `header.previousUUID` set to the immediately preceding receipt's `etaUuid` for the **same `deviceSerialNumber`** (`""` for the very first receipt ever issued by that POS serial).
2. Serialize the JSON object using **ETA canonical document serialization**:
   - Traverse properties recursively in order.
   - Convert every property name to **culture-invariant UPPERCASE** wrapped in double quotes (`"FIELDNAME"`).
   - Keep primitive values raw and exact, wrapped in double quotes (`"value"`), preserving exact decimal representation sent in the HTTP JSON payload (e.g. `"12.50"` or `"12.5"` must match byte-for-byte between serializer input and JSON body!).
   - For arrays: emit `"ARRAYNAME"` once, then prefix every element with `"ARRAYNAME"` followed by the serialized element.
3. Hash the resulting UTF-8 string with **SHA-256** and hex-encode (64 chars) → assign to `header.uuid`.
4. **Resubmission / Correction rule:** If ETA rejects a receipt (`Invalid`), the corrected replacement receipt gets a **new `uuid`**, keeps the **same `previousUUID`**, and optionally sets `header.referenceOldUUID` to the rejected receipt's UUID.

> **Implementation note:** `functions/src/core/etaCanonical.ts` will implement this pure serializer + SHA-256 UUID generator tested against official ETA SDK v1.2 JSON test vectors in `shared/test-vectors/eta.json`.

### 3.3 QR Code Content & Format
Per the official ETA **Receipt Issuance FAQ** ("Receipt QR Code"), every printed receipt with an assigned `etaUuid` must encode a single-line string containing the public lookup URL **plus** the `#Total:...,IssuerRIN:...` suffix:

```text
{portalBase}/receipts/search/{UUID}/share/{dateTimeIssuedQr}#Total:{Total},IssuerRIN:{IssuerRIN}
```

- **Production `{portalBase}`:** `https://invoicing.eta.gov.eg`
- **PreProd `{portalBase}`:** `https://preprod.invoicing.eta.gov.eg`
- **`{dateTimeIssuedQr}`:** UTC issuance timestamp truncated to minutes (`YYYY-MM-DDTHH:MMZ`, e.g. `2026-12-17T08:15Z`). Note: `etaDocuments.dateTimeIssuedUtc` still stores the **full** header timestamp with seconds (`YYYY-MM-DDTHH:MM:SSZ`) exactly as sent and hashed; the `HH:MMZ` format is derived solely for the QR path.
- **`{Total}`:** Receipt `totalAmount` formatted deterministically from integer piastres (`piastresToEtaDecimal(totalPiastres)` — never a binary `double`, matching the submitted JSON `totalAmount`).
- **`{IssuerRIN}`:** Seller Tax Registration Number (`seller.rin`).
- **Example:**
  ```text
  https://invoicing.eta.gov.eg/receipts/search/68e656b251e67e8358bef8483ab0d51c6619f3e7a1a9f0e75838d41ff368f320/share/2026-12-17T08:15Z#Total:1000.00,IssuerRIN:674859545
  ```

### 3.4 Submission & Status APIs (Single-POS Batch Constraint)
- **Submit batch (up to 100 receipts per call):** `POST /api/v1/receiptsubmissions`
  - **Single-POS rule (ETA FAQ Validator Rule #24):** Every submission batch sent by a POS **must contain receipts issued by ONE `deviceSerialNumber` only** (matching the authenticated `posserial` header). Multi-device batching in a single HTTP request is rejected by ETA and is forbidden; the per-device worker in §4.2 batches strictly per `(companyId, deviceId)`.
  - Payload: `{ "receipts": [ ...ReceiptV1_2 ] }`
  - Response `202 Accepted`: `{ submissionId, acceptedDocuments: [{ uuid, receiptNumber, ... }], rejectedDocuments: [{ receiptNumber, error }] }`
- **Poll submission details:** `GET /api/v1/receiptsubmissions/{submissionId}/details?pageNo=1&pageSize=100`
  - Updates each document status to `valid` (stores `etaLongId` if returned) or `invalid` (stores structured ETA validation `errors`).

### 3.5 Offline Submission Window & Late Submission Path
- **ETA-configured submission window:** ETA validates `header.dateTimeIssued` against an **ETA-configured submission workflow parameter** (currently expected at **24 hours** for offline POS sync, not a hardcoded immutable constant). Tashil stores this parameter in `eta/settings.submissionDeadlineHours` (default `24`) alongside `offlineWarningHours` (default `18`).
- **Late Submission Request path:** When a terminal stays offline past `submissionDeadlineHours` and ETA rejects the receipt for exceeding the submission window:
  1. The taxpayer/admin submits a **Late Submission Request** on the ETA portal for the affected POS / period.
  2. Once ETA grants the late-submission window, the Cloud Function **must force-refresh the POS OAuth bearer token** (`POST /connect/token`, bypassing the in-memory token cache) before retrying the document via `retryEtaDocument`, because the late-submission grant is reflected only on freshly minted tokens.
- **Tashil ERP safeguards:**
  - Sales are **never blocked** by ETA availability (`commit, then print`).
  - Admin Dashboard (`/overview`) warns whenever an ETA-enabled active device has not synced for `> offlineWarningHours` (default 18h), escalating to critical at `>= submissionDeadlineHours` (default 24h).
  - Admin ETA queue highlights any `queued` / failed `etaDocuments` approaching or past `submissionDeadlineHours`.

---

## 4. Tashil ERP Architecture (`TAS2-42` Blueprint)

### 4.1 Firestore Data Model (Synced with `tashil-erp.dbml` & `firestore.rules`)
All paths already have read-only Security Rules in [`firestore.rules`](../firestore.rules) (`match /eta/{docId}` and `match /etaDocuments/{id}` with `allow write: if false;` and `inBranch(cid, resource.data.branchId)`), and [`docs/database/tashil-erp.dbml`](database/tashil-erp.dbml) has been updated in this PR to match every field below:

1. **`companies/{cid}/eta/settings`** *(written exclusively via `upsertEtaSettings` callable by `owner` / `admin.settings` / `superAdmin`)*:
   ```json
   {
     "enabled": true,
     "environment": "preprod",
     "taxpayerRin": "123456789",
     "activityCode": "4711",
     "clientId": "eta-pos-client-id",
     "clientSecretRef": "projects/tashil-erp-dev/secrets/eta-<cid>-client-secret/versions/latest",
     "defaultItemType": "EGS",
     "defaultTaxType": "T1",
     "defaultTaxSubtype": "V009",
     "defaultUnitCode": "EA",
     "submissionDeadlineHours": 24,
     "offlineWarningHours": 18,
     "posSerials": {
       "<deviceId>": {
         "serialNo": "V3-SN-001",
         "osVersion": "Android 13",
         "modelFramework": "1",
         "presharedKeyRef": "projects/tashil-erp-dev/secrets/eta-<cid>-pos-<deviceId>-psk/versions/latest",
         "lastSubmittedUuid": "",
         "lastSubmittedSeq": 0
       }
     },
     "revision": 1,
     "updatedAt": "<serverTimestamp>"
   }
   ```
2. **`companies/{cid}/etaDocuments/{internalId}`** *(written only by Cloud Functions; `internalId` = single-segment sanitised `invoiceNo` or `returnNo`)*:
   - `companyId`, `branchId`, `deviceId`, `deviceSeq`
   - `saleId` (or `saleReturnId`), `docType` (`receipt` | `return_receipt`), `etaReceiptType` (`s` | `r` | `RWR`)
   - `dateTimeIssuedUtc` (full ISO-8601 UTC with seconds `YYYY-MM-DDTHH:MM:SSZ`, exact value sent and hashed)
   - `previousUuid`, `originalEtaUuid` (for `r` return receipts)
   - `etaUuid` (64-char SHA-256 hex), `qrUrl` (full `{portalBase}/receipts/search/{UUID}/share/{YYYY-MM-DDTHH:MMZ}#Total:{Total},IssuerRIN:{RIN}` string), `etaLongId`, `submissionId`
   - `signedPayloadPath` (optional Cloud Storage path archiving exact submitted JSON)
   - `status`: `queued` | `submitting` | `submitted` | `valid` | `invalid` | `cancelled`
   - `errors`: structured array of `{ code, message, target }`
   - `attempts` (int), `nextRetryAt` (Timestamp), `submittedAt`, `updatedAt`

### 4.2 End-to-End Submission Flow (Non-Blocking & Chain-Safe)
```mermaid
flowchart LR
  POS["SUNMI V3 POS"] -->|"1. Local commit + print (offline-safe)"| Drift["Drift SQLite"]
  Drift -->|"2. syncPush batch"| Firestore["Firestore sales / saleReturns"]
  Firestore -->|"3. Trigger / enqueue (if eta module active)"| Queue["etaDocuments (status: queued)"]
  Queue -->|"4. Per-device ordered worker (single POS, deviceSeq ASC)"| Worker["Cloud Function ETA Submitter"]
  Worker -->|"5. Build Receipt v1.2 + previousUUID + SHA-256 UUID"| ETA["ETA API /receiptsubmissions"]
  ETA -->|"6. 202 submissionId + status poll"| Queue
  Queue -->|"7. PullWorker syncs etaUuid + qrUrl"| Drift
  Drift -->|"8. Reprint with ETA QR & UUID"| Printer["58mm Thermal Printer"]
```

- **Strict per-device ordering & single-POS batches:** Because ETA enforces both `previousUUID` per `deviceSerialNumber` and single-POS submission batches (Rule #24), the submission worker processes `queued` `etaDocuments` per `(companyId, deviceId)` strictly in ascending `deviceSeq` order, sending batches containing **only that single device's receipts** and updating `posSerials[deviceId].lastSubmittedUuid` atomically after acceptance.
- **No floating-point money:** All line amounts (`unitPrice`, `netSale`, `totalSale`, `total`, `taxTotals`) and the QR `#Total:` value are derived from the immutable integer-piastre sale snapshot (`core-schema §1.4`) and formatted via exact integer string division (`piastresToEtaDecimal(int)`) with zero binary float drift.
- **Deadline-bounded retry & backoff:** Transient failures (HTTP `429`, `5xx`, timeout, token expiry) schedule exponential backoff (`1m → 5m → 15m → 30m → 60m`) via scheduled Cloud Function (`processEtaQueue`), and **automatically stop retrying + raise an admin alert once `now >= dateTimeIssuedUtc + submissionDeadlineHours`** (avoiding futile retries after the ETA window closes; admin can trigger `retryEtaDocument({ forceTokenRefresh: true })` after a Late Submission Request is approved). Permanent ETA validation rejections (`400` / `Invalid`) stop auto-retry immediately, persist exact ETA error codes, and surface on the Admin `/eta` & `/operations` screens.

### 4.3 Payment Method Mapping (`Tashil` → `ETA v1.2`)
| Tashil Tender | ETA `paymentMethod` Code | Notes |
|---|---|---|
| `cash` | `C` (Cash) | Default for cash sales |
| `card` | `V` (Visa) or `CC` (Credit Card) | Default `V` (confirm in Open Decisions) |
| `wallet` | `O` (Other) | Mobile wallet (Vodafone Cash / InstaPay) |
| `credit` | `O` (Other) | On-account retail sale |
| Mixed tenders | Primary (largest) tender code | ETA v1.2 `header` accepts one `paymentMethod` string |

### 4.4 Device Printing & Reprint Behavior
- **Immediate checkout:** Sale commits locally and prints immediately — **never waits for internet or ETA** (`AGENTS.md` #10).
- **Online/synced receipt:** Once `etaDocuments` receives `etaUuid` + `qrUrl` and syncs down (or if local UUID computation is enabled — see Decision #1), the 58mm thermal receipt renders the **ETA QR code** (ESC/POS native QR command `GS ( k` encoding the full `qrUrl` including `#Total:...,IssuerRIN:...`) and compact `UUID` footer.
- **Reprint:** Sale History screen displays the ETA status badge (`مُعتمد` / `قيد الإرسال` / `مرفوض`) and lets the cashier reprint the receipt with the official ETA QR code once available.

---

## 5. Open Decisions & Owner Checkpoint (Required Before `TAS2-42`)

Before starting `TAS2-42` implementation, please confirm these 4 items and provide PreProd credentials:

| # | Decision Point | Recommended Default | Why It Matters |
|---|---|---|---|
| 1 | **QR on first print vs. reprint-after-sync?** | **Cloud-computed UUID/QR + reprint** (Phase 1); optional local UUID chaining later | Computing `previousUUID` in Cloud Functions guarantees a single authoritative chain even if a terminal is swapped/restored, and avoids printing an unverified QR for rejected items. Trade-off: first offline receipt has no ETA QR until synced & reprinted. |
| 2 | **Card payment code (`V` vs `CC`)** | Map `card` → `V` (Visa/Bank Card) | ETA v1.2 uses single payment code (`C`, `V`, `M`, `CC`, `O`); we do not split Visa vs Mastercard on SUNMI currently. |
| 3 | **Missing product ETA codes (`etaItemCode` / `etaUnitCode`)** | Block ETA submission into `invalid` status with clear admin alert (never block the POS sale!) | Prevents sending dummy/rejected EGS codes to ETA while keeping checkout 100% uninterrupted. |
| 4 | **PreProd Sandbox Credentials (Secret Manager)** | Provision in `tashil-erp-dev` Secret Manager | Required to run AC #1 ("Sandbox submission succeeds for cash, card, return"). Needed values: **Taxpayer RIN**, **Activity Code**, **Branch Code**, **Test POS Serial**, **POS `client_id`**, **POS `client_secret`** (Secret Manager), **POS `presharedkey`** (Secret Manager), and at least 1 approved **EGS/GS1 item code** on PreProd. |

---

## 6. Updated Implementation Breakdown for `TAS2-42`
Once the owner confirms §5 and provides PreProd credentials in Secret Manager:
1. **Cloud Functions (`functions/src/eta/`):**
   - `etaCanonical.ts`: pure ETA v1.2 payload builder (exact integer-piastre decimal formatter, exact SDK casing `s`/`r`/`RWR`), canonical uppercase serializer, SHA-256 `uuid` generator, full QR string builder (`#Total:...,IssuerRIN:...`), and `shared/test-vectors/eta.json` contract tests.
   - `etaAuth.ts` & `etaClient.ts`: Secret Manager loader, OAuth 2.0 POS token cache with `forceRefresh` support for Late Submission Requests, single-POS `submitReceipts`, and `getSubmissionDetails` with injectable transport for deterministic unit/emulator tests + live PreProd integration script.
   - `etaWorker.ts`: Firestore trigger / enqueue on `sales` & `saleReturns` + scheduled `processEtaQueue` with per-device `previousUUID` ordering, single-POS batching, and deadline-bounded exponential backoff.
   - Callables: `upsertEtaSettings` (owner/admin, stores Secret Manager refs only) and `retryEtaDocument` (owner/admin/eta.submit, supports `forceTokenRefresh`).
2. **Flutter POS (`lib/features/pos/` & `lib/core/sync/`):**
   - Pull `etaDocuments` status/UUID/QR into Drift (`eta_receipt_status` projection table) and render ESC/POS QR + UUID on 58mm receipts + Sale History badge & reprint.
3. **Angular Admin (`admin/src/app/features/eta/`):**
   - `/eta` configuration & submission monitor page (settings, queue status, error inspection, manual retry with token refresh option) + Dashboard (`/overview`) `offlineWarningHours` / `submissionDeadlineHours` ETA deadline warning banner.
