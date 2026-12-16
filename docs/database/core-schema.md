# الـ Core Schema النهائي — Tashil ERP

> الحالة: **مقفول (v1)** بعد مراجعة وقرارات صاحب المشروع · التاريخ: 2026-11-29 · Linear: TAS2-55 (وهو المرجع لـ TAS2-58 قاعدة Drift)
> مبني على: [`multi-tenant-plan.md`](./multi-tenant-plan.md) · [`sync-strategy.md`](./sync-strategy.md) · [`tashil-erp.dbml`](./tashil-erp.dbml) · وثيقة Drive "خطة وهيكلة مشروع Tashil ERP"
> لو فيه اختلاف بين الوثيقة دي وأي وثيقة تانية في **الجداول المشتركة**، الوثيقة دي هي المرجع.

الوثيقة دي بتقفل **الداتا المشتركة** اللي الـ 11 سيستم هيقعدوا عليها: الشركة والفروع والمخازن، المستخدمين والأدوار والأجهزة، الأصناف والوحدات والباركود، العملاء والموردين، ودفتر حركة المخزون. وبتقفل **القواعد العامة** (الـ ids، الفلوس، الكميات، التقريب، الضريبة، الوقت، حقول المزامنة، الـ outbox) على الجهتين: Drift على الجهاز وFirestore على السحابة.

اللي **مش** في الوثيقة دي: جداول كل سيستم لوحده (الفواتير، الورديات، السندات، …). دي بتتصمم في الـ step بتاعها، بس لازم تمشي على قواعد القسم 1. القسم 7 فيه قايمة باللي كل سيستم هيضيفه.

---

## 0. الخلاصة: إيه اللي اتقفل وإيه اللي اتغير

### 0.1 قرارات جديدة أو متعدلة عن PR #3

| # | الموضوع | كان | بقى | ليه |
|---|---|---|---|---|
| 1 | الموظف من غير حساب | `members/{uid}` يعني لازم كل كاشير يبقى عنده حساب Firebase | `members/{memberId}` (ULID)، و`uid` اختياري. الكاشير اللي بيدخل بالـ PIN بس ملوش حساب | أغلب الكاشيرات مش هيبقى عندهم إيميل أو موبايل للدخول. الـ PIN كفاية على الجهاز |
| 2 | مين عمل الفاتورة | `cashier_uid` | `cashier_member_id` (وكل `created_by` بقى member id) | نتيجة القرار 1 |
| 3 | المخازن | الفرع هو مكان المخزون، ومفيش مخزن منفصل | `branches.kind = store | warehouse`. المخزن الرئيسي "فرع" من غير POS | مخزن رئيسي منفصل عن المحل حاجة شائعة. ده بيدّيها من غير جدول جديد، والتحويل بين الفروع شغال زي ما هو |
| 4 | التقريب | مش مكتوب | قاعدة واحدة (القسم 1.4): التقريب على السطر، والإجمالي = مجموع السطور | من غيرها الجهاز والسيرفر والـ ETA هيطلعوا أرقام مختلفة بقرش |
| 5 | السعر شامل الضريبة؟ ونسبتها؟ | مش مكتوب | الأسعار **شاملة الضريبة** (`companies.pricesIncludeVat = true`)، و**نسبة الضريبة إعداد عند التاجر** (`companies.defaultVatRateBp`) يغيّرها من شاشة الإعدادات | قرار صاحب المشروع (2026-11-29). الأسعار في المحلات في مصر بتتكتب شاملة |
| 6 | حركات المخزون على Firestore | الـ DBML كان بيقول الجهاز بيكتبها مع الفاتورة | **الـ Functions بس** بتكتبها (الـ projector). الجهاز عنده نسخة محلية بس | كان فيه تعارض بين الـ DBML ووثيقة المزامنة. وثيقة المزامنة هي الصح |
| 7 | المستندات اللي حالتها بتتغير (وردية، تحويل، جرد، استلام) | مستند واحد بـ `status` بيتعدل | **المسودة مبتتزامنش.** اللي بيترفع هو الحالة النهائية بس، وأي خطوة بعدها مستند جديد ليه رقم ثابت (القسم 1.7) | لأن قاعدة "نفس الـ id بمحتوى مختلف = poison" كانت هتعتبر قفل الوردية أو استلام التحويل poison |
| 8 | الوقت في Drift | `DateTimeColumn` (Drift بيخزنه ثواني) | `INTEGER` بالمللي ثانية UTC بشكل صريح | الـ hash بيستخدم مللي ثانية، فلازم التخزين يبقى بنفس الدقة |
| 9 | الـ id في Drift | `id` رقم autoincrement + `localUuid` | عمود واحد `id TEXT` = ULID، وهو نفسه رقم المستند في Firestore | عمودين للهوية معناهم mapping في كل join وكل payload، ومفيش فايدة منهم |
| 10 | أسماء الحقول | خليط | Firestore: camelCase (`branchId`). Drift/SQL والـ DBML: snake_case (`branch_id`)، والـ getters في Dart camelCase. الـ canonical JSON للـ hash: camelCase | Drift بيحوّل لوحده، والـ Rules والـ Functions بيستخدموا camelCase |
| 11 | الشركة | id "slug أو ULID" | `id` = ULID، و`code` قصير للعرض والدعم | الـ id بيدخل في اسم ملف Drift والمسارات، فلازم ميتغيرش ولا يتكرر |

### 0.2 اللي اتأكد زي ما هو في PR #3

Firestore Native بمساحة لكل شركة `/companies/{cid}`، Custom Claims + Rules، ULID كمفتاح منع تكرار، الفلوس integer بالقرش، الكميات `*_milli`، المستندات المالية create-only، الـ projections بتكتبها الـ Functions بس، الـ push عن طريق `syncPush` والـ pull بـ cursor لكل collection، ملف Drift لكل شركة، وPIN offline.

### 0.3 التوفيق مع وثيقة Drive وكود PR #1

