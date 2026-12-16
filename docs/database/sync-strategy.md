# استراتيجية المزامنة — Tashil ERP (SUNMI ⇄ Firestore)

> الحالة: مقترح للمراجعة · التاريخ: 2026-11-26 · الأعمدة وجدول الـ outbox النهائيين في [`core-schema.md`](./core-schema.md) (القسم 1.6 و1.7 و6.3)
> مرتبطة بـ: [`multi-tenant-plan.md`](./multi-tenant-plan.md) و[`tashil-erp.dbml`](./tashil-erp.dbml)

## 0. المبدأ في سطرين

**الكاشير مبيلمسش غير SQLite (Drift) على الجهاز.** السحابة نسخة (replica)، وهي كمان المكان اللي بيتحسب فيه المخزون والأرصدة والملخصات اليومية.
**الإيصال اللي اتطبع نهائي.** السيرفر ممكن يعلّم على البيعة (بيع أكتر من الرصيد، جهاز ملغي، ساعة غلط)، لكنه **مبيرفضهاش ومبيغيّرش سعرها**.

الـ offline persistence بتاع Firestore مش هو بروتوكول المزامنة. هو بيحط كتابات الـ SDK في طابور ويعيدها بعدين، وده مش كفاية لـ POS:
- إعادة الكتابة ممكن تترفض من الـ Security Rules بعد ما الزبون مشي.
- جهازين ممكن يبيعوا آخر قطعة في نفس الوقت.
- الـ auto-id العشوائي مبيمنعش تكرار المحاولة.

الـ offline cache بتاع Firestore مناسب بس كـ **cache للقراءة** في شاشات الداشبورد.

---

## 1. تلات أنواع من البيانات

| النوع | أمثلة | الاتجاه | قاعدة التعارض |
|---|---|---|---|
| **بيانات مرجعية (Reference)** | المنتجات، الوحدات، الباركود، الأسعار، العملاء، الموردين، الفروع، الأعضاء وPIN hash، الأدوار، إعدادات الضريبة | سحابة ← جهاز | أحدث `revision` يكسب. الحذف tombstone (`deleted_at`)، مفيش حذف فعلي |
| **مستندات (Documents)** | الفواتير، المرتجعات، الورديات، إيداع وسحب الدرج، المصروفات، سندات القبض والصرف، التحويل، الجرد | جهاز ← سحابة | append-only. نفس الـ id بنفس المحتوى = نجاح. نفس الـ id بمحتوى مختلف = poison، ومبيتكتبش فوق الأصلي أبدًا |
| **Projections** | `stock_levels`، رصيد العميل والمورد، `daily_summaries`، `expected_cash` | السحابة بتحسب، الجهاز بيعمل cache | الجهاز ميكتبهاش أبدًا. المخزون المحلي = snapshot من السيرفر + اللي لسه مترفعش (القسم 5) |

`sale_items` و`sale_payments` جوه مستند الفاتورة: **فاتورة واحدة = رفع واحد = مفتاح منع تكرار واحد**. مبيتعملهمش sync كـ collections منفصلة.

---

## 2. اللي بيحصل وقت الدفع (Checkout)

كل ده في **local transaction واحدة** في Drift:

1. توليد الـ ULID بتاع الفاتورة، وحجز رقم الفاتورة المطبوع من عداد الجهاز: `{prefix}-{yyyyMMdd}-{seq}`.
2. كتابة الفاتورة بـ snapshot للاسم والوحدة والسعر والتكلفة والـ VAT وكود ETA وبيانات المشتري. **ساعة الجهاز بتتثبت على الفاتورة** (`device_time`)، ومبتتغيرش بوقت السيرفر بعدين.
3. كتابة حركات المخزون المحلية وأثر الدرج (البيع الكاش بس). **ممنوع** صف `cash_movements` من نوع sale.
4. إضافة صف واحد في الـ outbox: `device_id`، `seq` (رقم متسلسل للجهاز ميرجعش لورا)، `doc_type`، `doc_id` (الـ ULID)، `payload_hash`، `prev_hash`، `status = pending`.
5. Commit، وبعدين طباعة. ولو الطباعة فشلت، البيعة موجودة ويتعمل لها "إعادة طباعة"، مش بيعة جديدة.

> **تعديل على المقترح الأصلي:** المقترح بيقول "اطبع ثم commit". إحنا بنعمل commit الأول، لأن لو الجهاز فصل بعد الطباعة وقبل الـ commit، هيبقى فيه إيصال مطبوع في إيد الزبون ومش متسجل في أي حتة. أما الـ commit الأول، فأسوأ حالة إن البيعة متسجلة والإيصال محتاج إعادة طباعة. وفي الحالتين الكاشير مبياخدش التحكم غير بعد ما الاتنين يخلصوا.

### 2.1 رقم الفاتورة

- الـ `seq` **مبيرجعش لصفر كل يوم**. هو عداد واحد للجهاز طول عمره، والتاريخ في الرقم للقراءة بس. ده مهم: لو ساعة الجهاز رجعت ليوم فات وكان العداد بيبدأ من الأول كل يوم، كان رقم فاتورة قديم هيتكرر ويتحسب poison.
- الـ `prefix` بيتحجز من السيرفر وقت تفعيل الجهاز (`counters`)، ولو التطبيق اتمسح واتفعّل تاني، بياخد prefix جديد. فمستحيل رقم يتكرر بين جهازين أو بعد إعادة التثبيت.

### 2.2 الـ ids

- **كل مستند بيتعمل على الجهاز رقمه ULID** بيتولّد مرة واحدة جوه الـ local commit، وهو نفسه رقم المستند في Firestore ومفتاح منع التكرار. **أبدًا مش auto-id من Firestore.** التفاصيل في القسم 10.
- رقم الفاتورة المطبوع (`invoice_no`) ورقم المرتجع (`return_no`) أرقام للقراءة، وتفرّدهم محمي بـ `document_numbers` على السيرفر.