| في وثيقة Drive / PR #1 | في الـ schema النهائي |
|---|---|
| `id` (int) + `localUuid` | `id TEXT` = ULID (القرار 9) |
| `syncStatus` على كل الجداول | على **مستندات الجهاز** بس (`sync_status`). البيانات المرجعية بتنزل من السحابة وعليها `revision` بدله |
| `updatedAt` / `syncedAt` | المرجعية: `updated_at` (وقت السيرفر). المستندات: `device_time` و`synced_at` |
| `Products.currentStock` (real) | **اتشال.** الرصيد في `stock_snapshot` + الحركات المحلية اللي لسه مترفعتش (القسم 5.4) |
| `Products.barcode` (عمود واحد unique) | جدول `product_barcodes`: الصنف ممكن يبقى ليه أكتر من باركود، وكل وحدة (كرتونة) ليها باركود |
| `Products.unit` (نص) | `base_unit_id` + `product_units` بمعامل تحويل |
| `StockMovements.type IN/OUT/ADJUST` + `quantity real` + `balanceAfter` | `quantity_milli` بإشارة + `source_type`. **`balanceAfter` اتشال** لأن الحركات بتوصل من أجهزة كتير مش بالترتيب، فالرصيد بعد الحركة مش ثابت |
| `SyncOutbox(entityType, entityUuid, operation CREATE/UPDATE)` | `sync_outbox(seq, doc_type, doc_id, payload_hash, prev_hash, …)` ومفيش UPDATE (القسم 5.2) |
| رقم الفاتورة بمسلسل يومي `POS1-20261125-0001` | المسلسل **مبيرجعش لصفر**: `{prefix}-{yyyyMMdd}-{seq}` (sync-strategy 2.1) |
| الإلغاء = `status = cancelled` | الإلغاء مستند جديد (`sale_returns` بنوع `void`) |

---

## 1. القواعد العامة (بتتطبق على كل جدول في الـ 11 سيستم)

### 1.1 الـ ids

| النوع | الـ id | مثال |
|---|---|---|
| أي حاجة بتتعمل على الجهاز أو الداشبورد (صنف، عميل، فاتورة، وردية…) | **ULID** (26 حرف Crockford)، بيتولّد مرة واحدة ومبيتغيرش | `01JDQ4T7ZB5M8K2W9X3N6R1P0C` |
| حاجة ليها مفتاح طبيعي فريد | المفتاح نفسه | `productBarcodes/6221234567890` |
| حاجة مشتقة من مصدر | `{SOURCE}_{sourceId}_{lineNo}` أو `{SOURCE}_{sourceId}` | `SALE_01JDQ…_3` |
| ربط مركّب | المفاتيح متوصلة بـ `_` | `stockLevels/{branchId}_{productId}` |
| الأدوار الأساسية | أسماء ثابتة | `owner`, `manager`, `cashier`, `storekeeper`, `accountant` |
| الموديولات | أسماء ثابتة | `core`, `products`, `inventory`, `receiving`, `pos`, `reports`, `parties`, `sync_admin`, `cash_shifts`, `credit`, `expenses`, `eta` |

- ممنوع Firestore auto-id وممنوع autoincrement كهوية.
- الـ ULID بيتولّد من factory محفوظ في Drift (`sync_state.ulid_last_ms`) عشان يفضل monotonic حتى لو الساعة رجعت لورا.
- الـ regex اللي `syncPush` بيتحقق بيه: `^[0-9A-HJKMNP-TV-Z]{26}$`.

### 1.2 الفلوس

- كل مبلغ **integer بالقرش** (`int` في Dart = 64 bit، `int64` في Firestore). 12.50 جنيه = `1250`.
- أسماء الحقول من غير لاحقة (`total`, `unitPrice`, `costPrice`)، والوحدة دايمًا قرش. ممنوع `double` في أي مبلغ.
- في Angular: الـ `number` في JS آمن لحد 2^53 قرش (حوالي 90 تريليون جنيه)، فمفيش مشكلة، بس العرض بيتعمل بقسمة على 100 وقت الطباعة بس.

### 1.3 الكميات والنسب

- كل كمية **integer بالألف** من الوحدة: `quantityMilli`. 1.5 كيلو = `1500`، 12 قطعة = `12000`.
- في حركة المخزون والرصيد: الكمية دايمًا **بالوحدة الأساسية** للصنف.
- في سطر الفاتورة أو الاستلام: الكمية بوحدة السطر (كرتونة مثلًا)، ومعاها `unitFactorMilli` كـ snapshot، والكمية في المخزون = `quantityMilli × unitFactorMilli / 1000`.
- النسب **basis points**: 14% = `1400`.

### 1.4 التقريب (جديد)

قاعدة واحدة بيستخدمها الجهاز والـ Functions والـ ETA:

```
roundDiv(a, b) = تقريب a / b لأقرب integer، والنص يتقرب بعيد عن الصفر (half away from zero)

lineGross = roundDiv(unitPrice × quantityMilli, 1000)          // قرش
lineNet   = lineGross − lineDiscount
lineTax   = prices_include_vat
              ? roundDiv(lineNet × vatRateBp, 10000 + vatRateBp) // الضريبة جوه السعر
              : roundDiv(lineNet × vatRateBp, 10000)             // الضريبة فوق السعر
lineTotal = prices_include_vat ? lineNet : lineNet + lineTax

invoice.subTotal = Σ lineGross
invoice.discount = Σ lineDiscount + invoiceDiscount (الخصم على الفاتورة كلها بيتوزع على السطور قبل حساب الضريبة)
invoice.tax      = Σ lineTax          // ممنوع تتحسب تاني من الإجمالي
invoice.total    = Σ lineTotal
```

- "بعيد عن الصفر" عشان المرتجع (أرقام سالبة) يطلع نفس قيمة البيع بالظبط بالعكس.
- توزيع خصم الفاتورة: نسبي على السطور بـ `roundDiv`، والفرق (قرش أو اتنين) بيتحط على أكبر سطر. ده بيضمن إن مجموع الخصومات = الخصم المكتوب.
- الكود ده بيتكتب **مرة واحدة** في `lib/core/money/` وفي `functions/src/core/money.ts`، وعليه نفس الـ test vectors (ملف JSON مشترك).

### 1.5 الوقت

| | Drift | Firestore | canonical JSON (الـ hash) |
|---|---|---|---|
| لحظة زمنية | `INTEGER` مللي ثانية UTC (عمود `*_at` أو `device_time`) | `Timestamp` | ISO-8601 UTC بالمللي: `2026-11-29T07:34:51.123Z` |
| يوم بيزنس | `TEXT 'yyyyMMdd'` | `string` | نفس الشكل |

- **وقت البيزنس = وقت الجهاز** المطبوع على الإيصال (`deviceTime`). وقت السيرفر (`serverReceivedAt`) للمراجعة بس.
- **يوم البيزنس** (`businessDay`) بيتحسب من `deviceTime` بتوقيت الشركة (`companies.timezone` = `Africa/Cairo`)، مش UTC.

### 1.6 أنواع الجداول وحقولها الإجبارية

فيه 3 أنواع بس، وكل جدول في أي سيستم لازم يبقى واحد منهم (sync-strategy قسم 1):

**أ. بيانات مرجعية (Reference)** — بتتعدل online عن طريق `upsertMaster`، وبتنزل للجهاز بالـ pull.

| الحقل | Firestore | Drift | ملاحظة |
|---|---|---|---|
| `id` | doc id | `id TEXT PRIMARY KEY` | ULID أو مفتاح طبيعي |
| `companyId` | ✅ | ❌ (الملف أصلًا لشركة واحدة) | |
| `revision` | int | `revision INTEGER NOT NULL` | بيزيد مع كل تعديل. الأكبر يكسب |
| `updatedAt` | server timestamp | `updated_at INTEGER NOT NULL` | الـ cursor بتاع الـ pull |
| `createdAt` | server timestamp | `created_at INTEGER NOT NULL` | |
| `deletedAt` | null أو timestamp | `deleted_at INTEGER NULL` | tombstone، مفيش حذف فعلي |
| `updatedBy` | member id | ❌ | للـ audit |

**ب. مستندات (Documents)** — بتتعمل على الجهاز (أو الداشبورد) مرة واحدة، وبتترفع بالـ outbox، و**مبتتعدلش أبدًا**.

| الحقل | Firestore | Drift | ملاحظة |
|---|---|---|---|
| `id` | doc id | `id TEXT PRIMARY KEY` | ULID |
| `companyId` | ✅ | ❌ | |
| `branchId` | ✅ | `branch_id TEXT NOT NULL` | |
| `deviceId` | ✅ | `device_id TEXT NOT NULL` | `dashboard` لو اتعمل من الداشبورد |
| `deviceSeq` | int | `device_seq INTEGER NOT NULL` | = `sync_outbox.seq` |
| `deviceTime` | timestamp | `device_time INTEGER NOT NULL` | وقت البيزنس |
| `businessDay` | string | `business_day TEXT NOT NULL` | `yyyyMMdd` بتوقيت الشركة |
| `createdBy` | member id | `created_by TEXT NOT NULL` | |
| `payloadHash` | string | `payload_hash TEXT NOT NULL` | SHA-256 لـ canonical JSON |
| `hashVersion` | `"hash_v1"` | ❌ (ثابت في الكود) | |
| `serverReceivedAt` | server timestamp | ❌ | السيرفر بس |
| `flags` | string[] | ❌ | السيرفر بس: `oversold`, `device_revoked`, `clock_skew`, `price_below_cost`, `duplicate_number` |
| `syncStatus` | ❌ | `sync_status TEXT NOT NULL` | `pending | synced | poison` نسخة من حالة الـ outbox للعرض في الشاشات |
| `syncedAt` | ❌ | `synced_at INTEGER NULL` | |

**ج. Projections** — بتحسبها الـ Cloud Functions بس (أرصدة، ملخصات). الجهاز بيعمل لها cache وميكتبهاش.

| الحقل | Firestore | Drift |
|---|---|---|
| `id` | مركّب (`{branchId}_{productId}`) | مفاتيح الجدول |
| `revision`, `updatedAt` | ✅ | ✅ |
| حقول الحساب | ✅ | ✅ (read-only من الكود) |

### 1.7 المستندات اللي ليها أكتر من خطوة (جديد)

قاعدة "نفس الـ id بمحتوى مختلف = poison" معناها إن المستند **ميتعدلش بعد الرفع**. فالمستندات اللي ليها خطوات بتمشي كده:

1. **المسودة مبتتزامنش.** المسودة (فاتورة مفتوحة، استلام لسه بيتكتب، جرد لسه بيتعد) بتفضل محلية على الجهاز، أو في الداشبورد كـ draft في collection منفصل `drafts/{id}` (مرجعية، مش مستند).
2. **أول رفع = الحالة النهائية للخطوة دي.** مثال: إرسال التحويل بيعمل `stockTransfers/{id}`.
3. **أي خطوة بعدها مستند جديد رقمه ثابت من الأصل:** الخطوة دي بتحصل مرة واحدة بس، فرقمها = رقم الأصل في collection تاني. أمثلة (التفاصيل في الـ step بتاع كل سيستم):

| السيستم | الخطوة الأولى | الخطوة اللي بعدها |
|---|---|---|
| Cash drawer & Shifts | `shifts/{shiftId}` (فتح الوردية) | `shiftCloses/{shiftId}` (قفل الوردية) |
| Inventory | `stockTransfers/{id}` (إرسال) | `transferReceipts/{id}` (استلام) |
| Inventory | `stockCounts/{id}` (الجرد المرحّل بس) | — |
| Receiving | `purchases/{id}` (المرحّل بس) | الإلغاء: `purchaseVoids/{id}` |

4. الحالة الحالية للمستند (مفتوحة، مقفولة، في الطريق) **projection** بتحسبها الـ Function، أو الجهاز بيستنتجها من وجود مستند الخطوة اللي بعدها.

### 1.8 مين بيكتب على Firestore