### 2.3 الـ hash

`payload_hash = SHA-256(canonical JSON)`. الـ canonical JSON: المفاتيح مترتبة، الأرقام integers بس (قروش و`*_milli`)، الوقت بصيغة ISO-8601 UTC بالمللي ثانية، ومن غير أي field السيرفر بيضيفه (`server_received_at`، `flags`). من غير التوحيد ده، نفس البيعة ممكن تطلع بـ hash مختلف وتتحسب poison غلط.

---

## 3. الرفع (Push)

- **worker في الخلفية** بيرفع الـ outbox بترتيب `seq` أول ما يلاقي نت، وبعد كل بيعة على طول، مش كل ساعة.
- الرفع بيتم عن طريق **callable Cloud Function `syncPush`**، مش كتابة مباشرة من الجهاز على Firestore. السبب إن السيرفر لازم يقارن الـ hash ويطبّق حركات المخزون في نفس الـ transaction، وده مينفعش يتعمل بالـ Security Rules. فالـ Rules بتمنع الجهاز يكتب أي مستند أو projection مباشرة.
- **تحسين:** الطلب الواحد بياخد batch مرتب لحد 20 مستند بدل مستند واحد، والسيرفر بيعالجهم بالترتيب وبيرد بنتيجة لكل `seq`. ده بيقلل عدد استدعاءات الـ Functions وبيسرّع الرفع بعد انقطاع طويل.

### 3.1 الـ transaction على السيرفر (لكل مستند)

```
read  companies/{cid}/{collection}/{docId}
verify: sha256(canonical(body)) == hash   // else reject as client bug, nothing stored
if not exists:
    claim document_numbers/{invoice_no}      // already taken by another id → flag duplicate_number
    create document + server_received_at + flags
    → ACK(seq, "created")
// projections (stock, balances, summaries) are NOT in this transaction: see section 11
elif stored.payload_hash == hash:
    → ACK(seq, "duplicate")            // retry of something already stored
else:
    write sync_dead_letters/{deviceId}_{seq} (incoming body + hash)
    → CONFLICT(seq)                    // history is never overwritten
```

- الجهاز بيعلّم الـ `seq` إنه **synced بس بعد الـ ACK**. الصف بيفضل موجود في الـ outbox لحد compaction بعدين.
- **timeout ومش عارف النتيجة = إعادة محاولة لنفس الـ seq**، مش بيعة جديدة. الـ hash بيضمن إن ده آمن.
- **تحسين:** لو حصل CONFLICT، الجهاز **مبيوقفش الطابور كله**. بيعلّم الصف `poison`، يكمل في اللي بعده، ويبعت تنبيه للدعم. لو وقفنا الطابور عشان مستند واحد، كل مبيعات الجهاز اللي بعده هتقف معاه.
- اللي ممكن الـ Function تعمله `flags` على البيعة من غير ما ترفضها: `oversold` (المخزون بقى بالسالب)، `device_revoked`، `clock_skew`، `price_below_cost`. كل flag بيعمل صف في `stock_alerts` أو `audit_logs` عشان مدير الفرع يشوفه.
- الـ transaction دي بتلمس مستندين بس، والاتنين رقمهم فريد (المستند نفسه وحجز الرقم المطبوع)، فمفيهاش contention تقريبًا. كل الـ projections (المخزون، الأرصدة، الملخصات، `expected_cash`) بتتعمل بعدين في الـ projector (القسم 11).

### 3.2 الجهاز الملغي (revoked)

- الإلغاء **بيتراجع على السيرفر وقت الرفع**، والجهاز هيفضل يبيع لحد ما يعمل sync. وده متوقع.
- **تحسين:** لما الأدمن يلغي جهاز، السيرفر بيسجّل `revoked_at`. المبيعات اللي `device_time` بتاعها **قبل** `revoked_at` بتتقبل عادي. واللي **بعده** بتتقبل كمان، لأن الإيصال اتطبع، لكن بـ flag `device_revoked` وتتحط في مراجعة. وحساب الجهاز في Auth **مبيتقفلش غير بعد ما الطابور يفضى** (`outboxDrainedAt >= revokedAt` عبر `syncPush` بـ `remainingPendingCount == 0`) أو بعد مهلة **72 ساعة** (`disableRevokedDevicesAuth` كل 15 دقيقة)، مع تسجيل قيد `device.auth_disabled` في `auditLogs` وضبط `authDisabledAt` و`authDisabledReason`. لو قفلنا الحساب على طول، المبيعات الشرعية اللي اتعملت قبل الإلغاء ومترفعتش هتتحبس على الجهاز.
- **ملاحظة لإعادة التفعيل مستقبلاً:** لا يوجد مسار إعادة تفعيل (reactivation) في v1؛ إذا أُضيف لاحقاً يجب مسح `authDisabledAt` و`authDisabledReason` و`outboxDrainedAt` وإعادة تفعيل حساب `device_<did>` في Firebase Auth حتى لا يتخطّاه الـ sweeper كـ `already_disabled` عند أي إلغاء تالٍ.
- لو الجهاز اتسرق فعلًا، الأدمن يقدر يختار "قفل فوري" ويقبل إن المبيعات اللي مترفعتش تضيع، والقرار ده بيتسجل في `audit_logs`.

### 3.3 قفل الوردية

- قفل الوردية بيحاول يرفع الـ outbox الأول. **لو مفيش نت، الوردية بتتقفل محليًا** وتتعلّم `sync_state = pending_sync`. لو منعنا الكاشير يقفل لحد ما السحابة ترد، ممكن ليلة مبيعات كاملة تضيع بسبب router عمل restart.
- السيرفر بيحسب `expected_cash` لما كل مستندات الوردية توصل، ولو الفرق اتغير عن اللي اتحسب على الجهاز بيعمل flag.

---

## 4. السحب (Pull) للبيانات المرجعية