- **ولا client بيكتب على Firestore مباشرة.** المستندات بتعدي على `syncPush`، والبيانات المرجعية على `upsertMaster`، والإدارة على callables مخصوصة (`createCompany`, `inviteMember`, `activateDevice`, …).
- الـ Security Rules للـ clients: **قراءة بس**، جوه الشركة، وللموديولات المفعّلة، وللفروع المسموحة (multi-tenant-plan 4.4). الـ Functions بتستخدم Admin SDK.
- كل callable بيتحقق من: الـ claims، `companies.status == active`، الموديول مفعّل، الـ permission، وحدود الباقة.

---

## 2. الكيانات المشتركة: المنصة والشركة والصلاحيات

> العمود "Drift" معناه الجدول بينزل على الجهاز ولا لأ. الحقول المكتوبة هنا **غير** الحقول الإجبارية بتاعة النوع (القسم 1.6).

### 2.1 خارج الشركات (المنصة) — مبتنزلش على الجهاز

| Collection | الحقول | مين بيكتب |
|---|---|---|
| `/platform/modules/{moduleId}` | `nameAr`, `nameEn`, `dependsOn[]`, `isCore` | super admin |
| `/platform/plans/{planId}` | `name`, `includedModules[]`, `maxBranches`, `maxDevices`, `maxMembers`, `monthlyPrice` | super admin |
| `/platformAdmins/{uid}` | `role: super_admin | support | billing` | super admin |
| `/users/{uid}` | `displayName`, `phone`, `email`, `defaultCompanyId` | function |
| `/users/{uid}/companies/{cid}` | `memberId`, `companyName`, `roleId`, `status` | function |

اعتماديات الموديولات (بتتحقق في `setCompanyModules`):
`pos → products, inventory, cash_shifts` · `receiving → products, inventory, parties` · `inventory → products` · `credit → parties` · `eta → pos` · `reports → (أي موديول مفعّل)` · `core` و`sync_admin` دايمًا مفعّلين.

### 2.2 الشركة — `companies/{cid}` · Drift: `company` (صف واحد)

نوع خاص (مرجعي، بس ملوش tombstone).

| الحقل | النوع | ملاحظة |
|---|---|---|
| `code` | string | كود قصير للعرض والدعم، فريد على المنصة |
| `legalName`, `tradeName` | string | |
| `taxRegistrationNo` | string? | RIN، للـ ETA |
| `commercialRegisterNo` | string? | |
| `address` | map | `governorate`, `regionCity`, `street`, `buildingNumber` (عنوان الـ issuer في ETA) |
| `status` | enum | `active | suspended | closed`. الـ suspended بيقفل الرفع والتعديل، والجهاز بيكمل قراءة |
| `currency` | string | `EGP` |
| `timezone` | string | `Africa/Cairo` |
| `pricesIncludeVat` | bool | **جديد**، افتراضي `true` (الأسعار شاملة الضريبة) |
| `defaultVatRateBp` | int | **جديد**، افتراضي `1400` (14%). **التاجر بيغيّره** من الإعدادات (permission `admin.settings`) عن طريق `upsertMaster`. التغيير بيأثر على البيع الجديد بس، لأن كل سطر فاتورة شايل `vatRateBp` كـ snapshot |
| `maxOfflineHours` | int | افتراضي 24 |
| `databaseId` | string | `(default)`، أو named database للـ Enterprise |
| `receiptHeader`, `receiptFooter` | string? | **جديد**، نص الإيصال (اسم المحل، العنوان، الشكر) |

`companies/{cid}/subscription/current` و`companies/{cid}/modules/{moduleId}` و`counters/{key}` زي الـ DBML، ومبينزلوش على الجهاز. الجهاز بيعرف الموديولات من الـ claim `mods`.

### 2.3 الفروع والمخازن — `branches/{branchId}` · Drift: `branches` · مرجعي

| الحقل | النوع | ملاحظة |
|---|---|---|
| `name` | string | |
| `code` | string | فريد في الشركة (الـ function بتتحقق) |
| `kind` | enum | **جديد**: `store` (محل فيه POS) أو `warehouse` (مخزن من غير بيع) |
| `address` | map? | عنوان الفرع في ETA |
| `etaBranchId` | string? | رقم الفرع في ETA (`store` بس) |
| `phone` | string? | بيتطبع على الإيصال |
| `isActive` | bool | |

- **المخزون مكانه الفرع.** كل حركة ورصيد عليهم `branchId`. المخزن الرئيسي = فرع `kind = warehouse`.
- الأجهزة بتتفعّل على فروع `store` بس. الـ warehouse بيتشغل من الداشبورد أو من جهاز أمين المخزن (برضو فرع، بس من غير شاشة بيع).
- لو احتجنا بعدين أكتر من مكان تخزين جوه نفس الفرع (رف/مخزن خلفي)، بنضيف `locationId` اختياري على الحركة من غير ما نكسر حاجة. **مش في v1.**

### 2.4 الأدوار — `roles/{roleId}` · Drift: `roles` · مرجعي

| الحقل | النوع | ملاحظة |
|---|---|---|
| `name` | string | |
| `isSystem` | bool | الأدوار الخمسة الأساسية، اسمها بيتغير بس الـ id لأ |
| `permissions` | string[] | `module.action`. `owner` عنده كل حاجة من غير ما تتكتب |
| `maxDiscountBp` | int | حد الخصم المسموح بدون موافقة المدير بالـ PIN (`0..10000` basis points، `1000 = 10%`). `owner = 10000`، `manager = 10000`، وباقي الأدوار الافتراضية `0` |

قايمة الـ permissions الأولية في `lib/core/auth/permissions.dart` و`functions/src/core/permissions.ts` (ملف واحد مصدر). أي permission لموديول مش مفعّل بتتجاهل. تعديل الأدوار online عبر `upsertRole` (يتحقق من `admin.roles`، ويمنع غير المالك من منح صلاحية أو `maxDiscountBp` أعلى من صلاحيات/حد دوره).