- **cursor لكل collection**، مش `last_pulled_at` واحد للجهاز: `(updated_at, doc_id)`. الـ `doc_id` بيفك التعادل لما مستندين يبقوا بنفس الوقت.
- كل مستند مرجعي لازم يبقى فيه: `updated_at` (إجباري، server time)، `revision` (integer بيزيد مع كل تعديل)، `deleted_at` (tombstone). من غير tombstone، منتج اتمسح من الداشبورد هيرجع تاني من cache الجهاز، أو مع أول full reload.
- **تحسين (overlap window):** الـ server timestamps مش دايمًا بتوصل بنفس ترتيب الـ commit. لو كتابة وقتها أقدم شوية عملت commit بعد ما الـ cursor عدّاها، هتضيع. عشان كده كل pull بيبدأ من `cursor − 2 دقيقة`، والمكرر بيتفلتر بالـ `revision` (لو اللي عندي نفس الـ revision أو أحدث، بتجاهل).
- **full snapshot** كل ليلة، أو لما الجهاز يلاقي فجوة في الـ revisions، بيصلّح أي cursor بايظ.
- تحديث الكتالوج بيتطبق والكاشير شغال، لكن **مبيغيّرش أي سطر في الفاتورة المفتوحة**، لأن السطور دي واخدة snapshot للسعر خلاص.
- **التعديل على البيانات المرجعية** (من الداشبورد) بيتم عن طريق callable `upsertMaster` اللي بيزوّد `revision` ويحط `updated_at`. فالـ client مبيكتبش على Firestore مباشرة في أي حالة. ده بيبسّط الـ Security Rules لـ "قراءة بس" للـ clients.

---

## 5. المخزون لما جهازين يبقوا offline

- **مفيش lock لآخر قطعة بين الأجهزة.** الحجز المسبق محتاج round trip للسيرفر، يعني مش offline.
- **الافتراضي للمحل:** البيعتين بيتقبلوا، والسيرفر بيطبّق الحركتين، والكمية ممكن تبقى بالسالب، وبيطلع تنبيه (`stock_alerts`) لمدير الفرع. البديل إن كل جهاز ياخد حصة من الكمية ("الجهاز ده يبيع 4 بس من الصنف ده")، وده بيمنع البيع الزيادة، لكنه بيعمل نقص مش حقيقي في المخزون ومحتاج تحويلات بين الأجهزة.
- **الكمية المتاحة على الجهاز:**

```
available = snapshot.quantity_milli
          − (مبيعات الجهاز اللي seq بتاعها > snapshot.last_seq_by_device[thisDevice])
          + (دخول الجهاز اللي seq بتاعه > نفس الرقم)
```

- **تحسين:** المقترح الأصلي بيقول "اطرح اللي لسه مترفعش". المشكلة إن الـ ACK مش معناه إن المخزون اتحدّث (الـ projection بيحصل بعد الـ ACK)، فبيعة ممكن تتطرح مرتين أو متتطرحش خالص. الحل إن كل مستند `stock_levels` شايل `last_seq_by_device`، والـ projector بيطبّق مبيعات كل جهاز **بالترتيب** (القسم 11.4). فلو الرقم ده للجهاز = 40، يبقى كل مبيعاته اللي فيها الصنف ده لحد seq 40 جوه الرصيد، وكل اللي بعدها لأ. والجهاز بيطرح اللي بعدها بس.
- سحب `stock_levels` جديد **مبيمسحش** المبيعات اللي مترفعتش. بيعمل rebase عليها، مش replace.

### 5.1 التحويل بين الفروع

- التحويل ليه **رجلين مربوطين بنفس `transfer_id`**: `TRANSFER_OUT` في الفرع المرسل وقت الإرسال، و`TRANSFER_IN` في الفرع المستلم وقت الاستلام بالكمية اللي وصلت فعلًا.
- **اختلاف بسيط مع المقترح:** المقترح بيقول الحركتين في server transaction واحدة. ده صح لو التحويل فوري، لكن في الواقع البضاعة بتبقى "في الطريق" ساعات أو أيام، والاستلام ممكن يبقى ناقص. عشان كده الرجلين بيتعملوا في وقتين، والبضاعة اللي في الطريق ظاهرة في `stock_transfers` (`status = sent`)، والفرق بين المرسل والمستلم بيفضل ظاهر.
- مهم: **مفيش رجل لوحدها بتتعمل sync من غير مستند التحويل.** الجهاز بيرفع `stock_transfers` كمستند، والـ Function هي اللي بتعمل الحركات.

---

## 6. الدخول من غير نت والأجهزة الملغية

- الـ PIN hashes بتنزل مع الأعضاء، فالدخول من غير نت شغال.
- الكاشير اللي اتوقف هيفضل شغال لحد آخر pull ناجح. **الحد الأقصى:** لو الجهاز معملش pull من أكتر من `max_offline_hours` (افتراضي 24 ساعة، بيتظبط لكل شركة)، يقدر يكمل بيع في الوردية المفتوحة، **لكن ميقدرش يفتح وردية جديدة**.
- إلغاء الجهاز نفسه ليه نفس التأخير، وده متغطي في القسم 3.2.

---

## 7. اللي بيفضل online

- إرسال ETA، تعديل الأدوار، حدود الباقة، حذف أي بيانات مرجعية: كلهم online.
- **الإيصال التجاري بيتطبع فورًا.** `eta_documents` طابور تاني بيبدأ **بعد** ما الفاتورة تاخد ACK. إعادة المحاولات بتبقى هناك، والـ payload الموقّع متخزن على المستند. والبيع مبيتعطلش أبدًا مستني مصلحة الضرائب.
- **تحسين:** الإيصال الإلكتروني ليه مدة لازم يتبعت فيها لمصلحة الضرائب. فالجهاز اللي بيفضل offline فترة طويلة بيعمل تنبيه في الداشبورد قبل ما المدة دي تخلص. (المدة بالظبط محتاجة نتأكد منها من مواصفات ETA للـ e-receipt قبل التنفيذ.)

---

## 8. قواعد بتحافظ على صحة الحسابات

1. **الجهاز بيكتب مستندات. الـ Cloud Functions بتكتب projections.** الـ Security Rules بترفض أي كتابة من الـ client على `stock_levels` والأرصدة و`daily_summaries`، وفعليًا على كل Firestore، لأن الكتابة كلها بقت عن طريق `syncPush` و`upsertMaster`.
2. **وقت البيزنس هو وقت الجهاز المطبوع على الإيصال.** `server_received_at` للتأخير ومراجعة الغش بس.
3. **تحسين (ساعة الجهاز):** مع كل sync، الجهاز بيبعت ساعته والسيرفر بيحسب الفرق ويحفظه في `devices.clock_offset_ms`. لو الفرق أكبر من 5 دقايق، البيعة بتاخد flag `clock_skew` والجهاز بيعرض تحذير للكاشير. وفي `daily_summaries` البيعة أو المرتجع/الإلغاء بيتحسب كل مستند منها على يوم `device_time` الخاص به بتوقيت الشركة (`Africa/Cairo`)، وليس على يوم الفاتورة الأصلية.
4. **الترتيب بين الأجهزة مش مهم لأرقام الفواتير.** كل جهاز ليه تسلسل خاص بيه. السيرفر يقدر يحط ترتيب استلام للتقارير من غير ما يغيّر أي رقم.
5. **الكمية integer بأصغر وحدة**، زي القروش بالظبط. الكسور في سجل المزامنة مينفعش تتعاد بأمان.
6. **لو الجهاز باظ والـ outbox مترفعش، المبيعات دي موجودة على الجهاز ده بس.** عشان كده الرفع بعد كل بيعة، والتطبيق ميتمسحش مع الـ logout.
   - **تحسين:** نسخة من الـ outbox اللي مترفعش بتتكتب كمان في ملف SQLite تاني على storage الجهاز (backup file)، عشان لو قاعدة البيانات الأساسية باظت يبقى فيه مصدر نسترجع منه.
7. **الـ outbox compaction:** الصفوف اللي اتعملها ACK بتتمسح بعد 30 يوم، وبعد ما الـ full snapshot يأكد إن المستندات وصلت.

---

## 9. اللي اتغير في الخطة والـ DBML بسبب الوثيقة دي

| المكان | التغيير |
|---|---|
| كل المستندات (sales, sale_returns, shifts, cash_movements, expenses, vouchers, stock_transfers, stock_counts, purchases) | `device_seq` و`payload_hash` و`server_received_at` و`flags` |
| `sales`, `sale_returns` | رقم المستند ULID، و`invoice_no`/`return_no` رقم مطبوع بعداد مبيرجعش لصفر، و`device_time` بدل `date` |
| كل البيانات المرجعية | `revision` و`deleted_at` (tombstone) و`updated_at` إجباري |
| `stock_levels` | `revision` و`last_seq_by_device` |
| `shifts` | `sync_state = synced | pending_sync` |
| `devices` | `revoked_at`، `last_acked_seq`، `last_chain_hash`، `clock_offset_ms`، `last_pull_at`، `sync_cursors` بـ `(updated_at, doc_id)` |
| `companies` | `max_offline_hours` |
| جداول جديدة | `document_numbers` (حماية تفرّد الرقم المطبوع)، `sync_dead_letters` (المستندات اللي جت بنفس الـ id ومحتوى مختلف)، `stock_alerts` (بيع بالسالب وتنبيهات المدير) |
| Security Rules | الـ clients بيقروا بس. الكتابة كلها عن طريق `syncPush` و`upsertMaster` |

---

## 10. مفتاح منع التكرار (Idempotency key)

### 10.1 القرار

**ULID بيتولّد مرة واحدة على الجهاز، وهو نفسه رقم المستند في Firestore.** ده هو مفتاح منع التكرار. نفس الفكرة اللي بتستخدمها APIs الدفع (Stripe وغيرها): المفتاح بيتولّد مرة، بيتحفظ قبل أول محاولة، وبيتعاد استخدامه في كل محاولة، لكن متكيّفة على Firestore وشغل offline.

| الخاصية | ULID | UUID v7 | UUID v4 |
|---|---|---|---|
| الحجم | 128 bit (48 وقت بالمللي + 80 عشوائي) | 128 bit (48 وقت + 74 عشوائي فعليًا) | 128 bit (أغلبه عشوائي) |
| شكل النص | 26 حرف Crockford Base32 | 36 حرف UUID | 36 حرف UUID |
| بيترتب بالوقت | آه | آه | لأ |
| ينفع document id في Firestore | آه | آه | آه |
| احتمال التكرار | مهمل | مهمل | مهمل |
| ترتيب الفهرس | كويس | كويس | ضعيف (عشوائي) |

**ليه ULID:** أقصر، من غير شرط (-)، آمن في الـ URL، وموجود في Dart (فيه أكتر من package، ونختار واحدة وقت التنفيذ بتدعم الـ monotonic). UUID v7 بيبقى أحسن بس لو الـ stack كله شغال بـ UUID قياسي. والاتنين أحسن من UUID v4 في الكتابة والـ logs.

**ليه مش `device_id + local_seq` لوحدهم:** لو الجهاز اتعمله reset، العداد ممكن يبدأ من الأول. عشان كده الـ seq بنستخدمه للترتيب واكتشاف الفجوات، مش كمفتاح.

شروط Firestore متحققة: UTF-8، أقل بكتير من 1,500 byte، من غير `/`، ومش بالشكل المحجوز `__.*__`. وعدد الكتابات من كل جهاز قليل، فبداية الـ ULID بالوقت مش بتعمل hotspot.

### 10.2 قواعد التوليد