### 2.5 الموظفين — `members/{memberId}` · Drift: `members` · مرجعي (**متعدل**)

| الحقل | النوع | ملاحظة |
|---|---|---|
| `id` | ULID | **جديد**: هوية الموظف جوه الشركة |
| `uid` | string? | حساب Firebase Auth، **اختياري**. موجود للي بيدخل الداشبورد أو بيفعّل أجهزة |
| `displayName` | string | الاسم اللي بيطلع على الإيصال وفي التقارير |
| `phone` | string? | |
| `roleId` | string | |
| `branchIds` | string[] | فاضي = كل الفروع |
| `pinHash` | string? | `pbkdf2-sha256$<iterations>$<salt b64>$<hash b64>`، 4 لـ 6 أرقام. بينزل على أجهزة فروعه بس |
| `status` | enum | `invited | active | disabled` |

- الدخول على الجهاز: اختيار الاسم + PIN، offline بالكامل. بعد 5 محاولات غلط الجهاز بيقفل الموظف ده 5 دقايق.
- الـ PIN بيتغير عن طريق `upsertMaster` (online)، والـ hash بيتعمل على السيرفر.
- الـ Rules: `can()` بتقرا `members/{request.auth.token.mid}` بدل `members/{uid}`.
- الموظف اللي ملوش `uid` مبيقدرش يقرا Firestore أصلًا. الجهاز هو اللي بيعمل sync بحساب `device_<id>`.

### 2.6 الأجهزة — `devices/{deviceId}` · Drift: صف الجهاز نفسه بس في `sync_state`

الحقول زي الـ DBML (`branchId`, `label`, `serialNo`, `invoicePrefix`, `status`, `revokedAt`, `immediateLockout`, `outboxPendingCount`, `outboxDrainedAt`, `authDisabledAt`, `authDisabledReason`, `lastAckedSeq`, `lastChainHash`, `clockOffsetMs`, `syncCursors`, `appVersion`, …) من غير تغيير. عند الإلغاء الناعم (`immediateLockout = false`) يُضبط `authDisabledAt = null` حتى يتتبّعه مجدول `disableRevokedDevicesAuth` ويعطّل حساب Auth بعد تفريغ الطابور أو 72 ساعة (`TAS2-82`).

- **استهلاك كود التفعيل لمرة واحدة:** `companies/{cid}/deviceActivations/{codeHash}` (معرّف المستند = `SHA-256` لكود التفعيل، مفيش كود خام في Firestore). بيتم إنشاؤه أو استهلاكه ذرّياً في نفس transaction دالة `activateDevice` بحقول `deviceId`، `branchId`، `status: "used" | "pending" | "revoked" | "failed"`، `usedAt`، `usedByMemberId`، `expiresAt?`. أي إعادة استخدام لنفس الكود تترفض فوراً بـ `already-exists` (`TAS2-111`). القراءة لـ `owner` / `admin.devices` فقط والكتابة للـ Functions فقط.

### 2.7 الـ Custom Claims (النهائي)

```jsonc
// موظف داخل الداشبورد
{ "cid": "01JD…", "mid": "01JE…", "role": "cashier", "bids": ["01JF…"], "mods": ["pos","products","inventory","cash_shifts"], "pv": 7 }
// جهاز POS
{ "cid": "01JD…", "role": "device", "did": "01JG…", "bid": "01JF…", "mods": [...], "pv": 7 }
// فريق Tashil
{ "sa": true }
```

- `mid` **جديد** (member id). `role` = الـ `roleId`، والـ Rules بتستخدم `role == 'owner'` لأن الـ id ثابت.
- الحد 1000 byte. لو `bids` كتير (أكتر من 20 فرع) بتتشال من الـ claim، والـ Rules بترجع لـ `members/{mid}.branchIds`.
- **`pv` (`permissionsVersion`):** الـ Rules تتحقق في `tenantOk(cid)` إن `request.auth.token.pv == companies/{cid}.permissionsVersion` لرفض أي توكن قديم فوراً بعد تغيير دور أو موديول بدون انتظار انتهاء صلاحية التوكن (`TAS2-111`).

---

## 3. الكيانات المشتركة: الأصناف

كل الجداول دي **مرجعية** (القسم 1.6 أ) وبتنزل على الجهاز كلها.

### 3.1 `categories/{id}` · Drift: `categories`

`name`, `parentId?`, `sortOrder`, `isActive`.

### 3.2 `units/{id}` · Drift: `units` — الوحدات الأساسية بس

`name` (قطعة، كيلو، لتر، متر)، `etaUnitCode` (`EA`, `KGM`, …)، `decimals` (0 = عدد صحيح بس، لحد 3).

### 3.3 `products/{id}` · Drift: `products` + `product_units`

| الحقل | النوع | ملاحظة |
|---|---|---|
| `name` | string | الاسم الأساسي (عربي غالبًا) |
| `nameEn` | string? | (كان `name_ar` في الـ DBML، اتعكس لأن العربي هو الأساسي) |
| `categoryId` | string? | |
| `baseUnitId` | string | |
| `sku` | string? | كود داخلي |
| `sellingPrice` | int | قرش لكل وحدة أساسية، سعر الشركة الافتراضي |
| `costPrice` | int | قرش لكل وحدة أساسية، **متوسط مرجّح بتحسبه الـ Function** من الاستلام. الجهاز بيقراه بس |
| `vatRateBp` | int? | null = `companies.defaultVatRateBp` |
| `etaItemType`, `etaItemCode`, `etaTaxType`, `etaTaxSubtype` | string? | للـ ETA |
| `minStockMilli` | int | حد التنبيه، بالوحدة الأساسية |
| `trackStock` | bool | خدمات أو أصناف مش بتتعد = `false`، ومبتعملش حركات |
| `allowNegativeStock` | bool | **جديد**، افتراضي `true` (المحل ميوقفش البيع). لو `false` الجهاز بيحذّر الكاشير بس |
| `isWeighed` | bool | **جديد**: بيتباع بالوزن (باركود الميزان، القسم 3.5) |
| `isActive` | bool | |
| `units[]` | array | الوحدات (3.4)، **جوه المستند** في Firestore، وجدول منفصل في Drift |