1. **يتولّد مرة واحدة بالظبط، وقت الـ local commit**، في نفس الـ SQLite transaction اللي بتكتب البيعة وحركات المخزون وأثر الدرج وصف الـ outbox، وده قبل الطباعة.
2. **يتحفظ في الـ outbox مع `payload_hash`** (SHA-256 لـ canonical JSON).
3. **ميتولدش تاني أبدًا في إعادة المحاولة.** نفس المفتاح لحد ما السيرفر يرد بـ ACK.
4. **يتستخدم مباشرة كرقم المستند:** `companies/{cid}/sales/{ulid}`، ونفس الشكل لأي مستند بيتعمل على الجهاز.
5. **المستندات المرتبطة** (البيعة وبنودها ومدفوعاتها) **جوه مستند البيعة**، فالـ outbox item والـ server transaction بيبقوا atomic. حركات المخزون والقيود **مبيترفعوش من الجهاز أصلًا**: السيرفر بيشتقهم من البنود بأرقام ثابتة (`SALE_{saleId}_{lineNo}`)، فمش محتاجين ULID خاص بيهم.

### 10.3 التحقق على السيرفر

في transaction على رقم المستند:
- **المستند مش موجود:** يتعمل، وتتطبق الآثار (المخزون، حجز الرقم المطبوع، …).
- **موجود والـ hash متطابق:** نجاح من غير ما يحصل حاجة (ACK, no-op).
- **موجود والـ hash مختلف:** poison، ويروح dead-letter. التاريخ المالي مبيتكتبش فوقه أبدًا.
- الكتابة مقبولة بس من جهاز مصرّح بيه، وشكل الـ id لازم يبقى ULID سليم: `^[0-9A-HJKMNP-TV-Z]{26}$`. الفحص ده بيحصل في `syncPush` لأن الأجهزة مبتكتبش في Firestore مباشرة.

### 10.4 حالات خاصة

| الحالة | اللي بيحصل |
|---|---|
| الساعة اتأخرت أو رجعت لورا | الجزء العشوائي بيحافظ على التفرّد. الـ monotonic factory بيكمل من آخر وقت. الترتيب ممكن يبقى غلط شوية، لكن الصحة مش بتتأثر |
| reset أو إعادة تثبيت | احتمال التكرار لسه مهمل. الخطر الحقيقي إن الـ outbox اللي مترفعش يضيع، وعشان كده الرفع بعد كل بيعة |
| فشل في النص | صف الـ outbox والمفتاح بيفضلوا لحد الـ ACK، وإعادة المحاولة آمنة |
| نفس المفتاح ومحتوى مختلف | bug في الـ client. بيترفض ويروح dead-letter |

### 10.5 مثال Dart

```dart
import 'dart:convert';
import 'package:crypto/crypto.dart';
// ULID package to be chosen at implementation time (must support monotonic generation).

// Inside the Drift transaction at checkout commit:
final saleId = ulidFactory.next();                 // persisted monotonic factory, see 10.6
final body = buildSalePayload(saleId, invoiceNo, ...);
final payloadHash = sha256.convert(utf8.encode(canonicalJson(body))).toString();
final prevHash = await outbox.lastHash();
await outbox.insert(
  seq: await deviceSeq.next(),
  docType: 'sale', docId: saleId,
  payload: body, payloadHash: payloadHash, prevHash: prevHash,
  status: 'pending',
);
// After commit: print. invoice_no (e.g. A7-20261126-000123) is what the customer sees.
```

### 10.6 تحسينات زيادة على المقترح

1. **الـ monotonic factory لازم يبقى محفوظ في الداتابيز، مش في الذاكرة بس.** أغلب مكتبات ULID بتعمل monotonic جوه نفس الـ process. لو التطبيق اتقفل والساعة رجعت لورا، ممكن يطلع ULID أصغر من آخر واحد. الحل: نحفظ آخر timestamp في Drift، وناخد `max(now, last_ts)`.
2. **canonical JSON بشكل محدد ومتسجل (`hash_v1`):** المفاتيح مترتبة، integers بس، الوقت ISO-8601 UTC بالمللي، ومن غير المسافات. أقرب معيار ليه RFC 8785 (JCS). ورقم النسخة متخزن مع المستند، فلو غيرنا الشكل بعدين، المستندات القديمة بتتحسب بنسختها.
3. **السيرفر بيعيد حساب الـ hash من الـ body** ويقارنه باللي جاي من الجهاز. لو مختلفين، يبقى bug في الجهاز أو المستند اتلعب فيه في الطريق، فبيترفض من غير ما يتخزن (ودي الحالة الوحيدة اللي بيترفض فيها رفع، وده مش رفض للبيعة، ده رفض لنسخة بايظة منها).
4. **سلسلة hash لكل جهاز (tamper-evident):** كل صف في الـ outbox شايل `prev_hash` = hash الصف اللي قبله. السيرفر بيحفظ `devices.last_chain_hash`، ولو السلسلة اتقطعت، يبقى فيه صفوف اتمسحت من الجهاز. ده بيقفل باب غش معروف في الـ POS: إن حد يبيع ويمسح البيعة من الجهاز قبل الـ sync.
5. **اكتشاف الفجوات بالـ seq:** السيرفر بيحفظ `last_acked_seq`، ولو وصله seq أكبر من اللي بعده على طول بيعمل تنبيه. الـ seq هنا للترتيب والمراقبة، والـ ULID للتفرّد.
6. **حماية الرقم المطبوع:** الـ ULID بيمنع تكرار المستند، لكنه مش بيمنع إن فاتورتين مختلفتين ياخدوا نفس `invoice_no` (مثلا لو قاعدة بيانات الجهاز اترجعت من backup قديم). عشان كده السيرفر بيحجز `document_numbers/{invoice_no}` في نفس الـ transaction. ولو الرقم محجوز لمستند تاني، البيعة **بتتقبل** (لأنها اتطبعت) بـ flag `duplicate_number` وتنبيه للدعم.
7. **فحص منطقي بين الـ ULID والوقت:** الـ timestamp اللي جوه الـ ULID المفروض يبقى قريب من `device_time`. لو الفرق كبير، بيتعمل flag `clock_skew`، وده بيساعد في اكتشاف تلاعب في ساعة الجهاز.

---

## 11. إعادة المحاولة في Firestore transactions

### 11.1 الخلاصة

**الـ transaction بتاعة البيعة صغيرة جدًا، وإعادة المحاولة الطويلة مكانها الـ outbox worker، مش جوه الـ transaction.** وبما إن رقم مستند البيعة هو الـ ULID والـ hash متخزن، أي إعادة محاولة (من Firestore نفسه أو من الـ outbox) مستحيل تطبّق البيعة مرتين، لا على المخزون ولا على الدرج. أسوأ حالة إن المزامنة تتأخر، لكن الحسابات مبتبوظش.

### 11.2 الـ SDKs بتعمل إيه (اتأكدت منه من مستندات Firebase)

| الحاجة | المصدر الرسمي بيقول | ملاحظة على المقترح |
|---|---|---|
| الـ concurrency في SDKs الموبايل والويب | دايمًا optimistic، مهما كان إعداد القاعدة | ✅ مطابق |
| الـ concurrency في مكتبات السيرفر (Node وغيره) | بتتبع إعداد القاعدة. الافتراضي في Standard edition هو `PESSIMISTIC`، وفي Enterprise هو `OPTIMISTIC`، والإعداد بيتغير بـ `gcloud firestore databases update --concurrency-mode` | ✅ مطابق |
| إعادة المحاولة التلقائية | المكتبات بتعيد الـ transaction لوحدها لما يحصل contention، "عدد محدود من المرات"، وبعدين بترجع `ABORTED: Too much contention on these documents` | ⚠️ رقم الـ 5 محاولات الافتراضي **مش مكتوب** في الصفحات اللي قريتها. الـ API فيه `maxAttempts` في `TransactionOptions`، ولازم نتأكد من القيمة الافتراضية في الـ SDK اللي هنستخدمه بالظبط |
| الـ transaction والجهاز offline | "Transactions will fail when the client is offline" | ✅ مطابق، وده سبب تاني إن البيع مبيعتمدش على transaction من الجهاز |
| مدة الـ transaction | 270 ثانية، و60 ثانية لو مفيش نشاط | ✅ مطابق |
| مدة الـ lock | 20 ثانية، وبعدها Firestore بيفك الـ lock والـ transaction بتفشل | ✅ مطابق |
| حجم الطلب | 10 MiB، وحجم الـ transaction بيتحسب بالمستندات والـ index entries اللي بتتعدل | ✅ مطابق |
| القراءة قبل الكتابة | كل القراءات لازم تبقى قبل أي كتابة | ✅ مطابق |
| الـ transaction function ممكن تشتغل أكتر من مرة | ومفروض متغيرش أي state برا الـ transaction | ✅ مطابق: ممنوع طباعة أو API خارجي أو increment برا الـ transaction جوه الـ function |
| أنواع الأخطاء اللي بتتعاد (`UNAVAILABLE` و`DEADLINE_EXCEEDED` و`INTERNAL` و`CANCELLED`) | مش مكتوبة بالتفصيل في الصفحات اللي قريتها | ⚠️ منطقية، لكن نتأكد منها من كود الـ SDK وقت التنفيذ |
| إعادة تشغيل Cloud Function (2nd gen) لما `retry` يبقى مفعّل | لحد 24 ساعة، والانتظار بين المحاولات بيزيد من 10 لـ 600 ثانية. والـ function لازم تبقى idempotent، ويُفضّل تستخدم الـ event ID أو تسجّل إن الحدث اتعالج | ✅ مطابق |

### 11.3 الاستراتيجية في Tashil

1. **transaction الرفع (`syncPush`) صغيرة:** بتقرا المستند، ولو مش موجود بتكتبه وتحجز الرقم المطبوع، ولو موجود بنفس الـ hash بترجع نجاح، ولو بـ hash مختلف بتكتب dead-letter. **مفيش `stock_levels` ولا أرصدة ولا ملخصات جواها.** ده تعديل على اللي كان مكتوب في النسخة الأولى من الوثيقة دي، اللي كانت بتحدّث المخزون في نفس الـ transaction.
2. **الإعادة القصيرة على Firestore:** الإعادة التلقائية في الـ SDK كفاية للـ contention العادي في محل. ولو ظهر `ABORTED` كتير، نزوّد `maxAttempts` شوية (مثلا 8 لـ 10) في الـ Admin SDK، لكن من غير مبالغة، لأن الانتظار الطويل مكانه الـ outbox.
3. **الإعادة الطويلة على الـ outbox worker:**
   - لو الـ transaction فشلت في الآخر بخطأ مؤقت، صف الـ outbox بيفضل `pending` (أو `retry_later`).
   - backoff أُسّي مع jitter في الـ worker: يبدأ من 1 لـ 2 ثانية، وأقصاه 5 دقايق.
   - **يفضل يحاول ساعات أو أيام.** الإيصال اللي اتطبع لازم يوصل في الآخر.
   - **مبيعملش ULID جديد أبدًا.**
4. **تصنيف الأخطاء:**

| النوع | الأمثلة | اللي بيحصل |
|---|---|---|
| مؤقت | `ABORTED`، `UNAVAILABLE`، `DEADLINE_EXCEEDED`، `INTERNAL`، مفيش نت، timeout | يتعاد من الـ outbox بعدين |
| دائم | permission denied، بيانات غلط، المستند أكبر من الحد، الـ hash مش مطابق للـ body | dead-letter على الجهاز + تنبيه. **البيعة نفسها بتفضل على الجهاز ومتسجلة**، والدعم بيصلّحها |
| نفس الـ ULID بمحتوى مختلف | `CONFLICT` من `syncPush` | poison. مبيتعادش، ويتعرض على الأدمن، والطابور بيكمل |
| الجهاز ملغي أو الـ token خلص | `unauthenticated` | يتعاد بعد refresh للـ token. ولو الحساب مقفول، الطابور بيقف ويظهر تنبيه "الجهاز محتاج إعادة تفعيل" من غير ما حاجة تتمسح |