**مفيش رصيد على الصنف.** الرصيد في `stockLevels` (القسم 5).

### 3.4 وحدات الصنف — `products.units[]` · Drift: `product_units`

| الحقل | النوع | ملاحظة |
|---|---|---|
| `id` | ULID | |
| `name` | string | علبة 6، كرتونة 12 |
| `factorMilli` | int | الوحدة دي فيها كام × 1000 من الأساسية. كرتونة 12 قطعة = `12000` |
| `sellingPrice` | int? | سعر الوحدة دي بالقرش. null = `factor × سعر الأساسية` |
| `isDefaultSale`, `isDefaultPurchase` | bool | |

الوحدة الأساسية نفسها مش صف هنا. في Drift: `product_units(id, product_id, name, factor_milli, selling_price, is_default_sale, is_default_purchase)` وبتتمسح وتتكتب كلها مع كل pull للصنف.

### 3.5 الباركود — `productBarcodes/{barcode}` · Drift: `product_barcodes`

| الحقل | النوع | ملاحظة |
|---|---|---|
| doc id | string | الباركود نفسه (فريد في الشركة) |
| `productId` | string | |
| `productUnitId` | string? | null = الوحدة الأساسية |

- **باركود الميزان** (EAN-13 بيبدأ بـ `2`): الإعداد في `companies/{cid}/modules/products.settings.scaleBarcode` = `{prefixes: ["20","21"], itemDigits: 5, valueType: "weight|price", valueDigits: 5, valueDecimals: 3}`. الجهاز بيقطّع الكود، يدوّر على `productBarcodes/{prefix+item}`، ويحسب الكمية أو السعر. مفيش صف لكل وزن.
- البحث على الجهاز: `product_barcodes` بـ PRIMARY KEY على `barcode` (lookup واحد). وجدول FTS5 محلي `products_fts(name, name_en, sku)` على نص **متوحد** (شيل التشكيل، أ/إ/آ ← ا، ة ← ه، ى ← ي) للبحث بالاسم.

### 3.6 سعر الفرع — `productBranchPrices/{branchId}_{productId}_{unitId|base}` · Drift: `product_branch_prices`

`branchId`, `productId`, `productUnitId?`, `sellingPrice`. الجهاز بينزل أسعار فرعه بس.

**ترتيب السعر وقت البيع:** سعر الفرع للوحدة ← سعر الوحدة في الصنف ← `factor × سعر الأساسية` (لفرع، وبعدين للشركة).

---

## 4. الكيانات المشتركة: العملاء والموردين