### 11.4 الـ projector (المخزون والأرصدة والملخصات)

ده تحسين على المقترح: مش بس trigger idempotent، لكن trigger **بيطبّق مستندات كل جهاز بالترتيب**.

- trigger على إنشاء أي مستند (`onDocumentCreated`) مع `retry: true`.
- **منع التطبيق مرتين:** كل جهاز ليه مستند `devices/{id}/projection/state` فيه `applied_seq`. الـ trigger بيفتح transaction: لو `seq <= applied_seq` يبقى المستند اتطبق قبل كده ويخرج. لو `seq == applied_seq + 1` بيطبّقه ويطبّق أي مستندات بعده كانت مستنية. لو أكبر من كده بيحطه في `pending` ويخرج (الـ seq اللي ناقص هيوصل ويسحبه).
- **ليه بالترتيب:** عشان `stock_levels.last_seq_by_device` يبقى صح (القسم 5). لو مبيعات نفس الجهاز اتطبقت مش بالترتيب، الجهاز هيحسب الكمية المتاحة غلط.
- **الـ contention:** الـ transaction دي بتلمس مستند الـ state بتاع الجهاز (محدش غيره بيكتب فيه) ومستندات `stock_levels` للأصناف اللي في البيعة بس. لو صنف عليه ضغط من أجهزة كتير، الـ trigger هو اللي بيستنى ويعيد، مش الكاشير ولا الـ outbox.
- **الأرقام المشتقة** (حركات المخزون والقيود) رقمها ثابت من مصدرها (`SALE_{saleId}_{lineNo}`)، فحتى لو الحماية اللي فوق فشلت، الكتابة التانية بتلاقي نفس المستند.
- **`daily_summaries` والعدادات:** بتتحدّث بـ `FieldValue.increment` جوه نفس transaction الـ projector، فبتاخد نفس الحماية من التطبيق مرتين. ولو صنف أو ملخص بقى عليه ضغط فعلًا، نقسّمه على أكتر من مستند (sharded counters) ونجمعهم وقت القراءة.
- **الإصلاح:** الـ projections كلها ممكن تتعاد من الصفر من المستندات (rebuild job)، فلو حصل أي غلط في trigger، بنعيد البناء من غير ما نلمس أي مستند مالي.

### 11.5 لما الأجهزة كلها ترجع للنت مرة واحدة

لو النت قطع عن الفرع كله ورجع، كل الأجهزة هترفع في نفس اللحظة. عشان كده:
- الـ worker بيستنى وقت عشوائي صغير (0 لـ 10 ثواني) قبل أول رفع بعد رجوع النت.
- `syncPush` بيرفع batches بالترتيب، والـ projector بيمتص الضغط على `stock_levels` بالإعادة بتاعته، فالكاشير مبيحسش بحاجة.