مرجعية. جدولين منفصلين (زي PR #3)، وكل قيد مالي عليه `customerId` **أو** `supplierId`.

### 4.1 `customers/{id}` · Drift: `customers`

| الحقل | النوع | ملاحظة |
|---|---|---|
| `name`, `phone` | string | `phone` متوحد بصيغة `01xxxxxxxxx` للبحث |
| `buyerType` | enum | `P` شخص · `B` شركة · `F` أجنبي (نوع المستلم في ETA) |
| `taxId`, `nationalId` | string? | |
| `address` | map? | `country`, `governorate`, `regionCity`, `street`, `buildingNumber` |
| `creditLimit` | int | قرش، 0 = مفيش آجل |
| `isActive` | bool | |

**الرصيد** (`balance`) مش هنا. هو projection في `partyBalances/{customer_<id>}` بتكتبه الـ Function (موديول Credit)، عشان تعديل بيانات العميل ميتعارضش مع تحديث الرصيد في نفس المستند. الجهاز بينزله كـ cache عشان يتحقق من حد الآجل offline.

**عميل جديد أو صنف جديد offline:** `customers` (من الكاشير أو الموظف المخوّل، `customer_create`) و`products` (من صاحب صلاحية `products.edit` فقط — ممنوع على `cashier` — `product_create` وفق قرار #23 / `TAS2-116`) بيتعملوا على الجهاز بـ ULID (`revision = 0` محلياً)، ويترفعوا في الـ outbox (المرة الأولى بس)، و`syncPush` بيحوّلهم لمرجعي `revision = 1` (مع فحص تفرد الباركود للصنف ورفضه بتعارض مُهيكل عند التكرار بدون استبدال صامت). أي تعديل بعد كده online عبر `upsertMaster`. دول الاستثناءان الوحيدان من "المرجعي online بس".

### 4.2 `suppliers/{id}` · Drift: `suppliers`

`name`, `phone`, `taxId?`, `address?`, `isActive`. الرصيد في `partyBalances/{supplier_<id>}`.

---

## 5. دفتر المخزون (قلب المنظومة)

### 5.1 `stockMovements/{SOURCE}_{sourceId}_{lineNo}` — Firestore بس، **append-only، الـ Function بس**

| الحقل | النوع | ملاحظة |
|---|---|---|
| `branchId` | string | |
| `productId` | string | |
| `quantityMilli` | int | **بإشارة**، بالوحدة الأساسية: + دخول، − خروج |
| `unitCost` | int | قرش لكل وحدة أساسية: سعر الاستلام في `PURCHASE`، ومتوسط التكلفة وقت الحركة في الباقي |
| `sourceType` | enum | الجدول تحت |
| `sourceId` | string | id المستند الأصلي |
| `lineNo` | int | رقم السطر في المستند |
| `deviceId`, `deviceSeq` | | من المستند الأصلي |
| `createdBy` | string? | `memberId` من المستند الأصلي (الصفوف القديمة بدونه تُعرض كـ `—` بدون backfill) |
| `occurredAt` | timestamp | = `deviceTime` بتاع المستند |
| `businessDay` | string | `yyyyMMdd` |
| `createdAt` | server timestamp | |

| `sourceType` | المستند | الإشارة | السيستم |
|---|---|---|---|
| `OPENING` | رصيد أول المدة (`openingBalances/{id}`) | + | Inventory |
| `PURCHASE` | `purchases` | + | Receiving |
| `PURCHASE_RETURN` | `purchaseReturns` (محجوز) | − | Receiving |
| `SALE` | `sales` | − | POS |
| `SALE_RETURN` | `saleReturns` (لو `restock = true`) | + | POS |
| `TRANSFER_OUT` | `stockTransfers` | − | Inventory |
| `TRANSFER_IN` | `transferReceipts` | + | Inventory |
| `COUNT` | `stockCounts` (الفرق) | ± | Inventory |
| `WASTE` | `stockWaste` (محجوز: هالك وتالف بسبب) | − | Inventory |

- **مفيش تعديل يدوي من غير مستند.** أي تغيير في المخزون ليه مستند يتراجع.
- إضافة `sourceType` جديد بعدين مش بتكسر حاجة. تغيير معنى واحد موجود ممنوع.
- الأصناف اللي `trackStock = false` مبتعملش حركات.

### 5.2 `stockLevels/{branchId}_{productId}` — projection

`branchId`, `productId`, `quantityMilli`, `lastSeqByDevice: {deviceId: seq}`, `revision`, `updatedAt`. الـ projector بس بيكتبه (sync-strategy 11.4)، وبيتعاد بناؤه من `stockMovements` في أي وقت.

### 5.3 قيمة المخزون

`costPrice` على الصنف = متوسط مرجّح للشركة كلها، بتحدّثه الـ Function مع كل `PURCHASE`:
`newCost = roundDiv(oldQty × oldCost + inQty × inCost, oldQty + inQty)` (لو `oldQty ≤ 0` ← `newCost = inCost`).
تكلفة البيع (COGS) = `unitCost` على حركة `SALE`. متوسط لكل فرع مش في v1.

### 5.4 المخزون على الجهاز

```
stock_snapshot(branch_id, product_id, quantity_milli, applied_seq, revision)   ← من stockLevels، applied_seq = lastSeqByDevice[thisDevice]
local_stock_movements(id, product_id, quantity_milli, source_type, source_id, line_no, device_seq, device_time, created_by)
                                                                               ← بتتكتب في نفس transaction المستند

available(product) = snapshot.quantity_milli
                   + Σ local_stock_movements.quantity_milli  where device_seq > snapshot.applied_seq
```

- الـ pull بتاع `stockLevels` بيعمل replace للـ snapshot بس، والحركات المحلية بتفضل لحد ما `applied_seq` يعدّيها، وبعدين بتتمسح مع compaction الـ outbox.
- ده بيحل محل `Products.currentStock` في PR #1.

---

## 6. جداول Drift المحلية (Core)

ملف لكل شركة: `tashil_{companyId}.sqlite`. كل الوقت `INTEGER` مللي UTC، وكل الفلوس والكميات `INTEGER`.

### 6.1 الجداول

| الجدول | النوع | بينزل من |
|---|---|---|
| `company` | مرجعي (صف واحد) | `companies/{cid}` |
| `branches` | مرجعي | `branches` |
| `roles` | مرجعي | `roles` (`permissions_json` + `max_discount_bp`) |
| `members` | مرجعي | `members` (`branch_ids_json`) |
| `pin_lockouts` | محلي (جهاز بس، §2.5) | — (محاولات الـ PIN الفاشلة وقفل الـ 5 دقايق لكل موظف) |
| `sensitive_audit_logs` | مستند (`DocumentColumns`) | يترفع عبر `sync_outbox` إلى `companies/{cid}/auditLogs` (ثابت لا يُعدّل، `TAS2-36` / `TAS2-112`) |
| `categories`, `units`, `products`, `product_units`, `product_barcodes`, `product_branch_prices` | مرجعي | Products |
| `customers`, `suppliers` | مرجعي | Customers & Suppliers |
| `party_balances` | projection cache | `partyBalances` |
| `stock_snapshot` | projection cache | `stockLevels` (فرع الجهاز) |
| `local_stock_movements` | محلي | — |
| `sync_outbox` | محلي | — |
| `sync_cursors` | محلي | — |
| `sync_state` | محلي (key/value) | — |
| `local_settings` | محلي (key/value) | — (الطابعة، حجم الورق، الصوت…) |
| `products_fts` | FTS5 محلي | — |

### 6.2 الـ mixins في Dart

```dart
/// Reference data pulled from Firestore. Never edited locally (except the
/// customer_create and product_create offline creation exceptions, which are
/// pushed once via sync_outbox; Decision #23).
mixin ReferenceColumns on Table {
  TextColumn get id => text()();                       // ULID or natural key
  IntColumn get revision => integer()();
  IntColumn get createdAt => integer()();              // epoch ms UTC
  IntColumn get updatedAt => integer()();              // server time, pull cursor
  IntColumn get deletedAt => integer().nullable()();   // tombstone
  @override
  Set<Column> get primaryKey => {id};
}

/// Immutable documents created on this device and pushed through the outbox.
mixin DocumentColumns on Table {
  TextColumn get id => text()();                       // ULID minted at commit
  TextColumn get branchId => text()();
  TextColumn get deviceId => text()();
  IntColumn get deviceSeq => integer()();              // = sync_outbox.seq
  IntColumn get deviceTime => integer()();             // business time, epoch ms UTC
  TextColumn get businessDay => text()();              // yyyyMMdd in company tz
  TextColumn get createdBy => text()();                // member id
  TextColumn get payloadHash => text()();
  TextColumn get syncStatus => text()
      .withDefault(const Constant('pending'))();       // pending | synced | poison
  IntColumn get syncedAt => integer().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}
```

### 6.3 `sync_outbox` (النهائي)

```dart
@DataClassName('OutboxRow')
class SyncOutbox extends Table {
  IntColumn get seq => integer()();                    // device sequence, never reused (from sync_state)
  TextColumn get docType => text()();                  // sale, sale_return, shift, shift_close, customer_create, ...
  TextColumn get collection => text()();               // Firestore collection: sales, saleReturns, ...
  TextColumn get docId => text()();                    // ULID or deterministic id
  TextColumn get payloadJson => text()();              // canonical JSON (hash_v1)
  TextColumn get payloadHash => text()();
  TextColumn get prevHash => text()();                 // chain: hash of previous row ('' for the first)
  TextColumn get status => text()
      .withDefault(const Constant('pending'))();       // pending | in_flight | synced | poison | failed
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  IntColumn get nextAttemptAt => integer().nullable()();
  TextColumn get lastError => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get ackedAt => integer().nullable()();
  @override
  Set<Column> get primaryKey => {seq};
  @override
  List<Set<Column>> get uniqueKeys => [{collection, docId}];
}
```

- **مفيش `operation`.** كل صف = إنشاء مستند ثابت. الخطوات التانية مستندات جديدة (القسم 1.7).
- `status = failed` للخطأ الدائم (بيانات غلط)، و`poison` لنفس الـ id بمحتوى مختلف. الاتنين مبيوقفوش الطابور.
- `sync_state` فيه: `device_id`, `branch_id`, `invoice_prefix`, `next_seq`, `last_hash`, `ulid_last_ms`, `last_pull_at`, `member_session`.
- `sync_cursors(collection TEXT PK, updated_at INTEGER, doc_id TEXT)`.
- نسخة احتياطية من الصفوف اللي `status != synced` في ملف SQLite تاني (sync-strategy 8.6).

### 6.4 الـ migrations

- `schemaVersion` بيبدأ من 1 مع الـ schema ده. PR #1 لسه متدمجش، فمفيش داتا حقيقية محتاجة migration منه: الجداول بتتكتب من جديد على الشكل ده.
- كل تغيير بعد كده: migration step مكتوب + test بـ `drift_dev schema dump` و`SchemaVerifier`.
- عمود جديد لازم يبقى nullable أو ليه default، عشان الـ pull القديم يفضل شغال.

---

## 7. اللي كل سيستم هيضيفه فوق الـ Core (مش متصمم هنا)

| السيستم | الجداول (Firestore) | النوع | بيعتمد على |
|---|---|---|---|
| **Products** | `drafts` لو احتاج، `priceChangeLogs` | مرجعي / audit | كل القسم 3 جاهز |
| **Inventory** | `openingBalances`, `stockTransfers`, `transferReceipts`, `stockCounts` (+ `items`), `stockWaste`, `stockAlerts` | مستندات + projection | القسم 5 |
| **Receiving** | `purchases` (+ `items` subcollection), `purchaseVoids`, `purchaseReturns` | مستندات | المنتجات، الموردين، الدفتر |
| **POS** | `sales` (بنود ومدفوعات جوه)، `saleReturns`, `documentNumbers`, `heldCarts` (محلي بس) | مستندات | المنتجات، العملاء، الوردية، قاعدة التقريب |
| **Customers & Suppliers** | (الجداول نفسها في القسم 4) + `partyBalances` | مرجعي + projection | — |
| **Sync & Admin** | `devices` (+ `projection/state`), `syncDeadLetters`, `projectionFailures`, `auditLogs` (مستندات من الجهاز عبر `syncPush` + قيود إدارية من الـ Functions) | مستند / function | القسم 2 |
| **Cash drawer & Shifts** | `shifts`, `shiftCloses`, `cashMovements` | مستندات | الفروع، الموظفين |
| **Credit accounts** | `vouchers`, `accountEntries` | مستندات + مشتق | العملاء والموردين، `partyBalances` |
| **Expenses** | `expenseCategories`, `expenses` | مرجعي + مستندات | الوردية (لو اتدفع من الدرج) |
| **ETA e-invoice** | `eta/settings`, `etaDocuments` | function | snapshots الضريبة على سطور البيع |
| **Reports** | `dailySummaries/{branchId}_{yyyyMMdd}`, BigQuery export | projection | `businessDay` على كل مستند؛ `returnsCount`/`returnsTotal` تشمل الملغي (`voidsCount`/`voidsTotal`) والمرتجع الجزئي (`partialReturnsCount`/`partialReturnsTotal`) فلا تُخصم مرتين |

القواعد الإجبارية لأي جدول جديد: يبقى واحد من الأنواع التلاتة (1.6)، ULID، قرش، `*Milli`، snapshot لأي سعر أو اسم بيتطبع، `businessDay` على المستندات، ومفيش update بعد الرفع.

---

## 8. قرارات صاحب المشروع (2026-11-29)

| # | السؤال | القرار |
|---|---|---|
| 1 | الأسعار شاملة الضريبة؟ | **آه، شاملة.** ونسبة الضريبة إعداد عند التاجر يقدر يغيّره (`companies.defaultVatRateBp`)، وممكن صنف معيّن ياخد نسبة مختلفة (`products.vatRateBp`) |
| 2 | الكاشير يضيف **صنف جديد** offline؟ | **لأ في النسخة الأولى**، وممكن يتضاف بعدين. **العميل الجديد ينفع offline** (القسم 4.1) |
| 3 | المخزن الرئيسي؟ | **فرع من نوع مخزن** (`branches.kind = warehouse`). مفيش أماكن تخزين جوه الفرع في v1 |

## 9. اللي اتعدل في الملفات التانية

| الملف | التعديل |
|---|---|
| `tashil-erp.dbml` | `members.id` ULID و`uid` اختياري و`display_name`، `cashier_member_id` بدل `cashier_uid`، `branches.kind`، حقول الشركة الجديدة، `products.name_en` و`is_weighed` و`allow_negative_stock`، `stock_movements` (writer: function، `occurred_at`، `business_day`، `device_seq`، `source_type` الجديدة)، `customers/suppliers.balance` اتنقل لـ `party_balances` |
| `docs/decisions.md` | جديد: قايمة القرارات المقفولة (مطلوب في TAS2-55) |
| `README.md` | قسم "قواعد البيانات" كان بيوصف PR #1 القديم (كميات عشرية، مسلسل يومي، `currentStock`). اتعدل ليشاور على الوثيقة دي |