مصادر القسم ده: [Transaction serializability and isolation](https://firebase.google.com/docs/firestore/transaction-data-contention)، [Transactions and batched writes](https://firebase.google.com/docs/firestore/manage-data/transactions)، [Quotas and limits](https://firebase.google.com/docs/firestore/quotas)، [Retry asynchronous functions](https://firebase.google.com/docs/functions/retries).

---

## 12. حدود إعادة التشغيل في Cloud Functions

### 12.1 الخلاصة

الـ projector (القسم 11.4) بيبقى 2nd-gen `onDocumentCreated` مع `retry: true`، وidempotent بالـ ULID والـ `seq`. **لكن إحنا مبنعتمدش على الـ 24 ساعة بتاعة المنصة لوحدها:** فيه **sweeper** بيشتغل كل شوية ويكمّل أي حاجة اتأخرت، فلو trigger وقع خالص، الحسابات بتتصلّح برضو.

### 12.2 الحقايق (اتأكدت منها من مستندات Firebase)

| الحاجة | المصدر الرسمي | ملاحظة على المقترح |
|---|---|---|
| التسليم | "at-least-once"، والحدث الواحد ممكن يشغّل الـ function أكتر من مرة | ✅ |
| الترتيب | "Ordering is not guaranteed" في Firestore triggers | ✅ وده سبب إن الـ projector عندنا بيرتب بنفسه بالـ `seq` |
| إعادة التشغيل افتراضيًا | مقفولة، ولازم تتفعّل | ✅ |
| مدة الإعادة | 2nd gen: 24 ساعة. 1st gen: 7 أيام | ✅ |
| الانتظار بين المحاولات | أُسّي من 10 لـ 600 ثانية | ✅ |
| أقصى عدد محاولات | مفيش. والتحكم في العدد أو dead-letter topic بيتطلب Pub/Sub subscription قدام HTTP function | ✅ |
| السياسة دي على الـ functions القديمة | بتتطبق على الـ functions أول ما تتعمل deploy، ومش بأثر رجعي على اللي اتعملت قبل 20 أبريل 2023 | ✅ تقريبًا |
| مدة التشغيل | 540 ثانية للـ event-driven، و60 دقيقة لـ HTTP في 2nd gen | ✅ |
| حجم الحدث | **512 KB لأحداث Eventarc** (2nd gen)، و10 MB للأحداث القديمة | ⚠️ المقترح قال 10 MB. في 2nd gen الحد 512 KB، وده مهم لأن trigger الـ Firestore بيحمل المستند. فاتورة POS عادية أصغر من كده بكتير، لكن إذن استلام كبير لو كان كله في مستند واحد كان ممكن يعدّي الحد، وده سبب تاني إن بنوده subcollection |
| الذاكرة | الحد الأقصى في 2nd gen **32 GiB** | ⚠️ المقترح قال 16 GiB. مش فارقة معانا، الـ projector محتاج أقل بكتير |
| الـ concurrency والقيمة الافتراضية لـ timeout | مش مكتوبين في صفحة الحدود | ⚠️ نتأكد منهم وقت الإعداد |
| حذف الأحداث القديمة | المستندات بتنصح بتجاهل الأحداث الأقدم من وقت معين، والمثال بيستخدم `event.timestamp`. في 2nd gen الـ CloudEvent فيه `event.time` | ⚠️ نتأكد من اسم الحقل حسب نسخة `firebase-functions` |
| خطأ دائم | ممكن الـ function تفضل في loop من الإعادة لحد ما المدة تخلص | ✅ وده سبب التصنيف تحت |

### 12.3 اللي متفق عليه مع المقترح

- `retry: true` على كل trigger بيعمل projections.
- **منع التطبيق مرتين** بالـ ULID: عندنا بقى أقوى شوية، لأن الحماية في `devices/{id}/projection/state.applied_seq` جوه نفس الـ transaction اللي بتطبّق، وكمان الأرقام المشتقة ثابتة.
- **تصنيف الأخطاء:** المؤقت (contention، timeout، `UNAVAILABLE`) → `throw` فالمنصة تعيد. الدائم (بيانات غلط، validation) → يتسجل في `projection_failures` وترجع الـ function نجاح عشان الإعادة تقف.
- الـ function قصيرة: مخزون، أرصدة، ملخص يومي، وإدخال في طابور ETA. ومفيش API خارجي جواها (ETA ليه worker خاص بيه).
- مراقبة عدد التشغيلات ونسبة الأخطاء. لو الإعادة كتير، يبقى يا إما contention يا إما bug مش متصنف صح.

### 12.4 اللي اختلفت فيه أو حسّنته

1. **مش بنرمي الأحداث القديمة.** المقترح بيقول تجاهل أي حدث أقدم من ساعة أو اتنين. ده خطر عندنا، لأن الحدث اللي بيترمي معناه إن البيعة **مش هتتخصم من المخزون أبدًا**. فبدل ما نرميه، بنسجله في `projection_failures` ونرجع نجاح. والـ sweeper هو اللي بيكمّله. يعني نفس الهدف (الـ function متفضلش تعيد 24 ساعة على bug)، من غير ما نخسر أي حركة.
2. **sweeper (scheduled function كل 5 دقايق):**
   - بيدوّر على الأجهزة اللي عندها `pending_projection` بقاله أكتر من 10 دقايق، ويجيب المستند الناقص بـ `device_seq` ويطبّقه.
   - بيعيد تشغيل صفوف `projection_failures` بعد ما الـ bug يتصلّح.
   - بيقارن عدد المستندات اللي اتعملها ACK بالـ `applied_seq` لكل جهاز، ولو فيه فرق قديم بيعمل تنبيه.
   - كده الـ 24 ساعة بتاعة المنصة مبقتش مهمة: أي حاجة وقعت بتتصلّح في خلال دقايق.
3. **الـ rebuild:** job يدوي بيعيد بناء `stock_levels` والأرصدة والملخصات لفرع أو لشركة من المستندات من الأول. ده العلاج النهائي لأي bug في الـ projector، ومن غير ما نلمس أي مستند مالي.
4. **trigger واحد لكل نوع مستند بنفس الـ projector:** المرتجعات والسندات والتحويلات والجرد بيدخلوا نفس طابور الترتيب بتاع الجهاز (نفس `seq`)، عشان الترتيب يفضل صح بين بيعة ومرتجعها.
5. **`callable` بتاع `syncPush` ملوش إعادة من المنصة** (HTTP وcallable مبيتعادوش)، والإعادة بتاعته هي الـ outbox worker على الجهاز (القسم 11.3). ده مقصود.
6. **التكلفة:** كل إعادة تشغيل بتتحسب. عشان كده التصنيف الصح للأخطاء الدائمة مهم، والتنبيه لما الإعادات تزيد عن حد معين في الساعة.

### 12.5 شكل الـ projector

```ts
export const projectDeviceDocument = onDocumentCreated(
  { document: 'companies/{cid}/{col}/{docId}', retry: true, timeoutSeconds: 60 },
  async (event) => {
    const doc = event.data?.data();
    if (!doc || !PROJECTED_COLLECTIONS.has(event.params.col)) return;
    try {
      await db.runTransaction(async (tx) => {
        const stateRef = db.doc(`companies/${event.params.cid}/devices/${doc.deviceId}/projection/state`);
        const state = (await tx.get(stateRef)).data() ?? { appliedSeq: 0, pending: [] };
        if (doc.deviceSeq <= state.appliedSeq) return;                 // already applied
        if (doc.deviceSeq > state.appliedSeq + 1) {                    // gap: wait for the missing seq
          tx.set(stateRef, { pending: FieldValue.arrayUnion(doc.deviceSeq) }, { merge: true });
          return;
        }
        // read every stock_levels / balance doc needed for this seq and any pending successors,
        // then write movements with deterministic ids, increments, and appliedSeq.
        await applyInOrder(tx, stateRef, state, doc);
      });
    } catch (e) {
      if (isPermanent(e)) {
        await recordProjectionFailure(event, e);                      // sweeper retries after a fix
        return;                                                        // success: stop platform retries
      }
      throw e;                                                         // transient: platform retries
    }
  },
);
```

مصادر القسم ده: [Retry asynchronous functions](https://firebase.google.com/docs/functions/retries)، [Quotas and limits (Functions)](https://firebase.google.com/docs/functions/quotas)، [Cloud Firestore triggers](https://firebase.google.com/docs/functions/firestore-events).
